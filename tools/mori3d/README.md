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

## 고치기

- `characters.py`: 캐릭터마다 함수 하나. 숫자는 앱 그림을 440×440으로 봤을 때의 픽셀 자리라, 그림에서 재서 그대로 적으면 돼요.
- `core.py`: 곡면(공 · 관 · 회전체), 얼굴 붙이기, 섬유 결, 텍스처 굽기.
- `viewer/index.html`: 3D 도감. 옆에 `glb/<id>.glb`와 `img/<id>.webp`를 두고 정적 서버로 열어요.
