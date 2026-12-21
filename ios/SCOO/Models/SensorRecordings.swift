import Foundation

/// Labeled wrist recordings sent from the watch's 녹화 모드 (week 2). Kept in Application Support/Recordings and
/// shared from the map guestbook's menu (AirDrop to a Mac for `tools/activity` and Create ML). Never uploaded.
enum SensorRecordings {
    static var folder: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Keeps a received file (called from the WatchConnectivity queue, before the system deletes it). The file name
    /// is the recording's id ("sitting_20261220-213000.csv"): the same recording sent twice ends up as one file, and
    /// an earlier copy is only replaced once the new one is safely in the folder. Throws when it could not be kept,
    /// so the watch keeps its original and sends it again.
    static func keep(_ url: URL, metadata: [String: Any]) throws {
        let manager = FileManager.default
        let folder = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recordings", isDirectory: true)
        // Created here with `try` (the `folder` property ignores a failure), so a failure is reported.
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        let incoming = folder.appendingPathComponent(".incoming-" + UUID().uuidString)
        try manager.copyItem(at: url, to: incoming)
        do {
            if manager.fileExists(atPath: target.path) {
                _ = try manager.replaceItemAt(target, withItemAt: incoming)
            } else {
                try manager.moveItem(at: incoming, to: target)
            }
        } catch {
            try? manager.removeItem(at: incoming)
            throw error
        }
    }

    /// Newest first.
    static func all() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "csv" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func delete(_ url: URL) { try? FileManager.default.removeItem(at: url) }

    /// "sitting_20261220-213000.csv" → (.sitting, the date).
    static func describe(_ url: URL) -> (label: FriendActivity?, date: Date?) {
        let parts = url.deletingPathExtension().lastPathComponent.split(separator: "_", maxSplits: 1)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return (parts.first.flatMap { FriendActivity(rawValue: String($0)) }, parts.count > 1 ? formatter.date(from: String(parts[1])) : nil)
    }
}
