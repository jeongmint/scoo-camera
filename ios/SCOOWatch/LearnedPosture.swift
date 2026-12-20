import Foundation
import CoreML

/// v1 자세 인식: a Create ML activity classifier trained on the recordings (`tools/activity/README.md`), used in place
/// of the wrist rules for postures once `PostureClassifier.mlmodel` is in `ios/SCOOWatch/` (the project generator adds
/// it and Xcode compiles it). Without the file the app keeps the rules, so nothing breaks before training.
///
/// Read through `MLModel` rather than the generated class, so the code builds with or without the model: every input
/// named like a recording column (`gravity_x`, …) gets the last `window` readings, `stateIn` starts empty.
final class LearnedPosture {
    private let model: MLModel
    private let window: Int
    private let columns: [String]
    private let stateName: String?
    private let stateShape: [NSNumber]
    private let labelName: String
    private let probabilitiesName: String?

    static func load() -> LearnedPosture? {
        guard let url = Bundle.main.url(forResource: "PostureClassifier", withExtension: "mlmodelc"),
              let model = try? MLModel(contentsOf: url) else { return nil }
        return LearnedPosture(model)
    }

    private init?(_ model: MLModel) {
        let description = model.modelDescription
        let known = ["gravity_x", "gravity_y", "gravity_z", "accel_x", "accel_y", "accel_z"]
        let inputs = description.inputDescriptionsByName
        columns = known.filter { inputs[$0]?.type == .multiArray }
        guard let first = columns.first, let shape = inputs[first]?.multiArrayConstraint?.shape.last?.intValue, shape > 0,
              let label = description.predictedFeatureName else { return nil }
        self.model = model
        window = shape
        let state = inputs.first { $0.key.lowercased().contains("state") && $0.value.type == .multiArray }
        stateName = state?.key
        stateShape = state?.value.multiArrayConstraint?.shape ?? []
        labelName = label
        probabilitiesName = description.predictedProbabilitiesName
    }

    /// A posture and how sure, or nil when there are too few readings or the model says something moving
    /// (moving belongs to the coprocessor).
    func predict(_ samples: [WristSample]) -> (activity: FriendActivity, confidence: Double)? {
        guard samples.count >= window else { return nil }
        let recent = Array(samples.suffix(window))
        var features: [String: MLFeatureValue] = [:]
        for column in columns {
            guard let array = try? MLMultiArray(shape: [NSNumber(value: window)], dataType: .double) else { return nil }
            for (index, sample) in recent.enumerated() {
                array[index] = NSNumber(value: Self.value(column, of: sample))
            }
            features[column] = MLFeatureValue(multiArray: array)
        }
        if let stateName, let state = try? MLMultiArray(shape: stateShape, dataType: .double) {
            for index in 0..<state.count { state[index] = 0 }
            features[stateName] = MLFeatureValue(multiArray: state)
        }
        guard let input = try? MLDictionaryFeatureProvider(dictionary: features),
              let output = try? model.prediction(from: input),
              let raw = output.featureValue(for: labelName)?.stringValue,
              let activity = FriendActivity(rawValue: raw), !activity.isMoving else { return nil }
        let probability = probabilitiesName.flatMap { output.featureValue(for: $0)?.dictionaryValue[raw]?.doubleValue } ?? 0.6
        return (activity, probability)
    }

    private static func value(_ column: String, of sample: WristSample) -> Double {
        switch column {
        case "gravity_x": sample.gravity.x
        case "gravity_y": sample.gravity.y
        case "gravity_z": sample.gravity.z
        case "accel_x": sample.acceleration.x
        case "accel_y": sample.acceleration.y
        default: sample.acceleration.z
        }
    }
}
