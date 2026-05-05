import Foundation
import Observation

/// "Shelf Life" — how long stashed items live before automatic cleanup.
enum ShelfLife: String, CaseIterable, Identifiable {
    case never
    case onRelaunch     // purge everything when the app cold-starts
    case oneHour
    case eightHours
    case twentyFourHours
    case oneWeek

    var id: String { rawValue }

    var label: String {
        switch self {
        case .never:            return "Keep forever"
        case .onRelaunch:       return "Until I quit Shelfish"
        case .oneHour:          return "1 hour"
        case .eightHours:       return "8 hours"
        case .twentyFourHours:  return "24 hours"
        case .oneWeek:          return "1 week"
        }
    }

    /// Time-interval cutoff. nil means "don't purge by age."
    var maxAge: TimeInterval? {
        switch self {
        case .never, .onRelaunch:  return nil
        case .oneHour:             return 60 * 60
        case .eightHours:          return 60 * 60 * 8
        case .twentyFourHours:     return 60 * 60 * 24
        case .oneWeek:             return 60 * 60 * 24 * 7
        }
    }
}

/// Polls every few minutes while the app is running and purges items past their shelf life.
@MainActor
final class ShelfLifeManager {
    static let userDefaultsKey = "ShelfLife"

    private let viewModel: ShelfViewModel
    private var timer: Timer?

    init(viewModel: ShelfViewModel) {
        self.viewModel = viewModel
    }

    static var current: ShelfLife {
        get {
            let raw = UserDefaults.standard.string(forKey: userDefaultsKey) ?? ShelfLife.twentyFourHours.rawValue
            return ShelfLife(rawValue: raw) ?? .twentyFourHours
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: userDefaultsKey)
        }
    }

    func start() {
        // Honor "until I quit": purge everything except pinned items on launch.
        if Self.current == .onRelaunch {
            viewModel.clearUnpinned()
        }

        purge()

        // Every 5 minutes is plenty — items only need to disappear "soon",
        // not on the dot. Save the wakeups.
        let interval: TimeInterval = 60 * 5
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.purge() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func purge() {
        guard let maxAge = Self.current.maxAge else { return }
        let cutoff = Date().addingTimeInterval(-maxAge)
        viewModel.purgeOlderThan(cutoff)
    }
}
