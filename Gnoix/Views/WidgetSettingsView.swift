//
//  WidgetSettingsView.swift
//  Gnoix
//
//  桌面小组件设置：背景（相册/预设）、模糊与暗化、文字配色、立即刷新。
//

import SwiftUI
import PhotosUI

struct WidgetSettingsView: View {
    @State private var snapshot: TapirWidgetSnapshot = TapirWidgetStore.load() ?? .fallback
    @State private var previewImage: UIImage? = TapirWidgetStore.savedBackground()
    @State private var photoItem: PhotosPickerItem?
    @State private var isImporting = false
    @State private var toast: String?

    private let presets: [(id: String, title: String, colors: [Color])] = [
        ("aurora", "极光蓝紫", [Color(red: 0.10, green: 0.16, blue: 0.36), Color(red: 0.32, green: 0.22, blue: 0.55)]),
        ("sunset", "落日橙", [Color(red: 0.55, green: 0.22, blue: 0.20), Color(red: 0.90, green: 0.52, blue: 0.32)]),
        ("graphite", "石墨灰", [Color(red: 0.15, green: 0.15, blue: 0.17), Color(red: 0.32, green: 0.32, blue: 0.35)]),
        ("paper", "纸白", [Color(white: 0.98), Color(white: 0.90)])
    ]

    var body: some View {
        Form {
            availabilitySection
            previewSection
            backgroundSection
            styleSection
            refreshSection
            diagnosticsSection
        }
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            importPhoto(item)
        }
        .alert("提示", isPresented: Binding(
            get: { toast != nil },
            set: { if !$0 { toast = nil } }
        )) {
            Button("好") { toast = nil }
        } message: {
            Text(toast ?? "")
        }
    }

    // MARK: - 可用性

    private var availabilitySection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: TapirWidgetStore.isAvailable ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(TapirWidgetStore.isAvailable ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TapirWidgetStore.isAvailable ? "App Group 已连通" : "App Group 未生效")
                        .font(.system(size: 15, weight: .medium))
                    Text(TapirWidgetStore.isAvailable
                         ? "小组件可以读取证书剩余天数与自定义背景"
                         : "重新签名时需带上 App Group 权限，否则小组件只能读取描述文件到期时间")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("数据共享")
        }
    }

    // MARK: - 预览

    private var previewSection: some View {
        Section {
            HStack {
                Spacer()
                ZStack(alignment: .topLeading) {
                    previewBackground
                        .frame(width: 158, height: 158)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(snapshot.teamName ?? "Side Tapir")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(previewTextColor.opacity(0.75))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(previewDays)")
                                .font(.system(size: 54, weight: .bold, design: .rounded))
                                .foregroundColor(previewTextColor)
                            Text("天")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(previewTextColor.opacity(0.75))
                        }
                        Spacer(minLength: 0)
                        if let expiry = snapshot.expiresAt {
                            Text("到期 \(expiry.formatted(.dateTime.month().day().hour().minute()))")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundColor(previewTextColor.opacity(0.9))
                        } else {
                            Text("未检测到证书")
                                .font(.system(size: 11))
                                .foregroundColor(previewTextColor.opacity(0.7))
                        }
                    }
                    .padding(14)
                }
                Spacer()
            }
            .padding(.vertical, 6)
        } header: {
            Text("效果预览")
        }
    }

    private var previewDays: Int {
        guard let expiry = snapshot.expiresAt else { return 0 }
        let seconds = expiry.timeIntervalSinceNow
        return seconds > 0 ? Int(ceil(seconds / 86400.0)) : 0
    }

    private var previewTextColor: Color {
        switch snapshot.textTheme {
        case "light": return .white
        case "dark": return .black
        default:
            return snapshot.backgroundMode == "photo" || snapshot.presetName != "paper" ? .white : .black
        }
    }

    @ViewBuilder
    private var previewBackground: some View {
        ZStack {
            if snapshot.backgroundMode == "photo", let image = previewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: snapshot.blurRadius)
            } else {
                LinearGradient(colors: presetColors(snapshot.presetName),
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
            }
            Color.black.opacity(snapshot.dimOpacity)
        }
    }

    private func presetColors(_ name: String) -> [Color] {
        presets.first(where: { $0.id == name })?.colors ?? presets[0].colors
    }

    // MARK: - 背景

    private var backgroundSection: some View {
        Section {
            PhotosPicker(selection: $photoItem, matching: .images) {
                HStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .foregroundColor(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("从相册选择图片")
                            .font(.system(size: 15, weight: .medium))
                        Text(snapshot.backgroundMode == "photo" ? "当前使用自定义图片" : "选一张图作为小组件背景")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if isImporting {
                        ProgressView()
                    }
                }
            }

            if snapshot.backgroundMode == "photo" {
                Button(role: .destructive) {
                    TapirWidgetStore.removeBackground()
                    previewImage = nil
                    snapshot.backgroundMode = "preset"
                    persist()
                } label: {
                    Text("移除自定义背景")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("预设背景")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
                HStack(spacing: 12) {
                    ForEach(presets, id: \.id) { preset in
                        Button {
                            snapshot.backgroundMode = "preset"
                            snapshot.presetName = preset.id
                            persist()
                        } label: {
                            Circle()
                                .fill(LinearGradient(colors: preset.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                                .overlay(
                                    Circle().stroke(
                                        snapshot.backgroundMode == "preset" && snapshot.presetName == preset.id
                                        ? Color.accentColor : Color.clear,
                                        lineWidth: 2.5
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("背景")
        }
    }

    // MARK: - 样式

    private var styleSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("模糊")
                    Spacer()
                    Text(String(format: "%.0f", snapshot.blurRadius))
                        .foregroundColor(.secondary)
                }
                Slider(value: $snapshot.blurRadius, in: 0...24, step: 1) { _ in persist() }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("暗化")
                    Spacer()
                    Text(String(format: "%.0f%%", snapshot.dimOpacity * 100))
                        .foregroundColor(.secondary)
                }
                Slider(value: $snapshot.dimOpacity, in: 0...0.7, step: 0.05) { _ in persist() }
            }

            Picker("文字配色", selection: $snapshot.textTheme) {
                Text("自动").tag("auto")
                Text("白色").tag("light")
                Text("黑色").tag("dark")
            }
            .pickerStyle(.segmented)
            .onChange(of: snapshot.textTheme) { _ in persist() }
        } header: {
            Text("外观")
        }
    }

    // MARK: - 诊断

    private var diagnosticsSection: some View {
        Section {
            Text(TapirWidgetStore.diagnostics)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary)
                .textSelection(.enabled)
        } header: {
            Text("诊断信息")
        } footer: {
            Text("如果桌面上的小组件背景仍不显示，把这段内容发我，能直接定位是共享组还是图片读取的问题。")
        }
    }

    // MARK: - 刷新

    private var refreshSection: some View {
        Section {
            Button {
                TapirWidgetStore.syncFromAutoSign()
                TapirWidgetStore.reloadWidgets()
                snapshot = TapirWidgetStore.load() ?? snapshot
                toast = "已请求刷新，回到桌面稍候即可看到最新数据"
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.green)
                    Text("立即刷新小组件")
                        .font(.system(size: 15, weight: .medium))
                }
            }
        } footer: {
            Text("小组件由系统调度刷新，通常 30 分钟内自动更新；刚装好或刚续签后可用这里强制刷新一次。")
        }
    }

    // MARK: - 逻辑

    private func importPhoto(_ item: PhotosPickerItem) {
        isImporting = true
        Task {
            defer { isImporting = false }
            guard
                let data = try? await item.loadTransferable(type: Data.self),
                let image = UIImage(data: data)
            else {
                toast = "读取图片失败"
                return
            }
            let ok = TapirWidgetStore.saveBackground(image)
            await MainActor.run {
                if ok {
                    previewImage = image
                    snapshot.backgroundMode = "photo"
                    persist()
                } else {
                    toast = TapirWidgetStore.isAvailable ? "写入失败" : "App Group 未生效，无法保存背景"
                }
            }
        }
    }

    private func persist() {
        TapirWidgetStore.save(snapshot)
    }
}
