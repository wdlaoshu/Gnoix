//
//  SideTapirWidget.swift
//  Side Tapir 桌面小组件
//
//  数据来源优先级：
//  1. 宿主 App 通过 App Group 写入的共享快照（证书到期时间、团队、已签数量、背景配置）
//  2. 共享快照不可用时，直接读取本机 embedded.mobileprovision 的到期时间（免费签名 7 天场景）
//  3. 都拿不到 → 显示占位文案
//

import WidgetKit
import SwiftUI
import UIKit
import Foundation

// MARK: - 共享数据模型（与 Gnoix/Services/WidgetSharedStore.swift 保持一致）

struct TapirWidgetSnapshot: Codable {
    var expiresAt: Date?
    var teamName: String?
    var certificateName: String?
    var appCount: Int
    var lastRenewedAt: Date?
    var backgroundMode: String   // "photo" | "preset"
    var presetName: String       // aurora / sunset / graphite / paper
    var blurRadius: Double
    var dimOpacity: Double
    var textTheme: String        // auto / light / dark
    var updatedAt: Date

    static let fallback = TapirWidgetSnapshot(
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

// MARK: - 运行时拿到的 App Group（签名工具可能改写过组名，必须动态读）

private enum TapirRuntimeEntitlements {
    @_silgen_name("SecTaskCreateFromSelf")
    private static func _SecTaskCreateFromSelf(_ allocator: CFAllocator?) -> CFTypeRef?

    @_silgen_name("SecTaskCopyValueForEntitlement")
    private static func _SecTaskCopyValueForEntitlement(
        _ task: CFTypeRef?,
        _ entitlement: CFString,
        _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
    ) -> CFTypeRef?

    static var grantedAppGroups: [String] {
        guard let task = _SecTaskCreateFromSelf(nil) else { return [] }
        defer { Unmanaged.passRetained(task).release() }
        guard let value = _SecTaskCopyValueForEntitlement(
            task,
            "com.apple.security.application-groups" as CFString,
            nil
        ) else { return [] }
        defer { Unmanaged.passRetained(value).release() }
        return (value as? [String]) ?? []
    }
}

// MARK: - 共享容器读取

enum TapirWidgetStore {
    static let snapshotKey = "tapir.widget.snapshot"
    static let backgroundFileName = "widget-bg.jpg"

    /// 签名工具可能改写组名，这里取运行时真正生效的第一个组
    static var activeGroup: String? {
        TapirRuntimeEntitlements.grantedAppGroups.first
    }

    static var containerURL: URL? {
        guard let group = activeGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    /// 逐个尝试已授予的组：签名工具可能给扩展塞了别的组，且顺序不保证
    static var allContainerURLs: [(String, URL)] {
        TapirRuntimeEntitlements.grantedAppGroups.compactMap { group in
            guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
            return (group, url)
        }
    }

    static func backgroundFileURL(in container: URL) -> URL {
        container
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(backgroundFileName)
    }

    static var backgroundImageURL: URL? {
        guard let container = containerURL else { return nil }
        let dir = container.appendingPathComponent("Library/Application Support", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(backgroundFileName)
    }

    static func loadSnapshot() -> TapirWidgetSnapshot? {
        for (group, _) in allContainerURLs {
            guard
                let defaults = UserDefaults(suiteName: group),
                let data = defaults.data(forKey: snapshotKey),
                let snapshot = try? JSONDecoder().decode(TapirWidgetSnapshot.self, from: data)
            else { continue }
            return snapshot
        }
        return nil
    }

    static func loadBackground() -> UIImage? {
        for (_, container) in allContainerURLs {
            let url = backgroundFileURL(in: container)
            if let image = UIImage(contentsOfFile: url.path) {
                return image
            }
        }
        return nil
    }
}

// MARK: - 兜底：直接读描述文件到期时间

enum TapirProfileExpiry {
    static func date() -> Date? {
        var candidates: [URL] = []
        if let own = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision") {
            candidates.append(own)
        }
        // PlugIns/SideTapirWidget.appex → PlugIns → App.app
        var url = Bundle.main.bundleURL
        for _ in 0..<2 {
            url = url.deletingLastPathComponent()
        }
        candidates.append(url.appendingPathComponent("embedded.mobileprovision"))

        for candidate in candidates {
            if let expiry = parseExpiry(at: candidate) { return expiry }
        }
        return nil
    }

    private static func parseExpiry(at url: URL) -> Date? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let open = Data("<plist".utf8)
        let close = Data("</plist>".utf8)
        guard
            let start = data.range(of: open),
            let end = data.range(of: close, in: start.lowerBound..<data.endIndex)
        else { return nil }

        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard
            let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
            let dict = plist as? [String: Any]
        else { return nil }
        return dict["ExpirationDate"] as? Date
    }
}

// MARK: - 时间线

struct TapirEntry: TimelineEntry {
    let date: Date
    let expiresAt: Date?
    let teamName: String?
    let appCount: Int
    let lastRenewedAt: Date?
    let snapshot: TapirWidgetSnapshot
    let background: UIImage?
    let hasSnapshot: Bool

    var daysRemaining: Int {
        guard let expiresAt else { return -1 }
        let seconds = expiresAt.timeIntervalSince(date)
        guard seconds > 0 else { return 0 }
        return Int(ceil(seconds / 86400.0))
    }

    var isExpired: Bool {
        guard let expiresAt else { return false }
        return expiresAt <= date
    }

    static var placeholder: TapirEntry {
        TapirEntry(
            date: Date(),
            expiresAt: Date().addingTimeInterval(7 * 86400),
            teamName: "Side Tapir",
            appCount: 3,
            lastRenewedAt: Date(),
            snapshot: .fallback,
            background: nil,
            hasSnapshot: true
        )
    }

    func at(_ newDate: Date) -> TapirEntry {
        TapirEntry(
            date: newDate,
            expiresAt: expiresAt,
            teamName: teamName,
            appCount: appCount,
            lastRenewedAt: lastRenewedAt,
            snapshot: snapshot,
            background: background,
            hasSnapshot: hasSnapshot
        )
    }
}

struct TapirProvider: TimelineProvider {
    func placeholder(in context: Context) -> TapirEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (TapirEntry) -> Void) {
        completion(loadEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TapirEntry>) -> Void) {
        let entry = loadEntry()
        let now = Date()

        var entries: [TapirEntry] = [entry]
        // 每 30 分钟一帧，覆盖未来 6 小时（天数跨天时会自动刷新）
        for step in 1...12 {
            entries.append(entry.at(now.addingTimeInterval(Double(step) * 1800)))
        }
        // 到期时刻单独插一帧，让「剩余天数」立刻归零
        if let expiry = entry.expiresAt, expiry > now {
            entries.append(entry.at(expiry))
            entries.sort { $0.date < $1.date }
        }

        let policy: TimelineReloadPolicy = .after(now.addingTimeInterval(6 * 3600))
        completion(Timeline(entries: entries, policy: policy))
    }

    private func loadEntry() -> TapirEntry {
        let stored = TapirWidgetStore.loadSnapshot()
        let snapshot = stored ?? .fallback
        let expiresAt = snapshot.expiresAt ?? TapirProfileExpiry.date()
        return TapirEntry(
            date: Date(),
            expiresAt: expiresAt,
            teamName: snapshot.teamName,
            appCount: snapshot.appCount,
            lastRenewedAt: snapshot.lastRenewedAt,
            snapshot: snapshot,
            background: snapshot.backgroundMode == "photo" ? TapirWidgetStore.loadBackground() : nil,
            hasSnapshot: stored != nil
        )
    }
}

// MARK: - 背景

struct TapirPreset {
    let colors: [Color]

    static let aurora = TapirPreset(colors: [Color(red: 0.10, green: 0.16, blue: 0.36),
                                             Color(red: 0.32, green: 0.22, blue: 0.55)])
    static let sunset = TapirPreset(colors: [Color(red: 0.55, green: 0.22, blue: 0.20),
                                             Color(red: 0.90, green: 0.52, blue: 0.32)])
    static let graphite = TapirPreset(colors: [Color(red: 0.15, green: 0.15, blue: 0.17),
                                               Color(red: 0.32, green: 0.32, blue: 0.35)])
    static let paper = TapirPreset(colors: [Color(white: 0.98), Color(white: 0.90)])

    static func named(_ name: String) -> TapirPreset {
        switch name {
        case "sunset": return .sunset
        case "graphite": return .graphite
        case "paper": return .paper
        default: return .aurora
        }
    }
}

struct TapirBackground: View {
    let entry: TapirEntry

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image = entry.background {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: entry.snapshot.blurRadius)
                } else {
                    LinearGradient(
                        colors: TapirPreset.named(entry.snapshot.presetName).colors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                Color.black.opacity(entry.snapshot.dimOpacity)

                // 临时诊断：选了照片却没读到图时，直接标出来（区分“读不到”还是“时间线没刷新”）
                if !entry.hasSnapshot {
                    VStack {
                        Spacer()
                        Text("未读取配置")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.yellow.opacity(0.85))
                            .clipShape(Capsule())
                            .padding(6)
                    }
                }

                if entry.snapshot.backgroundMode == "photo" && entry.background == nil {
                    VStack {
                        Spacer()
                        Text("背景图未读取")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.75))
                            .clipShape(Capsule())
                            .padding(6)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

extension TapirEntry {
    /// 文字配色：照片/深色底用白字，浅色预设用黑字
    var textColor: Color {
        switch snapshot.textTheme {
        case "light": return .white
        case "dark": return .black
        default:
            return snapshot.backgroundMode == "photo" || snapshot.presetName != "paper" ? .white : .black
        }
    }

    var secondaryTextColor: Color {
        textColor.opacity(0.72)
    }
}

// MARK: - 视图

struct TapirWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TapirEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall: smallContent
            case .systemLarge: largeContent
            default: mediumContent
            }
        }
        .modifier(TapirWidgetBackgroundModifier(entry: entry))
        .widgetURL(URL(string: "gnoix://autosign"))
    }

    private var daysText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(entry.isExpired ? "0" : "\(max(0, entry.daysRemaining))")
                .font(.system(size: 62, weight: .bold, design: .rounded))
                .foregroundColor(entry.textColor)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text("天")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(entry.secondaryTextColor)
        }
    }

    private var expiryText: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.isExpired ? "已过期" : "到期")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(entry.secondaryTextColor)
            if let expiresAt = entry.expiresAt {
                Text(expiresAt.formatted(.dateTime.month(.defaultDigits).day().hour().minute()))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(entry.textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("未检测到证书")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(entry.secondaryTextColor)
            }
        }
    }

    private var smallContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.teamName ?? "Side Tapir")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(entry.secondaryTextColor)
                .lineLimit(1)
            Spacer(minLength: 0)
            daysText
            Spacer(minLength: 0)
            expiryText
        }
        .padding(14)
    }

    private var mediumContent: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.teamName ?? "Side Tapir")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(entry.secondaryTextColor)
                    .lineLimit(1)
                Spacer(minLength: 0)
                daysText
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                expiryText
                Text("已签 \(entry.appCount) 个")
                    .font(.system(size: 11))
                    .foregroundColor(entry.secondaryTextColor)
            }
        }
        .padding(16)
    }

    private var largeContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(entry.teamName ?? "Side Tapir")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(entry.secondaryTextColor)
                Spacer()
                if let renewed = entry.lastRenewedAt {
                    Text("最近续签 \(renewed.formatted(.dateTime.month().day().hour().minute()))")
                        .font(.system(size: 11))
                        .foregroundColor(entry.secondaryTextColor)
                }
            }
            Spacer(minLength: 0)
            daysText
            expiryText
            Spacer(minLength: 0)
            HStack(spacing: 18) {
                statItem(title: "已签应用", value: "\(entry.appCount)")
                statItem(title: "状态", value: entry.isExpired ? "已过期" : "有效")
            }
        }
        .padding(18)
    }

    private func statItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundColor(entry.secondaryTextColor)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(entry.textColor)
        }
    }
}

struct TapirWidgetBackgroundModifier: ViewModifier {
    let entry: TapirEntry

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) {
                TapirBackground(entry: entry)
            }
        } else {
            ZStack {
                TapirBackground(entry: entry)
                content
            }
        }
    }
}

// MARK: - Widget 定义

struct SideTapirWidget: Widget {
    let kind = "SideTapirWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TapirProvider()) { entry in
            TapirWidgetView(entry: entry)
        }
        .configurationDisplayName("签名剩余天数")
        .description("显示当前证书的剩余有效天数与到期时间。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct SideTapirWidgetBundle: WidgetBundle {
    var body: some Widget {
        SideTapirWidget()
    }
}
