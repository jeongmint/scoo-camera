import Foundation
func json(_ p: AvatarPose) -> [String: Any] {
    ["height": p.height, "bodyPitch": p.bodyPitch, "offsetX": p.offsetX, "offsetZ": p.offsetZ, "yaw": p.yaw,
     "pitch": p.pitch, "roll": p.roll, "breath": p.breath, "prop": p.prop.rawValue, "propWeight": p.propWeight]
}
let shots: [(String, AvatarClip, Double)] = [
    ("서 있음", .state(.standing), 1.0), ("앉음", .state(.sitting), 1.0), ("누움", .state(.lying), 1.0),
    ("걷기", .state(.walking), 0.275), ("뛰기", .state(.running), 0.155), ("자전거", .state(.cycling), 0.2),
    ("차량", .state(.vehicle), 0.5), ("운동 중", .state(.exercising), 0.4), ("웅크리기 (전환)", .crouch, 0),
]
let out = shots.map { name, clip, t -> [String: Any] in
    var pose = json(clip.pose(at: t)); pose["name"] = name
    // Each figure at the loop centre, turned 0.5 rad from its real yaw for a three-quarter view.
    pose["offsetX"] = Float(0); pose["offsetZ"] = Float(0); pose["yaw"] = (name == "누움" ? Float(0) : Float.pi) - 0.5
    return pose
}
let data = try! JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted])
FileManager.default.createFile(atPath: CommandLine.arguments[1], contents: data)
