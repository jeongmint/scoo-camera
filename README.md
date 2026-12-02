# 스쿠카메라 (SCOO Camera) 🌱📸

**오늘의 한 컷, 초록이 되는 순간.**

화면에 떠 있는 작은 친구를 눌러 찍는 iPhone 빈티지 카메라예요. 함께 찍을수록 그 친구가 자라요.

<!-- 데모 영상: 실제 앱 20초 영상을 이 줄 자리에 넣어요. 찍는 법은 docs/demo-video.md -->

<p align="center">
  <img src="docs/images/friends.png" width="720" alt="스쿠카메라 친구들: 일반 37종과 계절 친구 4종">
</p>

## 어떤 앱이냐면

- **떠 있는 친구가 셔터예요.** 처음 켜면 지금 있는 시군구(전국 229곳)의 친구가 찾아와 같이 첫 사진을 찍어요.
- **함께 찍을수록 그 친구가 자라요.** 친구마다 레벨이 따로 있고, 레벨 2에 성장기, 3(약 13장)에 활짝 만개해요. 같이 사는 친구도 조금씩 같이 자라요.
- **친구를 늘려 가요.** 만개한 친구끼리 교배하고, 유리병에 띄워 모르는 사람과 입양을 주고받아요. 보낸 아이는 새 가족이 찍은 것을 편지로 알려 줘요.
- **옛날 디카 필터 여섯 가지.** Eternal · Vibey · Airy · Toasty · Mellow · Plush. 이름을 누르면 바뀌고, 찍은 날짜가 사진에 남아요. 사진은 이 iPhone에만 남아요.

기능 하나하나는 [기능 자세히](docs/features.md)에 있어요.

## 시작하기

Mac, Xcode 16 이상, iOS 17 이상 iPhone이 필요해요.

```sh
git clone https://github.com/jeongmint/scoo-camera.git
open scoo-camera/ios/SCOO.xcodeproj
```

1. SCOO·SCOOWidget target의 **Signing & Capabilities**에서 본인 Team을 골라요.
2. iPhone을 연결해 **Run (⌘R)**.
3. 카메라·위치를 허용하면 첫 친구가 찾아와요. 친구를 눌러 찰칵.

무료 개발자 계정으로 빌드돼요. 빌드 설정, 폴더 구성, 스크립트, 운영 방법은 [개발 메모](docs/development.md)에, 서버는 [supabase/README.md](supabase/README.md)에 있어요.

## 다음 버전

목표: **처음 켠 사람이 자기 동네 친구와 사진 한 장을 찍고, 그 친구가 자란 걸 알아차린다.**

| 우선순위 | 할 일 | 상태 |
| --- | --- | --- |
| P0 | 첫 친구를 카메라에 바로 띄우고 같이 첫 사진 찍기 | 완료 |
| P0 | 처음엔 촬영 동작 하나만 안내하기 | 완료 |
| P0 | Eternal 색감과 셔터를 실제 iPhone에서 확인하기 | 셔터 즉시 반응 완료 · [실기기 확인](docs/device-check.md) 남음 |
| P1 | 유리병 입양을 두 계정으로 끝까지 확인하기 | 완료 (실제 서버 11단계 통과) |
| P1 | 성장을 숫자보다 사진과 표정으로 보여 주기 | 완료 |
| P2 | README 첫 화면에 실제 앱 20초 영상 넣기 | 자리와 [촬영 대본](docs/demo-video.md) 준비 · 촬영 남음 |

출시 전에는 OpenAI 키 교체, Google 로그인 브랜드 인증, App Store 개인정보 표시가 남았어요. 앱 배포와 Apple 로그인·원격 푸시에는 유료 Apple 개발자 계정이 필요해요.

---

Little moments, little growth. **SCOO**
