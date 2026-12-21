# SCOO 서버 (Supabase)

프로젝트: `ofwexbasbwumfvswkixb` (`https://ofwexbasbwumfvswkixb.supabase.co`)

## 처음 한 번

1. **Authentication → Sign In / Providers → Anonymous sign-ins**를 켜요. 앱은 로그인 화면 없이 익명 계정으로 시작해요.
2. **SQL Editor**에 `migrations/20261116000000_accounts_and_bottles.sql`을 붙여 넣고 실행해요.
3. **publishable 키**(`sb_publishable_…`)는 이미 `scripts/generate_xcodeproj.py`의 `SUPABASE_ANON_KEY`에 들어 있어요. 앱에 들어가도 되는 공개 키예요. **secret / service_role 키는 절대 앱이나 저장소에 넣지 마세요.**

마이그레이션 두 개(`accounts_and_bottles`, `lock_handle_new_user`)는 2026-11-16에 프로젝트에 적용했고, 익명 로그인도 켜져 있어요. 1번은 대시보드에서만 바꿀 수 있어요.

## 들어 있는 것

| 이름 | 하는 일 |
| --- | --- |
| `profiles` | 계정마다 한 줄(닉네임, 시작한 구, 테스터·운영자 여부). 가입하면 자동으로 생겨요 |
| `bottles` | 유리병. 바다에 떠 있다가(`receiver` 없음) 다른 사람이 유리병을 띄우면 서로 맞바꿔요 |
| `my_bottles()` (함수) | 앱이 읽는 내 유리병 목록. 상대방이 누군지는 보여주지 않아요(2026-12-20부터 뷰 대신 함수) |
| `send_bottle(...)` | 유리병 띄우기. 하루 1번(테스터 50번), 테스터만 1분 배송 |
| `open_bottle(id)` | 도착한 유리병 열기(한 번만) |

모든 표에 행 수준 보안(RLS)이 켜져 있고, 유리병은 함수로만 만들고 바꿀 수 있어요. 새 계정은 일반 계정으로 시작해요. 표시가 둘이에요(2026-12-20부터 나눴어요).

- `is_tester`: 테스트 편의. 하루 50번 띄우기, 1분 배송, 친구 코드 시도 제한 없음. `update public.profiles set is_tester = true where id = '<계정 번호>';`
- `is_operator`: 운영자. 신고된 편지 보기·처리, 보내기 정지, 앱 설정의 운영자 모드(`am_i_operator()`). `update public.profiles set is_operator = true where id = '<계정 번호>';`

베타 테스터에게는 `is_tester`만 켜요. 둘 다 사용자가 앱에서 스스로 바꿀 수 없어요.

## 로컬에서 확인

`tests/`에는 Supabase의 `auth` 스키마를 흉내 낸 준비 SQL과 교환 시나리오가 있어요. PostgreSQL 16에서 `local_supabase_stubs.sql` → 마이그레이션 → `bottles_scenario.sql` 순서로 실행하면 교환, 하루 제한, 권한 거부를 확인할 수 있어요.

## 실제 서버 확인

`tests/live_bottle_check.py`는 실제 프로젝트에 익명 계정 두 개를 만들어 유리병 보내기 → 교환 → 직접 쓰기·비로그인 거부 → 1분 뒤 열기 → 두 번 열기 거부를 확인해요(테스터 1분 배송이라 1분쯤 걸려요). 끝나면 출력된 두 계정 id를 SQL Editor에서 `delete from auth.users where id in (...)`로 지우세요. 2026-11-16 실행 결과 모두 통과했고 시험 계정은 지웠어요.

## 교배 그림 (`functions/breed-image`)

- 앱이 부모 A·B 그림(512px PNG)을 보내면 OpenAI 이미지 편집 API(`gpt-image-2.6-flare`, `low`, 투명 배경)로 아기를 그려 공개 버킷 `breeds/<A>-<B>.png`에 저장하고 주소를 돌려줘요. 이미 그린 조합은 바로 돌려줘요(비용 없음).
- 로그인한 계정만 부를 수 있고, 계정마다 하루 새 그림 20장까지예요(`BREED_DAILY_LIMIT`로 조절).
- **OpenAI 키는 대시보드 → Edge Functions → Secrets에 `OPENAI_API_KEY`로 넣어요.** 앱이나 저장소에는 넣지 않아요.
- 모델·품질은 `BREED_IMAGE_MODEL`, `BREED_IMAGE_QUALITY` 비밀값으로 바꿀 수 있어요.

## 친구와 편지 (`20261116000300_friends_and_messages`)

| 이름 | 하는 일 |
| --- | --- |
| `profiles.friend_code`, `profiles.hero` | 6자리 친구 코드(헷갈리는 0/O/1/I/L 제외), 친구에게 보일 캐릭터 |
| `friendships` | 요청한 쪽·받은 쪽·수락 여부. 서로 요청하면 바로 친구 |
| `messages` | 친구끼리만, 글(500자)이나 캐릭터 스티커. 분당 30통 제한 |
| `my_profile()`, `request_friend(code)`, `respond_friend(id, accept)` | 내 코드, 친구 요청, 수락·거절 |
| `send_message(to, body, sticker)`, `mark_read(friend)`, `list_friends()`, `my_messages` | 편지 보내기, 읽음, 친구 목록(마지막 편지·안 읽은 수), 대화 |

`tests/friends_scenario.sql`로 로컬에서 요청·수락·편지·읽음·다른 사람 차단을 확인했어요.

## 로그인 (Apple · Google · 카카오)

앱은 익명 계정으로 시작하고, 설정의 **계정 · 서버**에서 Apple·Google·카카오 중 하나를 **지금 계정에 이어 붙여요**(친구·유리병·편지 그대로). 그 로그인에 이미 계정이 있으면(앱을 지웠다 다시 깐 경우 등) 그 계정으로 돌아가요.

공통 (대시보드에서 한 번):

1. **Authentication → Sign In / Providers → Allow manual linking**을 켜요. 꺼져 있으면 이어 붙이기가 `manual_linking_disabled`로 거절돼요(2026-11-17 확인 시 꺼져 있었어요).
2. **Authentication → URL Configuration → Redirect URLs**에 `scoo://auth-callback`을 추가해요. 없으면 로그인 뒤 앱으로 돌아오지 못해요.

모든 제공자의 콜백 주소는 `https://ofwexbasbwumfvswkixb.supabase.co/auth/v1/callback`이에요.

**Apple** — Providers → Apple을 켜고 Client IDs에 번들 ID `com.jeongmint.scoo`를 넣어요. 앱은 iPhone의 기본 Apple 로그인 창을 써요(엔타이틀먼트 `com.apple.developer.applesignin`, 개발자 사이트의 App ID에서도 Sign in with Apple 체크).

**Google**

1. Google Cloud Console → APIs & Services → OAuth consent screen(앱 이름, 지원 이메일)을 만들어요.
2. Credentials → Create credentials → OAuth client ID → **Web application**. Authorized redirect URIs에 위 콜백 주소를 넣어요.
3. 나온 Client ID / Client Secret을 Supabase Providers → Google에 넣고 켜요.

**카카오** — 지금 앱은 Supabase 기본 카카오 로그인을 써요(PKCE, Google과 같은 흐름). 그래서 카카오 앱에 동의항목 **이메일·닉네임·프로필 사진**이 모두 있어야 해요(없으면 `KOE205`). 카카오 로그인 리다이렉트 URI는 `https://ofwexbasbwumfvswkixb.supabase.co/auth/v1/callback`, Supabase Providers → Kakao에 REST API 키와 Client Secret.

닉네임·사진 없이 이메일만 받고 싶으면 `SupabaseConfig.kakaoEmailOnly = true`로 바꾸면 `functions/kakao-login`(배포돼 있음)을 거쳐요. 이때 필요한 설정:

1. [Kakao Developers](https://developers.kakao.com) → 앱 만들기. **REST API 키**가 Client ID예요.
2. 카카오 로그인 **사용 설정 ON**, **OpenID Connect ON**(카카오 로그인 → 고급 또는 일반).
3. 카카오 로그인 **리다이렉트 URI**에 `https://ofwexbasbwumfvswkixb.supabase.co/functions/v1/kakao-login`을 추가해요.
4. 동의항목은 **카카오계정(이메일)** 만 있으면 돼요(비즈 앱에서 열림). 닉네임·사진은 꺼 둬도 돼요.
5. **카카오 로그인 Client Secret**을 켰다면 같은 값을 Edge Functions → Secrets에 `KAKAO_CLIENT_SECRET`으로 넣어요. 꺼 두었다면 넣지 않아도 돼요.
6. Supabase Providers → Kakao는 **켜 둔 채로** Client ID에 REST API 키를 둬요. 서버가 카카오 토큰을 이 키로 확인해요.

흐름: 앱 → `kakao-login?nonce=<SHA-256>&state=…` → 카카오 로그인 → 함수가 코드를 OpenID 토큰으로 바꿔 `scoo://auth-callback?id_token=…`로 돌려줌 → 앱이 원래 nonce와 함께 `token?grant_type=id_token`(provider `kakao`)으로 계정에 이어 붙여요. 원래 nonce는 폰 밖으로 나가지 않아서, 토큰을 가로채도 쓸 수 없어요.

Google은 PKCE 흐름이에요: `auth/v1/user/identities/authorize`(이어 붙이기, 로그인한 토큰 필요) 또는 `auth/v1/authorize`(로그인)에 `skip_http_redirect=true`로 로그인 주소를 받아 앱 안 Safari 창(`ASWebAuthenticationSession`)으로 열고, `scoo://auth-callback?code=…`를 `token?grant_type=pkce`로 세션과 바꿔요. 서버 키는 쓰지 않아요.

## 알림 (`20261117000000_push`, `functions/push`)

- 새 편지, 친구 요청·수락, 유리병 짝 찾기 때 트리거가 `pg_net`으로 `push` 함수를 불러 APNs로 보내요. 함수와 트리거는 Vault의 `push_hook_secret`을 공유해서 다른 사람은 부를 수 없어요.
- 기기는 `register_push_token(token, environment)`로 토큰을 등록해요(`sandbox` = Xcode 개발 빌드, `production` = TestFlight·App Store).
- **APNs 키**: Apple Developer → Keys → 새 키(Apple Push Notifications service) → `.p8` 다운로드. Edge Functions → Secrets에 `APNS_KEY`(.p8 파일 내용 전체), `APNS_KEY_ID`, `APNS_TEAM_ID`를 넣어요. 번들이 다르면 `APNS_TOPIC`. 키가 없으면 함수는 보내지 않고 `skipped`만 돌려줘요.

## 랜덤 이름 (`20261117000100_random_nicknames`)

새 계정은 `new_nickname()`이 지은 이름("졸린 모리", "반짝이는 실타래"처럼 형용사 18개 × 캐릭터 24개)으로 시작해요. 로그인 제공자에게서 이름을 받아오지 않아요. 설정에서 언제든 바꿀 수 있어요. 2026-11-17에 적용했고 이름이 없던 계정도 채웠어요.

## 무료 Apple 개발자 계정(Personal Team)일 때

무료 팀은 **Sign in with Apple**과 **원격 푸시 알림**을 서명할 수 없어요("Personal development teams … do not support the Sign In with Apple capability"). 그래서 저장소의 기본 프로젝트는 이 둘을 빼고 빌드하고, 설정 화면에서도 Apple 버튼을 숨겨요. Google·카카오 로그인은 무료 팀에서도 돼요.

Apple Developer Program(유료)에 가입한 뒤에는 아래처럼 프로젝트를 다시 만들면 Apple 로그인이 켜져요(`SCOO-Paid.entitlements` 사용).

```bash
python3 scripts/generate_xcodeproj.py --paid-team
```

## 대화 모드 (`functions/pet-chat`, `20261117000200_pet_talk`)

- 카메라의 말풍선 버튼 → 떠 있는 모리와 음성으로 티키타카. 목소리는 iPhone에서 글자로 바뀌고(가능하면 기기 안 인식), 그 글자만 `pet-chat`으로 가요.
- `pet-chat`은 OpenAI(`gpt-5.4-mini`, 추론 없음, 2026-11-17 기준 약 1초)로 한두 문장 반말 대답과 표정(`smile|surprised|awe|yum|normal`)을 JSON으로 돌려줘요. 위험한 말에는 109·112·119 안내를 하도록 프롬프트에 넣었어요.
- 로그인한 계정만, 하루 300번(`PET_CHAT_DAILY_LIMIT`). 대화 내용은 저장하지 않고 `pet_talk_usage`에 하루 횟수만 세요. 모델은 `PET_CHAT_MODEL`, 추론 정도는 `PET_CHAT_REASONING` 비밀값으로 바꿀 수 있어요.
- 서버가 6초 안에 답하지 않거나 설정에서 'AI로 대답하기'를 끄면 앱 안의 간단한 대답(`LocalReplies`)으로 받아쳐요.

## 입양 편지 단어 (`20261118000000_bottle_moments`)

- 모르는 사람끼리 사진이 오가지 않도록, 입양한 쪽 폰은 사진을 **정해진 주제 단어**(sky·cat·flower·dog·green·sweet·sign·water·coffee·book·food)로만 바꿔 `share_moment(p_subjects)`로 보내요. 오늘의 미션과 같은 Vision 라벨을 써요.
- 서버는 그 계정이 **열어 본** 유리병 중 처음 가족이 '소식 받기'를 켠 것에만, 주제마다 하루 한 번 `bottle_moments`에 남겨요. 목록 밖 단어나 직접 쓰기는 거절해요.
- 읽기는 처음 가족(보낸 사람)만 돼요(RLS). 앱은 편지 사이 기간에 들어온 단어로 "오늘 새 가족이랑 고양이를 봤어!" 같은 편지를 만들어요.
- `tests/moments_scenario.sql`로 로컬에서 확인했어요(열기 전 0개, 하루 한 번, 목록 밖 거절, 직접 쓰기 거절, 남은 못 읽음). 2026-11-18 적용.

### 대화 모드 대답 순서와 무료 전환

1. **기기 안 AI**: iOS 26 + Apple Intelligence가 되는 iPhone은 Apple의 기기 안 모델이 대답해요. 무료이고 아무것도 밖으로 나가지 않아요(Xcode 26 이상으로 빌드해야 들어가요).
2. **서버 `pet-chat`**: 그 밖의 iPhone. 기본은 OpenAI. Edge Functions → Secrets에 `PET_CHAT_PROVIDER=gemini`와 `GEMINI_API_KEY`(Google AI Studio에서 발급)를 넣으면 Gemini로 바뀌어요(모델 기본값 `gemini-flash-lite-latest`, `PET_CHAT_MODEL`로 변경). Gemini 무료 등급은 테스트용이에요: 한도가 프로젝트 전체 기준이고, 보낸 내용이 Google 서비스 개선에 쓰일 수 있어요.
3. **앱 안 대답**: 서버가 6초 안에 답하지 않거나 'AI로 대답하기'를 끈 경우.

## 2026-11-18 추가 (서버 적용 대기)

아래 세 마이그레이션과 함수 하나는 저장소에 있고, 로컬 PostgreSQL에서 시나리오로 확인했어요. 실제 프로젝트에 적용할 때 Supabase가 확인을 물어요(제약 조건 바꾸기가 들어 있어서).

| 파일 | 하는 일 | 로컬 확인 |
| --- | --- | --- |
| `20261118000100_delete_account` | 설정의 계정 삭제(`delete_my_account`). 이미 도착한 유리병의 아기는 받은 사람에게 남김 | `tests/delete_account_scenario.sql` |
| `20261118000200_friend_photos_and_blocks` | 친구 편지 사진(비공개 `letters` 버킷, 친구끼리만), 신고·차단, 차단하면 편지·요청 막힘 | `tests/friend_photos_scenario.sql` |
| `20261118000300_friend_presence` | 주변 친구 보기: 100m 단위 위치를 친구에게만, 30분 뒤 사라짐 | `tests/presence_scenario.sql` |
| `20261118000400_bottle_settle` | 입양 재정비: 캐릭터도 유리병을 타요(부모 둘이 같은 종). 보낸 다음 날 짝이 없으면 `settle_bottle`로 정리하고 폰이 바다의 새 모리를 만들어요. 이미 답을 받은(settled) 병은 한쪽으로만 입양돼요 | `tests/settle_scenario.sql` |
| `functions/breed-image` | 만개한 교배종(`b_` + 12자리) 부모 허용(재교배) | — |

로컬에서는 `tests/local_storage_stubs.sql`(Storage 흉내)을 스텁 다음에 실행해요.
| `20261118000500_nickname_names` | 랜덤 이름에 쓰는 캐릭터 이름을 지금 목록(야구공 → 도도, 새 모리들)으로 | — |

## 이름에 못 쓰는 말

닉네임 확인(`nickname_problem`)에 쓰는 말 목록은 저장소의 `shared/blocked_words.txt`에서 만들어요. 목록을 고치면 `python3 scripts/sync_blocked_words.py --migration`으로 새 마이그레이션을 만들어 적용하세요. 이미 적용한 마이그레이션은 고치지 않아요.

## 신고 기록 보관 기한 (`20261217000000_report_retention`)

- 처리한 신고는 처리하고 1년 뒤, 아무도 처리하지 않은 신고는 들어오고 1년 뒤 지워요(개인정보처리방침 3. 보유·파기).
- `pg_cron`이 매일 19:17 UTC(한국 04:17)에 `purge_old_reports()`를 불러요. 앱 계정(anon·authenticated)은 부를 수 없어요.
- 로컬 확인: 스텁에 `tests/local_cron_stubs.sql`을 더하고 `tests/report_retention_scenario.sql`을 돌려요.
- 2026-12-17 서버에 적용했어요. 작업 상태는 SQL Editor에서 `select * from cron.job_run_details order by start_time desc limit 5;`로 볼 수 있어요.

## 편지 사진 정리 (`20261217010000_letter_photo_cleanup`, `functions/letter-photo-sweep`)

- `letters` 버킷의 사진은 그 사진을 붙인 편지나, 아직 남은 신고 기록이 있는 동안만 남겨요. 편지가 지워졌거나(운영자 처리, 계정 삭제) 보내지 못한 사진은 하루가 지나면 지워요.
- SQL로는 저장소 파일을 지울 수 없어서(`protect_objects_delete`), `pg_cron`이 매일 19:47 UTC(한국 04:47)에 `sweep_letter_photos()` → `pg_net` → `letter-photo-sweep` 함수를 불러 Storage API로 지워요. 신고 정리(04:17) 뒤라 그날 풀린 신고 사진도 같이 지워요.
- 함수와 데이터베이스는 Vault의 `cleanup_hook_secret`을 공유해요(`verify_jwt` 끔, 비밀값으로 확인). 앱 계정은 목록·비밀값·실행 어느 것도 부를 수 없어요.
- 한 번에 500장씩 최대 20번(1만 장), 남으면 다음 날 이어서 지워요.
- 로컬 확인: `tests/letter_photo_cleanup_scenario.sql`.
- 2026-12-17 서버에 적용했어요(함수 배포, 매일 작업 켜짐). 손으로 한 번 불러서 `{"removed":0}`(200)을 확인했어요. 결과는 SQL Editor에서 `select status_code, content from net._http_response order by created desc limit 5;`로 볼 수 있어요.

## 2026-12-20 보안 점검 반영 (`20261220113044`–`20261220120300`)

2026-12-20 서버에 적용했어요(마이그레이션 4개, 확인 완료: 정책 5개 로그인 사용자만, 인덱스 3개, 운영자 1명, `my_bottles()`는 anon 불가).

- `20261220113044_friend_activity`: 서버에 먼저 직접 적용돼 있던 것을 그대로 옮겨 왔어요(주변 친구의 활동 상태).
- `bottle_privacy`: 유리병 목록을 `my_bottles()` 함수로 읽어요. `bottle_moments` 정책은 `is_my_sent_bottle()`로 확인해요.
- `sending_rules`: 정지된 계정은 유리병 보내기·친구 요청 수락도 막혀요(`assert_not_suspended`). 서로 차단한 사람끼리 유리병이 짝지어지지 않아요. 유리병·편지 보내기는 계정마다 하나씩 처리해서(트랜잭션 잠금) 동시에 보내도 하루·분당 한도를 넘지 못해요.
- `operator_flag`: 운영자 권한을 `is_operator`로 나눴어요(위 설명).
- `policies_indexes_grants`: RLS 정책을 로그인한 사용자 전용·한 번 계산으로 바꾸고, 외래키 인덱스 3개를 더하고, 쓰지 않는 권한(TRUNCATE 등, 뷰 쓰기)을 걷었어요.
- **남은 것** `pending/bottles_lockdown.sql`: `bottles` 테이블 읽기 권한과 `my_bottles` 뷰를 없애요. `rpc/my_bottles`를 쓰는 앱(2026-12-20 이후 빌드)만 설치돼 있을 때 적용하고, 적용한 날짜로 `migrations/`에 옮겨요. 그 전까지는 앱을 거치지 않고 `bottles`를 직접 읽으면 상대 계정 번호가 보여요.
- 로컬 확인: `tests/security_fixes_scenario.sql`.
- 유출 비밀번호 차단(대시보드 설정)은 이메일·비밀번호 로그인을 쓰지 않아서 해당 없어요.

## 친구 상태 (`20261220113044_friend_activity`)

애플워치가 알아본 상태(누움 · 앉음 · 서 있음 · 걷기 · 뛰기 · 자전거 · 차량)를 친구 지도에 보여 주려고 `friend_presence`에 세 칸을 더했어요. 기존 `share_presence`, `friends_nearby`, `stop_presence`는 그대로예요.

| 이름 | 하는 일 |
| --- | --- |
| `activity` | `lying` · `sitting` · `standing` · `walking` · `running` · `cycling` · `vehicle` · `unknown` |
| `activity_since` | 지금 상태가 시작된 때. 상태가 바뀔 때만 움직여서 "12분째"가 돼요 |
| `confidence` | 인식 확신도 0~1 |
| `share_activity(p_activity, p_confidence)` | 내 상태 올리기. 위치를 공유하고 있을 때(줄이 있을 때)만 반영돼요 |
| `friends_nearby_v2()` | 친구 위치 + 상태. 친구 · 차단 · 30분 조건은 `friends_nearby`와 같아요 |

- 상태 기록은 쌓지 않아요. 지금 한 줄만 있고, `stop_presence`가 위치와 같이 지워요.
- `friend_presence`에는 읽기 정책이 없어서 Realtime으로 구독할 수 없어요. 앱은 지도가 열려 있는 동안 15초마다 `friends_nearby_v2`를 불러요.
- 로컬 확인: `tests/presence_scenario.sql`과 같은 준비(친구 마이그레이션, `20261118000200`, `20261118000300`) 뒤에 이 마이그레이션과 `tests/activity_scenario.sql`. 2026-12-20 확인: 위치 없으면 저장 안 됨, 같은 상태면 시작 시각 유지, 목록 밖 값 거절, 친구만, 30분·차단 뒤 안 보임, `stop_presence`로 같이 지워짐, 비로그인 거부.
- 2026-12-20 서버에 적용했어요(버전 `20261220113044`).
- `share_activity`는 아래 `20261220130820_friend_status_split`에서 `share_status`로 바뀌었어요.

## 내 상태 공유와 주변 친구 보기 나누기 (`20261220130820_friend_status_split`)

두 기능이 `friend_presence` 한 줄을 같이 쓰면서, 한쪽을 끄면 다른 쪽까지 지워지고 카메라만 켠 친구가 지도 방명록에 보이던 문제(PR #73 리뷰)를 고쳤어요. 줄은 그대로 하나고, 기능마다 시각 칸이 따로 있어요.

| 이름 | 하는 일 |
| --- | --- |
| `activity_at` | 상태를 마지막으로 받은 때. 위치 시각(`updated_at`)과 따로 움직여서, 폰이 백그라운드라 위치 없이 상태만 와도 지도에 남아요 |
| `activity_until` | 고른 공유 시간이 끝나는 때(1시간 · 오늘까지). 서버가 지나면 숨겨요 |
| `radar_at` | 주변 친구 보기로 마지막 공유한 때 |
| `share_status(p_activity, p_confidence, p_lat, p_lng, p_until)` | 내 상태(와 위치가 있으면 위치)를 한 번에. 저장 안 됐으면(위치가 한 번도 없음) `false` |
| `stop_status()` | 내 상태 공유 끄기. 주변 친구 보기가 켜져 있으면 위치는 남겨요 |
| `stop_presence()` | 주변 친구 보기 끄기. 내 상태 공유가 켜져 있으면 줄을 남겨요 |
| `friends_nearby_v2()` | 상태가 켜져 있고 30분 안에 왔고 공유 시간 안인 친구만 |

- 출시된 앱이 쓰는 `share_presence` · `stop_presence` · `friends_nearby`는 그대로 동작해요(`tests/presence_scenario.sql` 결과가 적용 전과 같아요).
- 로컬 확인: 위 준비 + 두 마이그레이션 뒤 `tests/status_scenario.sql`(열 이름이 기댓값). 2026-12-20 모두 통과.
- 2026-12-20 서버에 적용했어요(버전 `20261220130820`).

## 워치 없이 상태 고르기 (`20261221045145_manual_status`)

워치는 상태를 5분마다 다시 보내서 30분 만료에 안 걸려요. 워치가 없는 iPhone은 상태를 직접 고르고 한 번만 보내니, 고른 상태는 2시간 유지해요. 친구는 직접 고른 상태인지 알 수 있어요.

| 이름 | 하는 일 |
| --- | --- |
| `activity_manual` | 직접 고른 상태면 `true`. 워치 상태가 오면 `false` |
| `activity_fresh_until` | 상태가 유효한 마지막 시각(워치 30분, 직접 2시간). 모든 확인이 이 칸 하나를 봐요 |
| `share_status(…, p_manual default false)` | `p_manual`을 안 보내는 빌드는 이전처럼 워치 기준 |
| `friends_nearby_v2()` | 끝에 `activity_manual` 열이 하나 늘었어요(이전 빌드는 무시해요) |

- 로컬 확인: 위 두 마이그레이션 + 이 마이그레이션 뒤 `tests/status_scenario.sql` 13번(열 이름이 기댓값). 2026-12-20 모두 통과.
- 2026-12-21 서버에 적용했어요(버전 `20261221045145`).

## 운동 중 (`20261221051731_exercising`)

워치로 수영 · 요가 · 근력 · 테니스 같은 운동을 하는 동안에는 팔 자세로 짐작하면 엉뚱한 상태가 나와서, 상태를 `exercising`으로 보내고 운동 종류를 같이 보내요. 친구에게는 `운동 중 · 수영 · 12분째`. 달리기 · 걷기 · 등산 · 자전거는 지금처럼 뛰는 중 · 걷는 중 · 자전거예요. 심박수 · 거리 같은 운동 기록은 보내지 않아요.

| 이름 | 하는 일 |
| --- | --- |
| `activity` 제약 | `exercising` 추가 |
| `activity_detail` | 운동 종류(`swim`, `yoga` …, 영문 소문자 1~20자). `exercising`일 때만 남기고 다른 상태면 비워요. 운동이 바뀌면 `activity_since`도 새로 |
| `share_status(…, p_detail default null)` | 이전 빌드 호출은 그대로 동작 |
| `friends_nearby_v2()` | 끝에 `activity_detail` 열 추가 |

- 이전 TestFlight 빌드는 `exercising`을 모르는 값으로 읽어서 그 친구를 "이 근처에 있어요"로 보여 줘요.
- 로컬 확인: 위 마이그레이션들 뒤 `tests/status_scenario.sql` 14번. `tests/presence_scenario.sql` 결과는 적용 전과 같아요. 2026-12-21 통과.
- 2026-12-21 서버에 적용했어요(버전 `20261221051731`).

## 지도 방명록 친구 공개 (`20261221144847_guestbook`)

지도 방명록 사진은 기본이 나만 보기(이 iPhone에만)예요. 사진마다 **친구 공개**로 바꾸면 1600px로 줄이고 메타데이터를 지운 JPEG를 비공개 `guestbook` 버킷 `<내 id>/<사진 id>.jpg`에 올리고, 그날(그 iPhone의 날짜)과 자리(소수점 3자리, 약 100m)를 목록에 둬요. 친구(서로 차단하지 않은)만 보고, 반응과 한 줄을 남겨요.

| 이름 | 하는 일 |
| --- | --- |
| `guestbook_photos` · `guestbook_reactions` · `guestbook_comments` | 정책 없음, 아래 함수로만. 사진이 지워지면 반응·한 줄도 같이(cascade) |
| `guestbook` 버킷 | 비공개, 2MB, JPEG만. 쓰기·지우기는 내 폴더만, 읽기는 내 것 · 볼 수 있는 친구 사진 · 신고된 사진(운영자) |
| `guestbook_share(p_id, p_taken_at, p_day, p_lat, p_lng)` | 파일이 올라간 뒤 목록에 넣기(이미 있으면 날짜·자리 고침). 하루 새 사진 50장, 정지된 계정은 막음 |
| `guestbook_unshare(p_id)` | 나만 보기: 목록·반응·한 줄을 지우고 지울 파일 경로를 돌려줌 |
| `guestbook_move(p_id, p_lat, p_lng)` | 핀 옮기기(역시 100m 단위) |
| `guestbook_my_shared()` | 서버에 남아 있는 내 사진 id(운영자가 내린 사진은 앱에서 나만 보기로 돌려놓음) |
| `guestbook_day(p_day)` · `guestbook_days(p_from, p_to)` | 그날 나와 친구의 사진(반응·한 줄 수 포함), 사진이 있는 날(최대 62일) |
| `guestbook_photo_reactions` · `guestbook_react` | 💚 🥺 📸 😍 😂 👍 🔥 🎉 중에서 |
| `guestbook_photo_comments` · `guestbook_comment` · `guestbook_delete_comment` | 한 줄 1~200자, 1분에 10개·하루 200개. 지우기는 쓴 사람이나 사진 주인. 한 줄이 달리면 사진 주인에게 알림(`kind = 'guestbook'`) |
| `guestbook_report(p_photo, p_comment, p_reason, p_block)` | `reports`에 `photo = 'guestbook/<경로>'` 또는 한 줄 글과 `guestbook_photo` · `guestbook_comment`를 남김. 운영자 화면은 그대로 씀 |
| `resolve_report` | 지우기 · 정지면 신고된 방명록 사진이나 한 줄도 지우고, 같은 대상의 다른 신고를 닫음 |
| `stale_guestbook_photos(p_limit)` | `service_role`만. 목록에 없는 지 하루 지난 파일(신고된 사진 제외). `functions/letter-photo-sweep`이 편지 사진과 같이 매일 지워요 |

- 로컬 확인: `operator_mode` · `report_review` · `abuse_limits` · `sending_rules` · `operator_flag` 뒤 이 마이그레이션, `tests/guestbook_scenario.sql`. 2026-12-21 통과.
- 2026-12-21 서버에 적용했어요(버전 `20261221144847`). 함수 17개가 로컬 테스트본과 같아요(md5 비교).

### 리뷰 반영 (`20261221150558_guestbook_fixes`, 2026-12-21 적용)

- 신고된 사진 파일은 주인이 지우거나 덮어쓸 수 없고, `guestbook_unshare`도 경로를 돌려주지 않아요(운영자 확인용으로 남음).
- 운영자가 내린 사진은 같은 id로 다시 올릴 수 없어요(`taken down`).
- 사진 id는 처음 올린 계정의 것(`guestbook_ids`)이라, id를 본 친구가 주인이 내린 뒤 가로챌 수 없어요.
- 하루 50장은 `guestbook_ids`의 첫 공유로 세서, 내렸다 올려도 늘지 않아요.
- 앱: 오프라인에서 공유 사진을 지우면 기억해 두었다가 다음에 지도를 열 때 서버에서 내려요. 지도를 열자마자 공개를 바꿔도 서버 목록과 맞추는 단계가 덮어쓰지 않아요.
- 로컬 확인: `tests/guestbook_scenario.sql` 11번. 서버 함수 2개가 로컬과 같아요(md5).
