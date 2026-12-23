# 모리 3D

앱의 캐릭터 41종(일반 37 + 계절 4)을 Blender로 만드는 도구예요. 모양 · 텍스처 · 노멀맵 · 털 · 움직임을 모두 코드로 만들어서, 숫자를 고치고 다시 돌리면 같은 결과가 나와요.

![모리 3D 41종](../../docs/images/mori-3d.png)

## 만들기

```bash
pip install "bpy==5.3.1" pillow scipy        # Python 3.13
python tools/mori3d/build.py --out tools/mori3d/out                           # 41종 전부
python tools/mori3d/build.py --out tools/mori3d/out --ids tori,mori           # 고른 것만
python tools/mori3d/build.py --out tools/mori3d/out --ids tori --no-export --render 440 --angles 0,35   # 미리보기만
```

`--part 0/4` … `3/4`로 네 프로세스에 나누면 4코어에서 전부 1분 남짓 걸려요. 결과는 커밋하지 않아요(`out/`).

| 폴더 | 내용 |
| --- | --- |
| `out/usdz` | iPhone(RealityKit · Quick Look)용 |
| `out/glb` | 웹 · 다른 3D 도구용 |
| `out/blend` | Blender에서 손으로 고칠 때 |
| `out/textures` | 색 1536px, 노멀 768px |

## 모델 규칙

- 앞은 glTF · USD에서 +Z, 위는 +Y. 바닥이 원점이고 키는 약 20cm예요.
- 오브젝트는 `<id>_Body` · `_Eyes` · `_Mouth` · `_Nose` · `_Fur` 등으로 나뉘어요. 표정을 바꿀 땐 눈 · 입만, 가볍게 할 땐 `_Fur`만 끄면 돼요.
- 3초 고리의 움직임이 들어 있어요: 숨쉬기 · 갸웃은 `mori_<id>`, 깜빡임은 `<id>_Eyes`.
- 삼각형은 1만 ~ 5만 개. 지도 핀처럼 여럿이 작게 나오는 곳은 털을 끄거나 더 줄여야 해요.

## 앱에 넣기

```bash
pip install usd-core                                                          # USDZ 묶기용
python tools/mori3d/app.py --out tools/mori3d/out/app --part 0/4              # 1/4, 2/4, 3/4도 같이
python tools/mori3d/pack_usdz.py tools/mori3d/out/app
python3 scripts/generate_xcodeproj.py                                         # 파일이 늘거나 줄었을 때
```

- `ios/SCOO/Resources/Mori/Mori-<id>.usdz`: 앱용 로우폴리 모델(색 · 노멀 512px, 움직임 없음. 앱이 움직여요). 윤곽이 `ERROR`(그림 너비의 0.28%)보다 틀어지지 않는 가장 성긴 격자를 조각마다 고르고, 정점 법선은 부드럽게 두고(소프트 엣지), 사라진 굴곡은 노멀맵에 구워요. 부분은 `Body` · `Fur` · `FurLow`(옷에 가려지는 털) · `Extra` · `Glass` · `Eyes` · `Face`(입 · 코) · `Cloth`(옷) · `Daisy`(만개).
- `MoriBig-<id>.webp`: 사진에 찍히는 1024px 그림. `app.py --big`으로 만들어요.
- `MoriGray-<id>.jpg`: 아기에게 다른 색을 입힐 때 쓰는 회색 텍스처.
- `Assets.xcassets`의 모리 그림과 데이지: 같은 모델을 앱의 카메라 자리에서 렌더한 PNG(512px). 카메라 숫자는 `app.py`와 `ios/SCOO/Mori3D/LiveMori.swift`의 `MoriStage`가 같아야 해요.
- 모양만 고쳤고 그림은 그대로면 `--mesh-only`가 빨라요.

## 고치기

- `characters.py`: 캐릭터마다 함수 하나. 숫자는 처음 2D 그림을 440×440으로 봤을 때의 픽셀 자리예요(2D 그림은 git 기록 `d7d60a7`에 있어요).
- `core.py`: 곡면(공 · 관 · 회전체), 얼굴 붙이기, 섬유 결, 텍스처 굽기.
- `viewer/index.html`: 3D 도감. 옆에 `glb/<id>.glb`와 `img/<id>.webp`를 두고 정적 서버로 열어요.

워치 "내 상태" 화면의 소품(방석 · 매트 · 차)은 `python tools/mori3d/props.py`로 그려요.
