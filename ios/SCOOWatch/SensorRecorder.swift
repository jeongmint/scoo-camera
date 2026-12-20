import Foundation

/// 녹화 모드 (2주 차): records the wrist while the wearer holds one posture, as a CSV with that label, and hands the
/// file to the iPhone (Files app › 스쿠 › Recordings). `tools/activity` turns the recordings into an accuracy table
/// for the rules and a training set for Create ML.
///
/// Columns: `t` (seconds from the start), `label`, `gravity_x/y/z` and `accel_x/y/z` (g, the watch's frame — the same
/// names a learned model reads), and what the motion coprocessor said (`motion`, `motion_confidence`).
@MainActor
final class SensorRecorder: ObservableObject {
    static let shared = SensorRecorder()
    static let header = "t,label,gravity_x,gravity_y,gravity_z,accel_x,accel_y,accel_z,motion,motion_confidence"

    @Published private(set) var label: FriendActivity?
    @Published private(set) var startedAt: Date?
    @Published private(set) var count = 0
    /// Recordings the iPhone has not saved yet.
    @Published private(set) var pending = 0
    /// Why the last hand-over to the iPhone did not work (it is retried).
    @Published var transferProblem: String?

    private var handle: FileHandle?
    private var file: URL?
    private var firstTime: TimeInterval?
    private var buffer: [String] = []

    private var folder: URL {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    init() { refreshPending() }

    func start(_ label: FriendActivity) {
        guard self.label == nil else { return }
        let stamp = Self.stamp.string(from: Date())
        let url = folder.appendingPathComponent("\(label.rawValue)_\(stamp).csv")
        guard FileManager.default.createFile(atPath: url.path, contents: Data((Self.header + "\n").utf8)),
              let handle = try? FileHandle(forWritingTo: url) else { return }
        handle.seekToEndOfFile()
        self.handle = handle
        file = url
        self.label = label
        startedAt = Date()
        count = 0
        firstTime = nil
        ActivitySensor.shared.onSample = { [weak self] sample, reading in self?.write(sample, reading) }
        ActivitySensor.shared.acquire("record")
    }

    /// Ends the recording and sends it to the iPhone. Recordings under 30 seconds are thrown away.
    func stop() {
        guard let label, let file, let startedAt else { return }
        ActivitySensor.shared.onSample = nil
        ActivitySensor.shared.release("record")
        flush()
        try? handle?.close()
        handle = nil
        let seconds = Date().timeIntervalSince(startedAt)
        self.label = nil
        self.file = nil
        self.startedAt = nil
        if seconds < 30 {
            try? FileManager.default.removeItem(at: file)
        } else {
            PhoneLink.shared.sendRecording(file, metadata: ["label": label.rawValue, "seconds": seconds,
                                                            "rate": ActivitySensor.shared.rate])
        }
        refreshPending()
    }

    /// Finished CSVs still on the watch (not the one being recorded).
    func finishedRecordings() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "csv" && $0.lastPathComponent != file?.lastPathComponent }
    }

    /// The iPhone saved this recording: the watch copy can go.
    func delivered(_ name: String) {
        guard !name.contains("/"), name.hasSuffix(".csv"), name != file?.lastPathComponent else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        refreshPending()
        if pending == 0 { transferProblem = nil }
    }

    func refreshPending() {
        pending = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".csv") }.count
            - (label == nil ? 0 : 1)
    }

    private func write(_ sample: WristSample, _ reading: MotionReading?) {
        guard let label else { return }
        let start = firstTime ?? sample.time
        firstTime = start
        let g = sample.gravity, a = sample.acceleration
        let values = [sample.time - start, g.x, g.y, g.z, a.x, a.y, a.z].map { String(format: "%.4f", $0) }
        buffer.append("\(values[0]),\(label.rawValue),\(values[1...].joined(separator: ",")),\(reading?.kind.rawValue ?? "none"),\(reading?.confidence ?? -1)")
        count += 1
        if buffer.count >= 50 { flush() }
    }

    private func flush() {
        guard !buffer.isEmpty, let handle else { return }
        handle.write(Data((buffer.joined(separator: "\n") + "\n").utf8))
        buffer = []
    }

    private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
