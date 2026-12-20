# 개발 메모

빌드, 구성, 스크립트, 운영에 필요한 것들이에요. 짧은 소개는 [README](../README.md)에 있어요.

## 빌드 설정

- **무료 개발자 계정**으로 빌드돼요. Apple 로그인과 원격 푸시는 유료 계정(Apple Developer Program)이 필요해서 꺼 두었어요. 가입한 뒤 `python3 scripts/generate_xcodeproj.py --paid-team --team <팀 ID>`로 프로젝트를 다시 만들면 켜져요. `--team`을 주면 다시 만들어도 세 타깃의 Team이 유지돼요(팀 ID는 developer.apple.com › Account › Membership details의 10자리).
- **TestFlight**(유료 계정): App Store Connect에서 앱을 만들고(번들 ID `com.jeongmint.scoo`) → Xcode에서 scheme SCOO, 기기 'Any iOS Device'로 Product › Archive → Organizer › Distribute App › App Store Connect로 올려요. 처리되면 TestFlight 내부 테스트에 나를 넣고 iPhone TestFlight 앱에서 설치해요. 워치 앱은 iPhone Watch 앱에서 깔려요(Xcode에 워치를 연결할 필요 없어요).
- **위젯**은 App Groups `group.com.jeongmint.scoo`를 써요. Bundle ID를 바꿨다면 `ios/SCOO/Resources/SCOO.entitlements`, `ios/SCOOWidget/SCOOWidget.entitlements`, `ios/SCOOShared/WidgetShared.swift`의 `appGroup` 세 곳을 같이 바꿔요.
- 서버 공개 키(publishable)는 생성기에 들어 있어요. **secret / service_role 키와 OpenAI 키는 앱이나 저장소에 넣지 않아요.** OpenAI 키는 Supabase 함수 비밀값(`OPENAI_API_KEY`)에만 있어요.

카메라가 없는 시뮬레이터에서는 앨범에서 사진 불러오기로 해 볼 수 있어요. 시뮬레이터는 기본 위치가 미국이라, 위쪽 메뉴에서 위치를 서울(위도 37.56, 경도 126.97) 등으로 바꿔 주세요. 기기 안 AI 대답은 Xcode 26 · iOS 26 · Apple Intelligence가 되는 iPhone에서만 켜져요.

- **Apple Watch 앱**(`SCOOWatch`)은 iPhone 앱에 들어 있어서 iPhone 앱을 설치하면 짝지은 워치에 같이 설치돼요. 워치에서 바로 실행하려면 Xcode 위쪽 scheme을 SCOOWatch로 바꾸고 워치를 골라 Run해요. HealthKit capability가 iPhone 앱과 워치 앱 둘 다에 있어야 해요. 프로젝트는 `python3 scripts/generate_xcodeproj.py`로 다시 만들어요.
  - 워치에 안 깔리면: ① 워치 잠금 풀고 iPhone과 같은 Wi‑Fi에 둔 채 Xcode **Window › Devices and Simulators**에 워치가 보이는지 확인해요(처음엔 'Preparing'에 오래 걸려요). ② 워치 **설정 › 개인정보 보호 및 보안 › 개발자 모드**를 켜요(워치가 Xcode에 한 번 연결된 뒤에야 메뉴가 생겨요). ③ scheme을 **SCOOWatch**, 실행 기기를 워치로 골라 Run해요. 워치가 Xcode에 등록되기 전에 만든 서명에는 워치가 빠져 있어서, iPhone 앱만 설치해서는 워치 앱이 깔리지 않아요. ④ 그다음부턴 iPhone **Watch 앱 › 일반 › 앱 자동 설치**를 켜 두거나, Watch 앱 아래쪽 '설치 가능한 앱'에서 스쿠를 설치해요.
  - Xcode에서 iPhone 앱 Bundle Identifier를 바꿨다면 워치 앱 것도 `<그 값>.watchkitapp`로, 워치 앱의 `WKCompanionAppBundleIdentifier`도 같은 값으로 바꿔야 해요(`scripts/generate_xcodeproj.py`).

## 구성

```text
ios/
  SCOO.xcodeproj/        생성기로 만든 프로젝트 (python3 scripts/generate_xcodeproj.py)
  SCOO/
    App/                 시작점, 폰 알림
    Camera/              촬영, 대화 모드(음성 인식·목소리·기기 안 AI)
    Processing/          Eternal LUT, Vision, 사진 저장
    Models/              성장, 모리, 시군구, 유리병, 편지, 교배
    Server/              Supabase 연결, 로그인, 친구·편지, 운영자 모드
    Views/               카메라, 앨범, 지도, 유리병, 편지함, 도감, 설정
  SCOOWidget/            홈·잠금 화면 위젯, 산책 모드
  SCOOWatch/             Apple Watch 앱: 모리와 같이 수영하기(HKWorkoutSession, iPhone 앱에 들어가 설치돼요)
                         지금 상태 공유(누움·앉음·서 있음·걷기…를 친구 지도로), 녹화 모드
  SCOOTests/             성장, LUT, 시군구, 교배, 유리병, 편지, 알림, 운영자 모드 등
supabase/
  migrations/            표, 보안 규칙, 함수 (순서대로 적용)
  functions/             breed-image, pet-chat, kakao-login, push
  tests/                 로컬 PostgreSQL 시나리오
tools/
  activity/              워치 녹화로 자세 인식 정확도 재기, Create ML 데이터 만들기
```

명령행 빌드:

```sh
xcodebuild -project ios/SCOO.xcodeproj -scheme SCOO \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

이름에 못 쓰는 말은 `shared/blocked_words.txt` 한 곳에만 적어요. 고친 뒤 `python3 scripts/sync_blocked_words.py --migration`을 돌리면 앱 목록(`NameFilter.swift`)을 맞추고 서버에 적용할 새 마이그레이션을 만들어 줘요. 아무 옵션 없이 돌리면 앱과 서버 목록이 같은지만 확인해요.

프로젝트 파일은 생성기로 만들어요. Xcode에서 바꾼 프로젝트 설정은 다시 만들기 전에 생성기에도 넣어 주세요.

캐릭터 그림을 새로 넣을 때는 크기를 맞춰 주세요. `python3 scripts/check_character_sizes.py`가 작게 보이는 그림을 찾고, `--fit 아이디 원본.png`로 다른 모리들과 같은 크기(칸의 96%)로 맞춰요.

## 운영

- **운영자 모드**: 서버가 운영자로 표시한 계정에만 설정에 보여요(첫 모리 다시 받기, 모든 모리 열기, 1분 배송, 신고 처리). 운영자 지정은 SQL Editor에서 `update public.profiles set is_tester = true where id = '<계정 번호>';`로 해요.
- **신고 처리**: 운영자 모드 → 신고 처리에서 '문제 없음', '편지 지우기', '지우고 7일 정지' 중에 골라요.
- **남용 막기**: 대화 AI와 교배 그림은 계정별·전체 하루 한도가 있어요(익명 계정은 더 적게). 친구 코드는 하루 30번까지 넣을 수 있어요. 익명 가입 속도는 Supabase 대시보드 Authentication → Rate Limits에서 정해요.
- **프로젝트 멈춤 막기**: 무료 Supabase 프로젝트는 일주일 동안 요청이 적으면 멈춰요. GitHub Actions(`.github/workflows/keep-alive.yml`)가 매일 한 번 깨워요.
- **PR 리뷰**: PR을 열거나 커밋을 올리면 Claude가 리뷰하고 문제 있는 줄에 댓글을 달아요(`.github/workflows/claude-code-review.yml`). 승인 · 머지를 막지는 않아요. 저장소 시크릿 `CLAUDE_CODE_OAUTH_TOKEN`(Mac에서 `claude setup-token`)이 있어야 돌고, 없으면 건너뛰어요.

## 친구 상태 3D

워치 상태 → 친구 지도 3D 아바타 기능의 구성, 1~6주 차 진행 상황(테슬라 모드 포함), 실기기 체크리스트는 [friend-status-3d.md](friend-status-3d.md)에 있어요. 프로파일링은 [friend-3d-profiling.md](friend-3d-profiling.md), 60초 데모 대본은 [demo-video-friend-3d.md](demo-video-friend-3d.md)에. 순수 로직(`ios/SCOOCommon/FriendActivity.swift`, `AvatarPose.swift`)은 Xcode 없이도 Linux · macOS의 `swift test`로 돌려 볼 수 있게 Foundation만 써요.
