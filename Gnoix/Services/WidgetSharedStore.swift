//
//  WidgetSharedStore.swift
//  Gnoix
//
//  宿主侧：把证书剩余天数、团队信息与小组件外观配置写入 App Group 共享容器，
//  供 SideTapirWidget 扩展读取（小组件运行在独立进程，只能通过 App Group 通信）。
//

import Foundation
import UIKit
import WidgetKit

/// 小组件共享快照（字段需与 SideTapirWidget/SideTapirWidget.swift 中的定义一致）
public struct TapirWidgetSnapshot: Codable {
    public var expiresAt: Date?
    public var teamName: String?
    public var certificateName: String?
    public var appCount: Int
    public var lastRenewedAt: Date?
    public var backgroundMode: String
    public var presetName: String
    public var blurRadius: Double
    public var dimOpacity: Double
    public var textTheme: String
    public var updatedAt: Date

    public static let fallback = TapirWidgetSnapshot(
        expiresAt: nil,
        teamName: nil,
        certificateName: nil,
        appCount: 0,
        lastRenewedAt: nil,
        backgroundMode: "preset",
        presetName: "aurora",
        blurRadius: 0,
        dimOpacity: 0.25,
        textTheme: "auto",
        updatedAt: Date()
    )
}

public enum TapirWidgetStore {
    static let snapshotKey = "tapir.widget.snapshot"
    static let backgroundFileName = "widget-bg.jpg"

    /// 签名工具可能改写组名，因此从运行时 entitlements 里取实际生效的组
    public static var activeGroup: String? {
        GnoixRuntimeEntitlements.grantedAppGroups.first
    }

    public static var isAvailable: Bool {
        activeGroup != nil
    }

    /// 签名工具可能给主 App 与扩展塞进不同的组，这里把所有组一起写，保证两边都能读到
    public static var allGroups: [String] {
        GnoixRuntimeEntitlements.grantedAppGroups
    }

    static func container(for group: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    public static var containerURL: URL? {
        guard let group = activeGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    private static var defaults: UserDefaults? {
        guard let group = activeGroup else { return nil }
        return UserDefaults(suiteName: group)
    }

    public static var backgroundImageURL: URL? {
        guard let container = containerURL else { return nil }
        let dir = container.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(backgroundFileName)
    }

    // MARK: - 读写快照

    public static func load() -> TapirWidgetSnapshot? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(TapirWidgetSnapshot.self, from: data)
    }

    public static func save(_ snapshot: TapirWidgetSnapshot) {
        var copy = snapshot
        copy.updatedAt = Date()
        guard let data = try? JSONEncoder().encode(copy) else { return }
        for group in allGroups {
            UserDefaults(suiteName: group)?.set(data, forKey: snapshotKey)
        }
        reloadWidgets()
    }

    public static func reloadWidgets() {
        WidgetCenter.shared.reloadAllTimelines()
        WidgetCenter.shared.reloadTimelines(ofKind: "SideTapirWidget")
    }

    // MARK: - 背景图

    public static func saveBackground(_ image: UIImage) -> Bool {
        guard !allGroups.isEmpty else { return false }
        // 统一压到 1200px 内，避免扩展进程内存告警
        let maxEdge: CGFloat = 1200
        let size = image.size
        let scale = min(1, maxEdge / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)

        let renderer = UIGraphicsImageRenderer(size: target)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let data = resized.jpegData(compressionQuality: 0.85) else { return false }
        var wrote = false
        for group in allGroups {
            guard let container = container(for: group) else { continue }
            let dir = container.appendingPathComponent("Library/Application Support", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(backgroundFileName)
            do {
                try data.write(to: url, options: .atomic)
                wrote = true
            } catch {
                NSLog("[TapirWidgetStore] 写入背景图失败(%@): %@", group, error.localizedDescription)
            }
        }
        return wrote
    }

    public static func removeBackground() {
        if let url = backgroundImageURL {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public static func savedBackground() -> UIImage? {
        guard let url = backgroundImageURL else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    // MARK: - 诊断

    public static var diagnostics: String {
        var lines: [String] = []
        lines.append("组数量：\(allGroups.count)")
        for group in allGroups {
            let container = container(for: group)
            let path = container?
                .appendingPathComponent("Library/Application Support", isDirectory: true)
                .appendingPathComponent(backgroundFileName)
            let size = (try? FileManager.default.attributesOfItem(atPath: path?.path ?? ""))?[.size] as? Int ?? 0
            lines.append("• \(group)")
            lines.append("   容器：\(container == nil ? "不可用" : "OK")｜背景：\(size / 1024) KB")
        }
        if let snapshot = load() {
            lines.append("快照：\(snapshot.backgroundMode)/\(snapshot.presetName)｜到期：\(snapshot.expiresAt.map { "\($0)" } ?? "无")")
        } else {
            lines.append("快照：尚未写入")
        }

        // 小组件扩展二进制里实际带上的组：空 = 签名没给扩展授权，扩展读不到背景图
        let appex = Bundle.main.bundleURL
            .appendingPathComponent("PlugIns/SideTapirWidget.appex/SideTapirWidget")
        if let data = try? Data(contentsOf: appex) {
            let groups = IPAParserService.extractAppGroupsFromExecutableData(data)
            lines.append(groups.isEmpty
                         ? "扩展组：无（签名未给 .appex 带 App Group）"
                         : "扩展组：\(groups.joined(separator: ", "))")
        } else {
            lines.append("扩展二进制：未找到")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 从自动签名状态同步

    /// 把当前证书状态写进共享快照；外观配置（背景/模糊/配色）保持不变
    @MainActor
    public static func syncFromAutoSign() {
        guard isAvailable else { return }

        let manager = AutoSignManager.shared
        let cert = manager.certInfo
        var snapshot = load() ?? .fallback

        let previousExpiry = snapshot.expiresAt
        snapshot.expiresAt = cert.expirationDate
        snapshot.teamName = cert.teamName ?? cert.certificateName
        snapshot.certificateName = cert.certificateName
        snapshot.appCount = manager.sideloadedApps.count

        // 到期时间变了 = 刚续签过，记一次续签时间
        if let expiry = cert.expirationDate, previousExpiry != expiry {
            snapshot.lastRenewedAt = Date()
        }

        save(snapshot)
    }
}
