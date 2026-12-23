# 지도 방명록 친구 상태 3D: 1~6주 차 구현 메모

애플워치가 알아본 친구의 상태(누움 · 앉음 · 서 있음 · 걷기 · 뛰기 · 자전거 · 차량)를 지도 방명록 위 작은 3D 아바타로 보여 줘요. 이 문서는 코드가 어디에 있고, 실기기에서 무엇을 확인해야 하는지 적어요.

## 흐름

```text
워치 ActivitySensor ──8초 유지──▶ PhoneLink.sendActivity ──WatchConnectivity──▶ iPhone WatchBridge
   (CMMotionActivity + 손목 중력)        (sendMessage, 안 닿으면 applicationContext)
        │
        ▼
iPhone ActivityShare ──share_status(상태 + 100m 위치 + 공유 시간)──▶ Supabase friend_presence
                                                                      │ 15초마다 friends_nearby_v2
                                                                      ▼
친구 iPhone FriendMap ──▶ PlaceMapScreen ──▶ FriendPin ──▶ FriendAvatar3D (RealityKit)
```

## 1주 차: 상태가 친구에게 닿기

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| DB 상태 컬럼 · RPC | 서버 적용됨(2026-12-20) | |
| 마이그레이션 커밋 | 완료. 로컬 PostgreSQL 16 시나리오 통과 | `supabase/migrations/20261220113044_friend_activity.sql`, `supabase/tests/activity_scenario.sql` |
| watchOS 타깃 · `NSMotionUsageDescription` | 타깃은 이미 있음(`SCOOWatch`). 동작 권한 문구 추가. 스타터 zip 대신 기존 워치 앱에 붙임 | `ios/SCOOWatch/Info.plist` |
| 상태 인식 · 디바운스 | 완료(규칙 v0, 8초 유지, 같은 상태는 5분마다 다시 보내 30분 만료를 막되 1분 안엔 안 보냄) | `ios/SCOOCommon/FriendActivity.swift`, `ios/SCOOWatch/ActivitySensor.swift` |
| 워치 화면 | 시작 화면은 크라운으로 넘기는 두 쪽. 1쪽: 모리 · "수영 · 25m ›"(누르면 바꾸기) · **같이 시작**. 2쪽: **내 상태**(공유 켜기 · 끄기, 아래에 녹화 모드 · 배터리 기록). 1쪽 왼쪽 위 동그라미가 지금 공유 중인 상태를 보여 주고 누르면 2쪽으로 | `ios/SCOOWatch/ExerciseViews.swift`, `ios/SCOOWatch/ActivityViews.swift` |
| iPhone 업로드 | 지도 방명록 아래 **내 상태 공유** 스위치(기본 꺼짐). 끄면 `stop_status`로 지움(주변 친구 보기는 그대로). 서버 호출은 순서대로 하나씩, 끈 뒤에 늦게 끝난 업로드는 버림. 워치가 없으면 스위치 아래에서 상태를 직접 골라요(2시간 유지, 친구에게 `· 직접`으로 보임). 워치가 15분 안에 상태를 보냈으면 고르는 칸 대신 "워치가 상태를 알아서 바꿔요" | `ios/SCOO/Server/ActivityShare.swift` |
| 친구 지도 | 15초 폴링, 이모지 핀 → 3주 차에 3D로 교체(7번째 친구부터는 모리 그림과 이모지) | `ios/SCOO/Server/FriendMap.swift`, `ios/SCOO/Views/PlaceMapScreen.swift` |
| **실기기 확인** | 남음 | 아래 체크리스트 |

실기기 체크리스트 (폰 두 대 + 워치 하나):

1. `python3 scripts/generate_xcodeproj.py` → Xcode로 빌드. 빌드 에러는 이 단계에서 잡아요(이 코드는 Linux에서 순수 로직만 컴파일 · 테스트했고 Xcode 빌드는 아직이에요).
2. 테스트 계정과 친구 맺기(편지함 › 친구 코드).
3. 내 폰: 지도 방명록 › **내 상태 공유** 켜기 → 위치 허용.
4. 워치: 스쿠 › 크라운을 돌려 2쪽 **내 상태** › **친구에게 상태 공유** → 동작 및 피트니스 허용. 걷기 시작하고 8초 뒤 워치에 `걷는 중`.
5. 친구 폰: 지도 방명록에 내 아바타가 15초 안에 걷기로 보여요.
6. 의자에 앉기 → 워치가 `앉아 있어요`로 바뀌고 친구 폰 아바타가 웅크렸다 앉아요.
7. 내 폰에서 공유 끄기 → 친구 폰에서 15초 안에 사라져요.
8. 워치 없이: 워치 스쿠의 공유를 끄고, 내 폰 지도 방명록에서 `🪑 앉음`을 누르기 → 공유 시간 고르기 → 친구 폰에 `앉아 있어요 · 방금 · 직접`.
9. 지도 방명록은 오늘 찍은 사진부터 보여요. 위쪽 ‹ 로 지난 날을 넘기고, 사진 시트에서 친구 공개로 바꾸면 친구 폰 지도에도 100m 단위로 떠요(반응·한 줄 남기기).
10. 워치 상태 공유를 켠 채 워치로 수영(또는 요가 등)을 시작 → 8초 뒤 친구 폰에 `운동 중 · 수영 · 방금`, 모리는 폴짝폴짝 뛰어요. 운동을 끝내면 다시 자세로 돌아와요. 달리기 · 걷기 · 등산 · 자전거 운동은 뛰는 중 · 걷는 중 · 자전거로 보여요.

## 2주 차: 인식 정확도

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| 녹화 모드 | 완료. 라벨별 CSV → iPhone(지도 방명록 `…` › 워치 녹화 파일) → AirDrop | `ios/SCOOWatch/SensorRecorder.swift`, `ios/SCOO/Models/SensorRecordings.swift` |
| 정확도 비교표 | 도구 완료. 실제 녹화로 돌리기 남음 | `tools/activity/evaluate.py`, 사용법 `tools/activity/README.md` |
| Create ML 학습 | 데이터 내보내기 · 앱 쪽 모델 연결 완료. Mac에서 학습 남음 | `--createml`, `ios/SCOOWatch/LearnedPosture.swift` |
| 배터리 측정 | 워치에 측정 기록 화면 완료. 1시간 측정 남음 | `BatteryMeter` (`ActivitySensor.swift`), 워치 › 배터리 기록 |

## 3주 차: 지도 위 3D 아바타 (방식 A)

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| 캐릭터 + 동작 | 친구가 카메라에 띄운 모리가 그대로 나와요(2026-12-22, 사람 모양 로우폴리 리그를 대신함). 팔다리가 없어서 온몸으로 움직여요: 서기 숨쉬기 · 방석에 앉기 · 매트에 옆으로 누워 자기 · 뒤뚱뒤뚱 걷기 · 콩콩 뛰기 · 자전거 · 오픈카 · 운동은 폴짝폴짝 | `ios/SCOOCommon/AvatarPose.swift`, `MoriFigure` (`FriendAvatar3D.swift`) |
| 어떤 모리인지 | 서버 `profiles.hero`. 상태를 올릴 때와 편지함을 열 때 보내요. 아기는 `tori+sia`(모양+색). 예전 앱은 아기를 모리로 보여 줘요. 모르는 값이나 빈 값은 모리 | `ios/SCOO/Mori3D/MoriHero.swift` |
| USDZ 모델 | `ios/SCOO/Resources/Mori/Mori-<id>.usdz` 41개. 동작은 파일이 아니라 코드가 줘요 | `ios/SCOO/Mori3D/MoriModel.swift`, `tools/mori3d` |
| 워치 '내 상태' 화면 | 이모지 대신 띄운 모리가 방석에 앉고 매트에 누워요(그림을 움직이고, 소품은 3D 렌더 그림). 화면이 켜져 있고 그 쪽을 볼 때만 움직여요 | `StatusPose.swift`, `StatusScene`(`ActivityViews.swift`), `tools/mori3d/props.py` |
| `Annotation` 안 3D | 완료. `RealityView` 대신 비AR `ARView`(iOS 17 지원, 투명 배경이 확실한 방법) | `ios/SCOO/Views/FriendAvatar3D.swift` |
| 지도 heading · pitch 따라 회전 | 완료. heading은 작은 세상(바닥 · 걷는 고리)을 돌리고, pitch는 카메라를 60°→25°로 내려요 | `AvatarScene.aim` |
| 상태 머신 · 블렌딩 | 완료. 0.4초 smoothstep 블렌딩, 서기↔앉기는 웅크리기, 누움↔서기는 앉기를 거쳐요. 블렌딩 중 상태가 또 바뀌면 그 자리에서 이어서 | `AvatarAnimator`, `AvatarSystem` (RealityKit ECS) |
| 가짜 경로 그리지 않기 | 걷기 · 뛰기 · 자전거 · 차량은 제자리의 작은 고리를 돌고, 새 위치가 오면 핀이 1.2초 동안 부드럽게 옮겨가요 | `AvatarClip.loopAround`, `PlaceMapScreen` `.animation` |

3주 차까지의 순수 로직 테스트 14개는 Linux Swift 6.0.3에서 통과했어요. `FriendMapTests`와 RealityKit · WatchConnectivity 코드는 Xcode에서만 돌아가요.

## 4주 차: 3D 지도 (건물 세우기)

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| OSM 건물 | 완료. 친구 주변 300m의 z16 타일마다 Overpass에 건물(`building=*`)을 묻고 7일 동안 기기 캐시. 높이는 `height` › `building:levels`×3.2m › 12m | `ios/SCOO/Map3D/CityTiles.swift`, `OSMBuildings` |
| 좌표 · 돌출 | 완료. 친구 위치 원점 ENU(x 동, y 위, z 남), 귀 자르기 삼각분할, 벽 · 지붕 돌출, 구멍 없는 외곽선만 | `ios/SCOO/Map3D/CityGeometry.swift` |
| 타일당 메시 합치기 | 완료. 타일마다 몸통 1 + 외곽선 1 = 드로우콜 2개 | `Extruder.city`, `Map3DScene.loadCity` |
| 어두운 재질 | 완료. Metal 서피스 셰이더 4개(건물 · 모서리 · 바닥 격자 · 친구 둘레 빛), 셰이더가 없으면 기본 재질로 | `ios/SCOO/Map3D/Map3DShaders.metal`, `Map3DMaterials` |

## 5주 차: 지도에서 3D로 이어지기

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| 진입 | 친구 핀 탭 → 지도 카메라(중심 · 거리 · heading · pitch)를 그대로 3D 카메라로 바꿔 시작 | `Map3DCamera.fromMap`, `PlaceMapScreen.openMap3D` |
| 착지 비행 | 1.8초, 구면 좌표 + 거리는 로그로 보간해서 높은 곳에서도 일정한 속도로 내려와요. 끝은 친구 뒤 45° · 90m | `Map3DCamera.blend`, `Map3DCamera.follow` |
| 둘러보기 | 드래그하면 친구 둘레로 궤도 회전(비행 중이면 바로 끝내고). 장면은 연 순간의 친구 위치 기준이고, 걷는 친구를 따라 움직이는 건 다음 단계 | `Map3DScene.turn(by:)`, `Map3DView` |
| 사진 카드 | 내 사진 중 친구 300m 안에서 찍은 것을 그 자리 공중에 카드로(384px 썸네일, 최대 6장) | `PlaceMapScreen.photoCards(near:)` |
| 아바타 | 지도와 같은 모리(`MoriFigure`)를 6배로 | `Map3DScene.avatarScale` |

## 6주 차: 마무리

| 할 일 | 상태 | 어디 |
| --- | --- | --- |
| 시간 제한 공유 | 1시간 · 오늘까지 · 끌 때까지. 시간이 지나면 앱이 열릴 때 지워요 | `ActivityShare.Span` |
| 개인정보 | App Store 답변(피트니스 체크, 정확한 위치에 상태 공유 추가), 개인정보 처리방침, 앱 안 화면 수정 | `docs/app-privacy-answers.md`, `docs/privacy-policy.html`, `PrivacyScreen.swift` |
| 프로파일링 | 절차 · 결과표 · 안 나올 때 순서. 앱 안 `통계` 토글 | [friend-3d-profiling.md](friend-3d-profiling.md) |
| 데모 영상 60초 | 대본 | [demo-video-friend-3d.md](demo-video-friend-3d.md) |
| 기술 블로그 · 이력서 | 초안(숫자는 실측 뒤 채우기) | [friend-3d-story.md](friend-3d-story.md) |

순수 로직 테스트는 모두 24개(상태 · 규칙 · 디바운스 · 포즈 · 블렌딩 · 타일 · 돌출 · 카메라)가 Linux Swift 6.0.3에서 통과했어요.

## 알아 둘 것

- **App Store**: 워치의 확장 실행 세션(`physical-therapy`)은 데모 · 측정용이에요. 심사에서 용도를 물을 수 있어서, 출시 전에 빼거나 공유를 화면이 켜진 동안으로 줄일지 정해야 해요.
- **개인정보**: 6주 차에 답변 · 처리방침 · 앱 화면을 고쳤어요. `PrivacyInfo.xcprivacy`는 그대로예요(추적 없음, 수집 항목 선언은 App Store Connect 답변에서).
- **OpenStreetMap**: 3D 지도는 타일 경계 상자만 Overpass(overpass-api.de)에 보내요. 사용자 정보는 안 보내지만 공용 서버라 출시 전에 요청 빈도(타일당 7일 캐시)를 지키고, 화면에 `© OpenStreetMap contributors`를 둬요. 한국은 건물 높이가 비어 있는 곳이 많아 12m 블록이 자주 나와요.
- **백그라운드 위치**: 워치가 iPhone 앱을 백그라운드에서 깨우면 새 위치를 받을 수 없어서, 15분 안의 마지막 위치를 써요. 그보다 오래되면 상태만 바꾸고 위치는 그대로 둬요.
- **Realtime**: `friend_presence`에 읽기 정책이 없어 폴링해요(15초). 리스크 표대로 지도 열렸을 때 5초나 Realtime Broadcast로 줄일 수 있어요.
