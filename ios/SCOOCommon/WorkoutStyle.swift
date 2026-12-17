import HealthKit

/// Workouts grouped by how Mori moves along: each group has its own action on the watch and its own look after the
/// workout on the iPhone. Shared by the iPhone app and the watch app.
enum WorkoutStyle: String, CaseIterable, Codable {
    /// 물: swimming, surfing, paddling, rowing, …
    case water
    /// 달리기·걷기: running, walking, treadmill, elliptical.
    case stride
    /// 오르기: hiking, climbing, stairs.
    case climb
    /// 바퀴: cycling.
    case wheel
    /// 근력: strength, core, HIIT, boxing.
    case strength
    /// 유연·호흡: yoga, pilates, stretching, tai chi, mindfulness.
    case flow
    /// 춤: dance, barre.
    case dance
    /// 라켓·공: racket and ball games.
    case rally
    /// 기타: everything else.
    case other

    init(_ type: HKWorkoutActivityType) {
        switch type {
        case .swimming, .surfingSports, .paddleSports, .waterPolo, .waterSports, .waterFitness, .rowing,
             .sailing, .underwaterDiving:
            self = .water
        case .running, .walking, .elliptical, .trackAndField, .wheelchairWalkPace, .wheelchairRunPace:
            self = .stride
        case .hiking, .climbing, .stairClimbing, .stairs, .stepTraining:
            self = .climb
        case .cycling, .handCycling:
            self = .wheel
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining, .crossTraining,
             .highIntensityIntervalTraining, .boxing, .kickboxing, .martialArts, .jumpRope:
            self = .strength
        case .yoga, .pilates, .flexibility, .mindAndBody, .taiChi, .cooldown, .preparationAndRecovery:
            self = .flow
        case .dance, .cardioDance, .socialDance, .barre, .gymnastics:
            self = .dance
        case .tennis, .badminton, .tableTennis, .squash, .racquetball, .pickleball, .soccer, .basketball,
             .volleyball, .baseball, .softball, .americanFootball, .australianFootball, .rugby, .handball,
             .hockey, .lacrosse, .cricket, .golf, .discSports:
            self = .rally
        default:
            self = .other
        }
    }

    /// The group's name, e.g. for a menu.
    var title: String {
        switch self {
        case .water: "물"
        case .stride: "달리기·걷기"
        case .climb: "오르기"
        case .wheel: "바퀴"
        case .strength: "근력"
        case .flow: "유연·호흡"
        case .dance: "춤"
        case .rally: "라켓·공"
        case .other: "기타"
        }
    }
}
