# 자세 인식 정확도와 학습 (`tools/activity`)

워치가 손목만으로 누움 · 앉음 · 서 있음을 가르는 규칙(v0)을 실제 녹화로 재고, Create ML로 학습한 모델(v1)과 비교해요. 결과 표는 README · 블로그의 "손목 센서만으로 앉음과 서 있음을 가른 방법과 정확도 변화"에 그대로 써요.

## 1. 녹화하기 (워치)

1. 워치 스쿠 › **지금 상태 공유** › **녹화 모드**.
2. 자세를 고르고 **녹화 시작** → 그 자세로 10분쯤 있다가 **끝내고 iPhone으로**. 30초보다 짧으면 버려요.
3. 자세마다 10분씩, 가능하면 **두세 번에 나눠서** 녹화해요(평가가 녹화 단위로 하나씩 빼고 시험하기 때문에 한 번짜리 자세는 학습 기준선에서 손해를 봐요).
   - 누움: 바로 · 옆으로 · 엎드려 섞어서
   - 앉음: 책상에 손 · 무릎 위 손 · 휴대폰 보는 손
   - 서 있음: 팔 내림 · 주머니 손 · 휴대폰 보는 손 (규칙이 제일 많이 틀릴 곳)
   - 걷기 · 뛰기 · 자전거 · 차량은 보조 프로세서가 판단해서, 녹화는 확인용으로 짧게만
4. 빈도(5Hz / 10Hz)는 **지금 상태** 화면 맨 아래에서 골라요. 10Hz로 녹화하면 5Hz로 다시 재생해 볼 수 있어요.

녹화 파일은 iPhone 스쿠 › 지도 방명록 › 왼쪽 위 `…` › **워치 녹화 파일**에 모여요. **모두 보내기**로 Mac에 AirDrop해요. 서버로는 보내지 않아요.

## 2. 정확도 재기

```sh
python3 tools/activity/evaluate.py ~/Downloads/recordings --rate 5 --report docs/activity-accuracy.md --createml ~/Downloads/createml
```

- 워치와 똑같이 10초 창을 2초마다 보고, 규칙의 기준값은 `ios/SCOOCommon/FriendActivity.swift`에서 직접 읽어요(코드에서 숫자를 바꾸면 평가도 따라가요).
- **v0 규칙**과 **학습 기준선**(창 특징의 k-NN, 녹화 하나씩 빼고 시험) 두 표가 나와요. 기준선은 학습으로 얼마나 나아질 수 있는지 미리 보는 용도이고 앱에 들어가지 않아요.
- 파이썬 표준 라이브러리만 써요. 테스트: `python3 -m unittest tools/activity/test_evaluate.py` (가짜 녹화로 돌려요. 그 결과는 실제 정확도가 아니에요).

## 3. Create ML로 학습하기 (Mac)

1. Xcode › Open Developer Tool › **Create ML** › 새 프로젝트 › **Activity Classification**.
2. Training Data에 `createml/train`, Testing Data에 `createml/test`를 넣어요(폴더 이름이 라벨이에요).
3. Features: `gravity_x`, `gravity_y`, `gravity_z`, `accel_x`, `accel_y`, `accel_z`.
4. **Prediction Window Size**: 50 (5Hz × 10초, 워치와 같은 창). 데이터는 `--rate`로 다시 샘플링돼 나와요(출력에 창 크기가 찍혀요). 10Hz로 학습하려면 `--rate 10`, 창 100, 워치도 10Hz로.
5. Train → Evaluation 탭의 정확도를 위 표 옆에 적어요.
6. Output에서 모델을 `PostureClassifier.mlmodel` 이름으로 내보내 `ios/SCOOWatch/`에 넣고 `python3 scripts/generate_xcodeproj.py`.

워치는 번들에 `PostureClassifier`가 있으면 자세(누움 · 앉음 · 서 있음)만 모델로 판단하고(`LearnedPosture.swift`), 움직임은 계속 보조 프로세서가 판단해요. 지금 상태 화면에 `학습 모델`이라고 떠요. 모델이 없으면 규칙 그대로예요.

## 4. 배터리 재기

1. 워치를 100%에 가깝게 충전하고 다른 앱을 닫아요.
2. 지금 상태 공유를 켜고 **1시간** 둬요(손목에 차고 평소처럼). 화면에 `켜 둔 지 n분 · 배터리 -n%`가 보여요.
3. 끄면 **배터리 기록**에 시간 · 감소량 · 빈도 · 시간당 감소가 남아요(10분 넘은 것만).
4. 5Hz와 10Hz로 한 번씩 재서 아래 표를 채워요.

| 빈도 | 시간 | 감소 | 시간당 |
| --- | --- | --- | --- |
| 5Hz |  |  |  |
| 10Hz |  |  |  |

공유 중엔 워치가 내려가지 않게 확장 실행 세션(physical therapy, 최대 1시간)을 써요. 이 세션 자체도 배터리를 써서, 측정값은 "앱을 켜 둔 상태로 공유"의 비용이에요.
