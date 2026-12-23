import Combine
import Foundation

@MainActor
final class TimerModel: ObservableObject {
    enum Phase {
        case ready, running, paused, finished
    }

    private enum PreferenceKey {
        static let presets = "presetMinutes"
        static let defaultMinutes = "defaultMinutes"
        static let showsMenuBarCountdown = "showsMenuBarCountdown"
    }

    static let allowedMinutes = 1...120

    @Published private(set) var presets: [Int]
    @Published private(set) var defaultMinutes: Int
    @Published private(set) var selectedMinutes: Int
    @Published private(set) var remainingSeconds: Int
    @Published private(set) var phase: Phase = .ready
    @Published var showsMenuBarCountdown: Bool {
        didSet { preferences.set(showsMenuBarCountdown, forKey: PreferenceKey.showsMenuBarCountdown) }
    }

    private let preferences: UserDefaults
    private let onFinish: () -> Void
    private var deadline: Date?
    private var pausedInterval: TimeInterval = 0

    init(preferences: UserDefaults = .standard, onFinish: @escaping () -> Void) {
        let savedPresets = preferences.array(forKey: PreferenceKey.presets) as? [Int] ?? [5, 15, 25]
        let validPresets = Set(savedPresets.filter { Self.allowedMinutes.contains($0) }).sorted()
        let presets = validPresets.isEmpty ? [5, 15, 25] : validPresets
        let savedDefault = preferences.integer(forKey: PreferenceKey.defaultMinutes)
        let fallback = presets.contains(15) ? 15 : presets[0]
        let defaultMinutes = presets.contains(savedDefault) ? savedDefault : fallback

        self.preferences = preferences
        self.onFinish = onFinish
        self.presets = presets
        self.defaultMinutes = defaultMinutes
        selectedMinutes = defaultMinutes
        remainingSeconds = defaultMinutes * 60
        showsMenuBarCountdown = preferences.object(forKey: PreferenceKey.showsMenuBarCountdown) as? Bool ?? true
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
        presets = (presets + [minutes]).sorted()
        preferences.set(presets, forKey: PreferenceKey.presets)
    }

    func removePreset(_ minutes: Int) {
        guard minutes != defaultMinutes, presets.contains(minutes) else { return }
        presets.removeAll { $0 == minutes }
        preferences.set(presets, forKey: PreferenceKey.presets)
        if phase == .ready, selectedMinutes == minutes {
            selectPreset(defaultMinutes)
        }
    }

    func setDefault(_ minutes: Int) {
        guard presets.contains(minutes) else { return }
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
            deadline = now.addingTimeInterval(pausedInterval)
            phase = .running
        }
    }

    func reset() {
        deadline = nil
        pausedInterval = 0
        phase = .ready
        remainingSeconds = selectedMinutes * 60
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
