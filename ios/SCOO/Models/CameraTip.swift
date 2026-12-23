import Foundation

/// 처음엔 촬영 하나만: the one line of help under the camera. Before the first photo it only says how to shoot;
/// the other gestures are suggested one at a time as the user keeps taking photos, and never again once tried.
enum CameraTip: Equatable {
    case shoot, move, video, resize, talk

    /// Photos taken before each gesture is suggested.
    static let movePhotos = 3, videoPhotos = 6, resizePhotos = 8, talkPhotos = 10

    static func next(photos: Int, moved: Bool, filmed: Bool, talked: Bool, resized: Bool = true) -> CameraTip? {
        if photos == 0 { return .shoot }
        if photos >= movePhotos, !moved { return .move }
        if photos >= videoPhotos, !filmed { return .video }
        if photos >= resizePhotos, !resized { return .resize }
        if photos >= talkPhotos, !talked { return .talk }
        return nil
    }

    /// `name`: the floating one (a friend, a baby, or 모리).
    func text(name: String) -> String {
        switch self {
        case .shoot: return "\(LetterWords.withObjectParticle(name)) 눌러 찰칵"
        case .move: return "\(LetterWords.withObjectParticle(name)) 꾹 눌러 끌면 자리를 옮길 수 있어요"
        case .video: return "\(LetterWords.withObjectParticle(name)) 아래로 쓸면 동영상을 찍어요"
        case .resize: return "\(LetterWords.withObjectParticle(name)) 두 손가락으로 벌리면 커져요"
        case .talk: return "위의 말풍선을 누르면 \(LetterWords.withAnd(name)) 이야기해요"
        }
    }
}
