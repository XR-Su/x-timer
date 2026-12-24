import AppKit
import SwiftUI

@MainActor
final class PanelNavigation: ObservableObject {
    @Published var showsPresets = false
}

struct TimerSettings: View {
    @ObservedObject var model: TimerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("倒计时界面", selection: $model.panelMode) {
                Text("标准").tag(TimerModel.PanelMode.standard)
                Text("极简").tag(TimerModel.PanelMode.minimal)
            }
            Picker("计时中的菜单栏显示", selection: $model.menuBarDisplay) {
                Text("显示倒计时").tag(TimerModel.MenuBarDisplay.countdown)
                Text("指针转动").tag(TimerModel.MenuBarDisplay.rotatingHand)
                Text("静态图标").tag(TimerModel.MenuBarDisplay.staticIcon)
            }
        }
        .frame(width: 260, alignment: .leading)
        .padding(20)
    }
}

struct MinimalTimerPanel: View {
    @ObservedObject var model: TimerModel
    let onStart: () -> Void
    let onClose: () -> Void

    @State private var entry = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 8) {
            if !model.canSelectPreset {
                activeTimer
                Divider()
            }

            if !model.presets.isEmpty {
                presetList
                Divider()
            }

            TextField("添加时长（1–120 分钟）", text: $entry)
                .accessibilityLabel("添加时长（分钟）")
                .onSubmit {
                    errorMessage = addPreset(from: entry, to: model)
                    if errorMessage == nil { entry = "" }
                }
                .onChange(of: entry) { _ in errorMessage = nil }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 226)
        .padding(10)
        .onExitCommand(perform: onClose)
    }

    private var activeTimer: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(TimerModel.clockText(for: model.remainingSeconds))
                    .font(.system(size: 22, weight: .medium).monospacedDigit())
                    .accessibilityLabel("剩余时间")
                    .accessibilityValue("\(model.remainingSeconds / 60) 分 \(model.remainingSeconds % 60) 秒")
                Text(model.phase == .running ? "计时中" : "已暂停")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(model.phase == .running ? "暂停" : "继续") {
                model.toggle()
                if model.phase == .running { onStart() }
            }
            Button {
                model.reset()
            } label: {
                Image(systemName: "arrow.counterclockwise")
            }
            .accessibilityLabel("重置倒计时")
            .help("重置倒计时")
        }
    }

    private var presetList: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.presets, id: \.self) { minutes in
                        MinimalPresetRow(
                            minutes: minutes,
                            canStart: model.canSelectPreset,
                            onStart: {
                                model.selectPreset(minutes)
                                model.toggle()
                                onClose()
                                onStart()
                            },
                            onDelete: { model.removePreset(minutes, includingDefault: true) }
                        )
                        .id(minutes)
                    }
                }
            }
            .frame(height: MinimalPresetRow.height * CGFloat(min(model.presets.count, 6)))
            .onChange(of: model.presets) { [oldPresets = model.presets] newPresets in
                if let added = newPresets.first(where: { !oldPresets.contains($0) }) {
                    scroll.scrollTo(added)
                }
            }
        }
    }
}

private struct MinimalPresetRow: View {
    static let height: CGFloat = 32

    let minutes: Int
    let canStart: Bool
    let onStart: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var isDeleteHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onStart) {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("\(minutes) 分钟")
                        .monospacedDigit()
                    Spacer()
                }
                .padding(.horizontal, 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!canStart)
            .accessibilityLabel("开始 \(minutes) 分钟倒计时")

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(isDeleteHovered ? Color.red : Color.secondary)
                    .frame(width: 30, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除 \(minutes) 分钟")
            .onHover { isDeleteHovered = $0 }
        }
        .frame(height: Self.height)
        .background(isHovered ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

struct TimerPanel: View {
    static let width: CGFloat = 340
    static let height: CGFloat = 320
    static let backgroundColor = NSColor(srgbRed: 0.045, green: 0.045, blue: 0.052, alpha: 1)

    @ObservedObject var model: TimerModel
    @ObservedObject var navigation: PanelNavigation
    let onStart: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var entryFocused: Bool
    @State private var entry = ""
    @State private var errorMessage: String?

    private let surface = Color.white.opacity(0.075)
    private let accent = Color(red: 0.39, green: 0.65, blue: 1)

    private var feedbackAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }

    var body: some View {
        ZStack {
            timerPage
                .frame(width: Self.width, height: Self.height)
                .offset(x: navigation.showsPresets ? Self.width : 0)
                .allowsHitTesting(!navigation.showsPresets)
                .accessibilityHidden(navigation.showsPresets)

            presetsPage
                .frame(width: Self.width, height: Self.height)
                .offset(x: navigation.showsPresets ? 0 : -Self.width)
                .allowsHitTesting(navigation.showsPresets)
                .accessibilityHidden(!navigation.showsPresets)
        }
        .frame(width: Self.width, height: Self.height)
        .background(Color(nsColor: Self.backgroundColor))
        .clipped()
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: navigation.showsPresets)
        .onChange(of: navigation.showsPresets) { isShowing in
            entryFocused = isShowing
            if !isShowing {
                entry = ""
                errorMessage = nil
            }
        }
    }

    private var timerPage: some View {
        VStack(spacing: 13) {
            HStack {
                Label("X Timer", systemImage: "timer")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.phase == .running ? accent : Color.secondary)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                    Text(phaseLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .contentTransition(.opacity)
                }
                .animation(feedbackAnimation, value: model.phase)
            }

            VStack(spacing: 8) {
                Text(TimerModel.clockText(for: model.remainingSeconds))
                    .font(.system(size: 65, weight: .light, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("剩余时间")
                    .accessibilityValue("\(model.remainingSeconds / 60) 分 \(model.remainingSeconds % 60) 秒")

                GeometryReader { geometry in
                    let fraction = Double(model.remainingSeconds) / Double(model.selectedMinutes * 60)
                    Capsule().fill(surface)
                        .overlay(alignment: .leading) {
                            Capsule().fill(accent)
                                .frame(width: geometry.size.width * min(1, fraction))
                                .animation(feedbackAnimation, value: model.selectedMinutes)
                                .animation(feedbackAnimation, value: model.phase)
                        }
                }
                .frame(height: 3)
                .accessibilityHidden(true)
            }

            presetShortcuts

            Button {
                model.toggle()
                if model.phase == .running { onStart() }
            } label: {
                Label(primaryLabel, systemImage: model.phase == .running ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .contentTransition(.opacity)
                    .animation(feedbackAnimation, value: model.phase)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Spacer(minLength: 0)

            HStack {
                iconButton("常用时长", symbol: "list.bullet.rectangle") { navigation.showsPresets = true }
                Spacer()
                iconButton("重置倒计时", symbol: "arrow.counterclockwise", action: model.reset)
                    .disabled(model.phase == .ready)
            }
        }
        .padding(20)
    }

    private var presetShortcuts: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(model.presets, id: \.self) { minutes in
                        let isSelected = minutes == model.selectedMinutes
                        Button {
                            model.selectPreset(minutes)
                        } label: {
                            Text("\(minutes) 分钟")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .foregroundStyle(isSelected ? accent : Color.primary)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(isSelected ? accent.opacity(0.16) : surface, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(isSelected ? accent.opacity(0.5) : .clear)
                                }
                                .contentShape(Capsule())
                                .animation(feedbackAnimation, value: isSelected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .id(minutes)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: 32)
            .disabled(!model.canSelectPreset)
            .opacity(model.canSelectPreset ? 1 : 0.62)
            .accessibilityLabel("常用时长")
            .onAppear {
                scroll.scrollTo(model.selectedMinutes)
            }
            .onChange(of: model.selectedMinutes) { minutes in
                withAnimation(navigation.showsPresets ? nil : feedbackAnimation) {
                    scroll.scrollTo(minutes)
                }
            }
        }
    }

    private var presetsPage: some View {
        ScrollViewReader { scroll in
            VStack(spacing: 9) {
                ZStack(alignment: .leading) {
                    Text("常用时长")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                    iconButton("返回计时器", symbol: "chevron.right") { navigation.showsPresets = false }
                }

                HStack(spacing: 8) {
                    TextField("输入 1–120", text: $entry)
                        .textFieldStyle(.plain)
                        .focused($entryFocused)
                        .accessibilityLabel("自定义时长（分钟）")
                        .onSubmit(submitPreset)
                        .onChange(of: entry) { _ in errorMessage = nil }
                    Text("分钟")
                        .foregroundStyle(.secondary)
                    Image(systemName: "return")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(surface, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(entryFocused ? accent.opacity(0.65) : .clear)
                        .animation(feedbackAnimation, value: entryFocused)
                        .allowsHitTesting(false)
                }

                Text(errorMessage ?? "按回车添加时长")
                    .font(.system(size: 11))
                    .foregroundStyle(errorMessage == nil ? .secondary : Color.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                    .animation(feedbackAnimation, value: errorMessage)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.presets, id: \.self) { minutes in
                            presetRow(minutes)
                                .transition(.opacity)
                                .id(minutes)
                        }
                    }
                    .animation(feedbackAnimation, value: model.presets)
                }
                .background(surface, in: RoundedRectangle(cornerRadius: 8))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onChange(of: model.presets) { [oldPresets = model.presets] newPresets in
                    if let added = newPresets.first(where: { !oldPresets.contains($0) }) {
                        withAnimation(feedbackAnimation) {
                            scroll.scrollTo(added)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func presetRow(_ minutes: Int) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(minutes) 分钟")
                    .font(.system(size: 13).monospacedDigit())
                Spacer()
                if minutes == model.defaultMinutes {
                    Text("默认")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(accent)
                }
                PresetActions(model: model, minutes: minutes)
            }
            .padding(.horizontal, 11)
            .frame(height: 36)
            .animation(feedbackAnimation, value: model.defaultMinutes)
            if minutes != model.presets.last { Divider().padding(.leading, 11) }
        }
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 31, height: 28)
                .background(surface, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }

    private var phaseLabel: String {
        switch model.phase {
        case .ready: "就绪"
        case .running: "计时中"
        case .paused: "已暂停"
        case .finished: "已结束"
        }
    }

    private var primaryLabel: String {
        switch model.phase {
        case .ready: "开始"
        case .running: "暂停"
        case .paused: "继续"
        case .finished: "再来一次"
        }
    }

    private func submitPreset() {
        errorMessage = addPreset(from: entry, to: model)
        if errorMessage == nil { entry = "" }
    }
}

private struct PresetActions: View {
    @ObservedObject var model: TimerModel
    let minutes: Int

    var body: some View {
        Menu {
            Button("设为默认") { model.setDefault(minutes) }
                .disabled(minutes == model.defaultMinutes)
            Button("删除", role: .destructive) { model.removePreset(minutes) }
                .disabled(minutes == model.defaultMinutes)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("管理 \(minutes) 分钟")
    }
}

@MainActor
private func addPreset(from entry: String, to model: TimerModel) -> String? {
    let text = entry.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let minutes = Int(text), TimerModel.allowedMinutes.contains(minutes) else {
        return "请输入 1–120 之间的整数。"
    }
    guard !model.presets.contains(minutes) else {
        return "\(minutes) 分钟已经在列表中。"
    }
    model.addPreset(minutes)
    return nil
}
