# 아바타 미리보기 (`docs/images/friend-avatar-rig.png`)

Xcode 없이 친구 아바타를 이미지로 확인해요. 포즈는 실제 Swift 코드(`ios/SCOOCommon/AvatarPose.swift`)가 내보내고, 장면은 `AvatarRig.build`·`AvatarRig.apply`와 같은 치수·회전 규칙으로 three.js가 그려요.

```sh
# 1) 포즈 내보내기 (Swift 5.9+, Linux도 돼요)
mkdir -p /tmp/posedump/Sources/dump && cd /tmp/posedump
printf '// swift-tools-version:5.9\nimport PackageDescription\nlet package = Package(name: "dump", targets: [.executableTarget(name: "dump")])\n' > Package.swift
cp <repo>/ios/SCOOCommon/{FriendActivity,AvatarPose}.swift Sources/dump/ && cp <repo>/tools/avatar-preview/dump_poses.swift Sources/dump/main.swift
swift run dump <repo>/tools/avatar-preview/poses.json
# 2) 그리기 (three@0.170.0, playwright)
cd <repo>/tools/avatar-preview && npm i three@0.170.0 playwright && python3 -m http.server 8765 &
node shot.js ../../docs/images/friend-avatar-rig.png
```

`AvatarRig`의 치수나 회전 규칙을 바꾸면 `index.html`의 `build`·`apply`도 같이 바꿔요. 그림에선 모두 3/4 정면으로 돌려 보여 줘요(지도에선 제자리 상태가 카메라를 보고, 움직이는 상태는 고리를 따라 돌아요).
