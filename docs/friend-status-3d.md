# 지도 방명록 친구 상태 3D: 1~3주 차 구현 메모

애플워치가 알아본 친구의 상태(누움 · 앉음 · 서 있음 · 걷기 · 뛰기 · 자전거 · 차량)를 지도 방명록 위 작은 3D 아바타로 보여 줘요. 이 문서는 코드가 어디에 있고, 실기기에서 무엇을 확인해야 하는지 적어요.

## 흐름

```text
워치 ActivitySensor ──8초 유지──▶ PhoneLink.sendActivity ──WatchConnectivity──▶ iPhone WatchBridge
   (CMMotionActivity + 손목 중력)        (sendMessage, 안 닿으면 applicationContext)
        │
        ▼
iPhone ActivityShare ──share_presence(100m) + share_activity──▶ Supabase friend_presence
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
| 워치 화면 | 시작 화면 맨 아래 **지금 상태 공유** | `ios/SCOOWatch/ActivityViews.swift` |
| iPhone 업로드 | 지도 방명록 아래 **내 상태 공유** 스위치(기본 꺼짐). 끄면 `stop_presence`로 위치와 상태를 같이 지움 | `ios/SCOO/Server/ActivityShare.swift` |
| 친구 지도 | 15초 폴링, 이모지 핀 → 3주 차에 3D로 교체(7번째 친구부터는 이모지) | `ios/SCOO/Server/FriendMap.swift`, `ios/SCOO/Views/PlaceMapScreen.swift` |
| **실기기 확인** | 남음 | 아래 체크리스트 |

실기기 체크리스트 (폰 두 대 + 워치 하나):

1. `python3 scripts/generate_xcodeproj.py` → Xcode로 빌드. 빌드 에러는 이 단계에서 잡아요(이 코드는 Linux에서 순수 로직만 컴파일 · 테스트했고 Xcode 빌드는 아직이에요).
2. 테스트 계정과 친구 맺기(편지함 › 친구 코드).
3. 내 폰: 지도 방명록 › **내 상태 공유** 켜기 → 위치 허용.
4. 워치: 스쿠 › **지금 상태 공유** → 동작 및 피트니스 허용. 걷기 시작하고 8초 뒤 워치에 `걷는 중`.
5. 친구 폰: 지도 방명록에 내 아바타가 15초 안에 걷기로 보여요.
6. 의자에 앉기 → 워치가 `앉아 있어요`로 바뀌고 친구 폰 아바타가 웅크렸다 앉아요.
7. 내 폰에서 공유 끄기 → 친구 폰에서 15초 안에 사라져요.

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
| 캐릭터 + 동작 6개 | 절차적 로우폴리 리그로 먼저 구현(상자 · 구 30개 남짓, 정점 2천 개 이하). 서기 숨쉬기 · 앉기 · 누워 숨쉬기 · 걷기 · 뛰기 · 자전거 · 차량(작은 차) | `ios/SCOOCommon/AvatarPose.swift` |
| USDZ 캐릭터 | 넣을 자리 준비 완료: `ios/SCOO/Resources/Avatar/Avatar-standing.usdz`(모델 + 숨쉬기)와 `Avatar-<상태>.usdz`(같은 뼈대, 동작 하나씩). 넣으면 절차적 리그 대신 재생 | `UsdzAvatar` (`FriendAvatar3D.swift`) |
| `Annotation` 안 3D | 완료. `RealityView` 대신 비AR `ARView`(iOS 17 지원, 투명 배경이 확실한 방법) | `ios/SCOO/Views/FriendAvatar3D.swift` |
| 지도 heading · pitch 따라 회전 | 완료. heading은 작은 세상(바닥 · 걷는 고리)을 돌리고, pitch는 카메라를 60°→25°로 내려요 | `AvatarScene.aim` |
| 상태 머신 · 블렌딩 | 완료. 0.4초 smoothstep 블렌딩, 서기↔앉기는 웅크리기, 누움↔서기는 앉기를 거쳐요. 블렌딩 중 상태가 또 바뀌면 그 자리에서 이어서 | `AvatarAnimator`, `AvatarSystem` (RealityKit ECS) |
| 가짜 경로 그리지 않기 | 걷기 · 뛰기 · 자전거 · 차량은 제자리의 작은 고리를 돌고, 새 위치가 오면 핀이 1.2초 동안 부드럽게 옮겨가요 | `AvatarClip.loopAround`, `PlaceMapScreen` `.animation` |

순수 로직(상태 · 규칙 · 디바운스 · 포즈 · 블렌딩) 테스트 14개는 Linux Swift 6.0.3에서 통과했어요. `FriendMapTests`와 RealityKit · WatchConnectivity 코드는 Xcode에서만 돌아가요.

## 알아 둘 것

- **App Store**: 워치의 확장 실행 세션(`physical-therapy`)은 데모 · 측정용이에요. 심사에서 용도를 물을 수 있어서, 출시 전에 빼거나 공유를 화면이 켜진 동안으로 줄일지 정해야 해요.
- **개인정보**: 상태 공유가 생겨서 `docs/privacy-policy.html`, `docs/app-privacy-answers.md`(위치 · 동작 데이터를 친구에게 보여 줌)를 출시 전에 고쳐야 해요. 이번엔 손대지 않았어요.
- **백그라운드 위치**: 워치가 iPhone 앱을 백그라운드에서 깨우면 새 위치를 받을 수 없어서, 15분 안의 마지막 위치를 써요. 그보다 오래되면 상태만 바꾸고 위치는 그대로 둬요.
- **Realtime**: `friend_presence`에 읽기 정책이 없어 폴링해요(15초). 리스크 표대로 지도 열렸을 때 5초나 Realtime Broadcast로 줄일 수 있어요.
