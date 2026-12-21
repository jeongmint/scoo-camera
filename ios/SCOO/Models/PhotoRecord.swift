import Foundation
import ImageIO

/// Where a photo was taken, for the map guestbook. Stored on the device; a photo shared with friends (친구 공개) also
/// goes to the server rounded to about 100 m (`Guestbook`).
struct PhotoLocation: Codable, Equatable {
    var latitude: Double
    var longitude: Double

    /// GPS from an imported photo's metadata, if it has any.
    static func fromImageData(_ data: Data) -> PhotoLocation? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return nil }
        let south = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S"
        let west = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W"
        return PhotoLocation(latitude: south ? -latitude : latitude, longitude: west ? -longitude : longitude)
    }
}

struct PhotoRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let date: Date
    let filename: String
    let filter: String
    let isFood: Bool
    let mode: CaptureMode
    let experience: Int
    let bonus: Int
    let classificationNote: String
    /// Added later; older records decode with nil.
    var location: PhotoLocation? = nil
    /// For video moments: the clip next to the poster JPEG in `filename`.
    var videoFilename: String? = nil
    /// Who floated when it was taken (its EXP went to that one): "friend:<id>", "baby:<id>", or an older species id.
    var friend: String? = nil
    /// When the picture itself was taken, if that is not when it was added (an imported photo keeps its own date).
    /// `date` stays the moment it came into the app (today's photos, missions). Older records decode with nil.
    var takenAt: Date? = nil
    /// 친구 공개 in the map guestbook (uploaded, `Guestbook.share`). Nil or false: 나만 보기.
    var shared: Bool? = nil

    /// The day to print and to give the Photos app: the picture's own date.
    var shotDate: Date { takenAt ?? date }

    /// Whether this photo was taken with `friend` floating. New photos name the friend ("friend:<id>"); older ones
    /// only the kind, which counts only when no other friend of that kind was here yet (so it can only be this one).
    func taken(with friend: OwnedFriend, among friends: [OwnedFriend]) -> Bool {
        guard let tag = self.friend else { return false }
        if let id = Floater.friendID(tag) { return id == friend.id }
        guard tag == friend.species, friend.since <= date else { return false }
        return friends.filter { $0.species == friend.species && $0.since <= date }.count == 1
    }

    var isVideo: Bool { videoFilename != nil }
    var isShared: Bool { shared == true }
}

struct GardenSnapshot: Codable {
    var name = "모리"
    var experience = 0
    var moments = 0
    var birthday = Date()
    var photos: [PhotoRecord] = []
}

struct ProcessedPhoto {
    let jpeg: Data
    let isFood: Bool
    let bonus: Int
    let classificationNote: String
    /// Apple Vision scene labels seen in the photo (for 오늘의 미션).
    var labels: [String] = []
}

enum SCOOError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}
