import Combine
import Foundation

@MainActor
final class TimerModel: ObservableObject {
    enum Phase {
        case ready, running, paused, finished
    }

    enum MenuBarDisplay: String {
        case countdown, rotatingHand, staticIcon
    }

    enum PanelMode: String {
        case standard, minimal
    }

    private enum PreferenceKey {
        static let presets = "presetMinutes"
        static let defaultMinutes = "defaultMinutes"
        static let showsMenuBarCountdown = "showsMenuBarCountdown"
        static let menuBarDisplay = "menuBarDisplay"
        static let panelMode = "panelMode"
    }

    static let allowedMinutes = 1...120
    private static let initialPresets = [5, 15, 25]
    private static let fallbackMinutes = 15

    @Published private(set) var presets: [Int]
    @Published private(set) var defaultMinutes: Int
    @Published private(set) var selectedMinutes: Int
    @Published private(set) var remainingSeconds: Int
    @Published private(set) var phase: Phase = .ready
    @Published var menuBarDisplay: MenuBarDisplay {
        didSet { preferences.set(menuBarDisplay.rawValue, forKey: PreferenceKey.menuBarDisplay) }
    }
    @Published var panelMode: PanelMode {
        didSet { preferences.set(panelMode.rawValue, forKey: PreferenceKey.panelMode) }
    }

    private let preferences: UserDefaults
    private let onFinish: () -> Void
    private var deadline: Date?
    private var pausedInterval: TimeInterval?

    init(preferences: UserDefaults = .standard, onFinish: @escaping () -> Void) {
        let savedPresets = preferences.array(forKey: PreferenceKey.presets) as? [Int] ?? Self.initialPresets
        let validPresets = Set(savedPresets.filter { Self.allowedMinutes.contains($0) }).sorted()
        let presets = validPresets.isEmpty && !savedPresets.isEmpty ? Self.initialPresets : validPresets
        let savedDefault = preferences.integer(forKey: PreferenceKey.defaultMinutes)
        let fallback = presets.contains(Self.fallbackMinutes) ? Self.fallbackMinutes : (presets.first ?? Self.fallbackMinutes)
        let defaultMinutes = presets.contains(savedDefault) ? savedDefault : fallback

        self.preferences = preferences
        self.onFinish = onFinish
        self.presets = presets
        self.defaultMinutes = defaultMinutes
        selectedMinutes = defaultMinutes
        remainingSeconds = defaultMinutes * 60
        let savedDisplay = preferences.string(forKey: PreferenceKey.menuBarDisplay).flatMap(MenuBarDisplay.init(rawValue:))
        let legacyShowsCountdown = preferences.object(forKey: PreferenceKey.showsMenuBarCountdown) as? Bool
        menuBarDisplay = savedDisplay ?? (legacyShowsCountdown == false ? .staticIcon : .countdown)
        panelMode = preferences.string(forKey: PreferenceKey.panelMode).flatMap(PanelMode.init(rawValue:)) ?? .standard
    }

    var canSelectPreset: Bool { phase == .ready || phase == .finished }

    static func clockText(for seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func selectPreset(_ minutes: Int) {
        guard canSelectPreset, presets.contains(minutes) else { return }
        selectedMinutes = minutes
        reset()
    }

    func addPreset(_ minutes: Int) {
        guard Self.allowedMinutes.contains(minutes), !presets.contains(minutes) else { return }
        let wasEmpty = presets.isEmpty
        presets = (presets + [minutes]).sorted()
        preferences.set(presets, forKey: PreferenceKey.presets)
        if wasEmpty {
            setDefault(minutes)
            if phase == .ready { selectPreset(minutes) }
        }
    }

    func removePreset(_ minutes: Int, includingDefault: Bool = false) {
        guard presets.contains(minutes), includingDefault || minutes != defaultMinutes else { return }
        presets.removeAll { $0 == minutes }
        if minutes == defaultMinutes {
            saveDefault(presets.first ?? Self.fallbackMinutes)
        }
        preferences.set(presets, forKey: PreferenceKey.presets)
        if phase == .ready, selectedMinutes == minutes {
            reset()
        }
    }

    func setDefault(_ minutes: Int) {
        guard presets.contains(minutes) else { return }
        saveDefault(minutes)
    }

    private func saveDefault(_ minutes: Int) {
        defaultMinutes = minutes
        preferences.set(minutes, forKey: PreferenceKey.defaultMinutes)
    }

    func toggle(at now: Date = .now) {
        switch phase {
        case .ready, .finished:
            let duration = selectedMinutes * 60
            remainingSeconds = duration
            deadline = now.addingTimeInterval(TimeInterval(duration))
            phase = .running
        case .running:
            refresh(at: now)
            guard let deadline else { return }
            pausedInterval = deadline.timeIntervalSince(now)
            self.deadline = nil
            phase = .paused
        case .paused:
            guard let pausedInterval else { return }
            deadline = now.addingTimeInterval(pausedInterval)
            self.pausedInterval = nil
            phase = .running
        }
    }

    func reset() {
        deadline = nil
        pausedInterval = nil
        if !presets.contains(selectedMinutes) {
            selectedMinutes = defaultMinutes
        }
        phase = .ready
        remainingSeconds = selectedMinutes * 60
    }

    func elapsedTime(at now: Date = .now) -> TimeInterval {
        guard let remaining = deadline?.timeIntervalSince(now) ?? pausedInterval else { return 0 }
        let duration = TimeInterval(selectedMinutes * 60)
        return max(0, min(duration, duration - remaining))
    }

    func refresh(at now: Date = .now) {
        guard let deadline else { return }
        let interval = deadline.timeIntervalSince(now)
        let seconds = Int(max(0, interval.rounded(.up)))
        if seconds != remainingSeconds {
            remainingSeconds = seconds
        }
        if interval <= 0 {
            self.deadline = nil
            phase = .finished
            onFinish()
        }
    }
}
