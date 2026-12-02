import Foundation

/// What the app shares with the widget through the app group. Compiled into both the app and the widget.
enum WidgetShared {
    /// Must match the App Groups capability of both targets (SCOO.entitlements, SCOOWidget.entitlements).
    static let appGroup = "group.com.jeongmint.scoo"
    static let snapshotKey = "widgetSnapshot"
    static let pettedKey = "widgetPettedAt"
    /// How long the widget stays happy after being petted.
    static let happySeconds: TimeInterval = 8

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }
    static var container: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) }

    /// Small PNGs the app renders for the widget ("hero" = the floating character, "friend", "baby").
    static func imageURL(_ name: String) -> URL? { container?.appendingPathComponent("widget-\(name).png") }
}

/// Everything the widget shows, written by the app whenever the garden, the friend or a baby changes.
struct WidgetSnapshot: Codable, Equatable {
    struct Baby: Codable, Equatable {
        var title: String
        /// Older snapshots: photos left before bloom, from when babies grew with every photo.
        var photosLeft: Int
        /// In bloom (만개).
        var adult: Bool
        /// Added when babies grew by floating; older snapshots decode with nil.
        var name: String? = nil
        var level: Int? = nil
        /// 아기 / 성장 / 만개.
        var stage: String? = nil
        /// EXP still needed for the next stage, nil once in bloom.
        var toNextStage: Int? = nil

        /// The baby's line in the widget: its stage and what comes next.
        var line: String {
            if adult { return "만개했어요" }
            guard let level, let stage else { return "아기 · 사진 \(photosLeft)장 더" }
            if let toNextStage { return "LV.\(level) \(stage) · \(stage == "아기" ? "성장기" : "만개")까지 \(toNextStage) EXP" }
            return "LV.\(level) \(stage)"
        }
    }

    var name: String
    var level: Int
    /// EXP inside the current level, 0...99.
    var progress: Int
    var moments: Int
    var todayCount: Int
    /// The day `todayCount` belongs to.
    var today: Date
    var friendName: String?
    var baby: Baby?
    var updated: Date
    /// Glass bottles ready to open now (arrived, or the sea's answer is in). Older snapshots decode with nil.
    var bottlesReady: Int? = nil
    /// When the next bottles become ready, so the widget can show them without the app.
    var bottleTimes: [Date]? = nil

    /// Bottles ready at `date`: the ones ready when the app last wrote, plus the ones that have come since.
    func bottles(at date: Date) -> Int {
        (bottlesReady ?? 0) + (bottleTimes ?? []).filter { $0 <= date }.count
    }

    /// Photos taken on the day of `date`; zero once the day has turned over.
    func photosToday(at date: Date, calendar: Calendar = .current) -> Int {
        calendar.isDate(today, inSameDayAs: date) ? todayCount : 0
    }

    static let placeholder = WidgetSnapshot(name: "모리", level: 1, progress: 30, moments: 0, todayCount: 0,
                                            today: Date(), friendName: nil, baby: nil, updated: Date())

    static func load(from defaults: UserDefaults? = WidgetShared.defaults) -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: WidgetShared.snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to defaults: UserDefaults? = WidgetShared.defaults) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: WidgetShared.snapshotKey)
    }
}

/// Where the widget's buttons lead in the app (scoo:// is registered in the app's Info.plist).
enum WidgetLink {
    static let camera = URL(string: "scoo://camera")!
    static let bottles = URL(string: "scoo://bottles")!
}
