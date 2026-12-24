# once-campfire에 Proven을 붙여 본 기록

> **저장소에 옮기면서 붙인 말 (이 인용 칸 밖은 시험을 맡은 서브 에이전트가 쓴 그대로다).**
> - 이 보고서의 판정은 커밋되기 전의 엔진 스냅숏(본문의 "h11")에서 나온 것이다. 그 뒤에 이 저장소의 엔진으로 같은 증명·버그·재현을 다시 돌린 결과는
>   [NOTES.md](../../NOTES.md)의 "현장 시험" 절에 있고, `./trial.sh`로 다시 얻을 수 있다.
> - 6절이 짚은 것 가운데 1(듣지 않는 조언), 2(앞의 문제가 길을 잘못 든다), 3(뒤처진 문서), 5(멈춘 뒤의 선택지를 알리는 문장)는 그 뒤에 고쳤다(NOTES.md D138).
>   4(판정이 기대는 환경)는 NOTES.md의 "다음에 할 만한 것"에 적어 두었다.
> - 본문의 `logs/…`는 시험 때의 기록이고 저장소에는 넣지 않았다(`./trial.sh`가 `logs/`에 새로 만든다). 8절의 첫 줄만 저장소의 자리로 바꿨다.
> - 앱의 코드는 여기에 없다. `field/setup.sh campfire`가 고정한 커밋을 `app/`에 받아 온다.

대상: basecamp/once-campfire `2581117b9a4e02200b33a02a711bdaecfa89e510`. Ruby 4.0.10, Rails 8.2.0.alpha(`d5f2c95af826`), SQLite.

Proven은 엔진 스냅숏 **h11**(`../proven-phase2`와 같은 내용, 내가 고친 것은 없다)이다. 아래의 모든 판정은 그 스냅숏의 것이고, 저자들의 전체 하네스는 아직
이 스냅숏에서 돌지 않았다고 들었다. Proven은 실행마다 "지금의 Rails 8.2.0.alpha에서는 검증한 적이 없습니다"라고 적는다.

**한 줄 결론.** 처음 적은 증명 아홉은 하나도 그대로 증명되지 않았다(전부 "모름"). 시작 상태의 구성원 행을 만드는 길과 문서에 있는 캐시 설정을 바꾼 두 번째·세 번째 판에서는
심은 버그 여섯과 원래 앱의 결함 넷이 모두 반례로 나왔고, 나머지 성질은 증명되거나 범위 안에서 증명됐다. 그 대신 **구성원 자격을 새로 주는 길(`grant_to`)은 끝까지
판정받지 못했다.** 틀린 판정은 찾지 못했다.

## 1. 환경

- 앱 나무는 고치지 않았다. `git -C app status --short`의 출력은 비어 있다.
- 앱 자신의 테스트: `PARALLEL_WORKERS=2 bin/rails test test/models test/controllers test/channels test/lib` → 911개 실행, 단언 3,725개,
  실패 0, 오류 0, 건너뜀 2. 34초(`logs/app-tests-1.log`). 시스템 테스트는 브라우저가 필요해 돌리지 않았다. test/integration, test/mailers, test/helpers,
  test/middleware, test/script, test/performance는 돌리지 않았다(돌려 보지 않은 것이지 실패한 것이 아니다).
- 사본: `app/`, `app2/`는 Proven을 두 개까지 함께 돌리려고(테스트 DB가 따로여야 한다), `app3/`는 Proven 없는 스크립트를 돌리려고 둔 같은 커밋의 사본이다.
  셋 다 끝난 뒤 `git status --short`가 비어 있다.
- Proven 사본에 낸 패치: 없다.
- Proven 없이 스크립트를 돌리는 명령은 `./run.sh ../reenact/X.rb`이다(= `cd app && bin/rails runner --skip-executor -e test …`, 앱 자신의 Gemfile).
  `--skip-executor`가 필요한 까닭: runner가 스크립트를 실행기로 감싼 채로 요청을 보내면 첫 요청이 바깥 실행기를 끝내서, 그 뒤 `Current`를 읽을 때
  Rails 8.2가 `NoMethodError`를 낸다. 앱의 문제가 아니라 runner 안에서 통합 요청을 보낼 때의 문제다.

## 2. 고른 불변식

사적인 대화를 담는 앱이다. 가장 큰 사고는 "못 볼 사람이 보는 것", 그다음이 "잠갔는데 안 잠긴 것", "지웠는데 남은 것", "있는데 없다고 하는 것"이다.

| 증명 파일 | 불변식 | 왜 중요한가 | 코드의 자리 |
| --- | --- | --- | --- |
| `room_access_proof.rb` | 방의 말은 그 순간의 구성원만 읽는다(목록, 방 화면, 검색, 메시지 하나). 관리자도 예외가 아니다. 구성원이 아니면 올리지도 못한다 | 앱의 존재 이유 | `RoomScoped`, `RoomsController#set_room`, `MessagesController#set_message`, `Message.search_reachable` |
| 〃 | 1:1 방은 어떤 요청으로도 구성원이 늘거나 종류가 바뀌지 않는다 | "its participants agreed to a private conversation"(`room.rb`의 주석) | `room_scope`(closeds, opens, directs 컨트롤러), `Room#direct_rooms_keep_their_type` |
| `direct_rooms_proof.rb` | 같은 사람들의 대화방은 하나뿐이고, 핑을 보내면 정확히 그 사람들의 방이 열린다 | 다른 사람이 낀 방이 열리면 사적인 말이 샌다 | `Rooms::Direct.find_or_create_for` |
| `open_rooms_proof.rb` | 활성 사용자는 모두 모든 열린 방의 구성원이다 | 공지를 못 받는 사람이 생긴다 | `rooms/open.rb`의 주석, `grant_access_to_all_users`, `User#grant_membership_to_open_rooms` |
| 〃 | 지운 방에는, 작업이 실제로 지우기 전에도, 아무도 없다 | 지웠다고 믿은 말을 새 사람이 읽는다 | `Room#destroy_later`, `Room::DestroyJob` |
| `account_state_proof.rb` | 계정의 상태는 활성⇄차단, 활성→탈퇴로만 바뀌고 탈퇴는 끝이다. 활성이 아니면 세션이 없다. 차단하면 그 사람의 말만 거두어진다 | 내보낸 사람이 돌아온다 / 남의 말을 잃는다 | `User::Bannable`, `User#deactivate`, `Users::BansController`, `RemoveBannedContentJob` |
| `lockout_proof.rb` | 비밀번호 변경·재설정·차단 뒤에는 그 전의 세션으로 아무도 못 들어오고, 비밀번호가 바뀌면 그 전의 로그인·재설정 링크도 죽는다 | 계정을 되찾는 유일한 방법 | `User#sign_out_all_sessions`, `.reset_password`, `User::Transferable`, `Session#user_can_still_sign_in` |
| `message_ledger_proof.rb`, `live_ledger_proof.rb` | `rooms.messages_count`, 검색 색인(FTS5), 본문, 반응은 언제나 `messages`와 맞는다 | 지운 말이 검색되거나 있는 말이 검색되지 않는다 | `Room::MessagesCount`(트리거 셋), `Message::Searchable`, `Room#destroy_one_message_at_a_time` |
| `missed_mail_proof.rb` | 안 읽음 표시는 읽지 않은 말이 있을 때, 그때만 있다. 메일은 두 시간에 한 번을 넘지 않고, 같은 말을 두 번, 읽은 말을, 더는 구성원이 아닌 방의 말을 보내지 않는다 | 놓친 말, 새는 말, 메일 폭탄 | `Room#unread_memberships`, `Membership::Connectable`, `EmailNotification`, `User::EmailNotifiable` |
| `roomless_proof.rb` | 어느 방에도 없는 사람도 화면을 열 수 있다 | 500 | `last_room_visited`, `searches/index.html.erb` |

성질마다 `sometimes`를 붙여 흥미로운 상태(내보내진 사람, 지워지는 중인 방, 두 말이 실린 메일 …)에 실제로 닿는지 함께 묻는다.

증명이 일부러 좁힌 것(세계의 말에 드러나 있어야 할 것):

- 장부의 `message_ledger_proof`는 메시지를 `imported: true`로 만든다. 색인·수·본문의 길은 올린 메시지와 같고 알림 작업만 없다. 까닭은 5.3이다.
- `room_access_proof`에는 모두가 있는 "All Talk" 방이 하나 더 있다. 어느 방에도 없는 사람은 `roomless_proof`가 따로 본다(까닭은 2.1의 U3).
- `missed_mail_proof`의 `sweep`은 `EmailNotification.deliver_all`이 큐에 넣는 작업 대신 그 작업이 부르는 `deliver_email_notifications`를 직접 부른다.
  Proven에서 보낸 메일은 상태가 아니어서, 메일의 내용은 보내는 행동 안에서만 단언할 수 있기 때문이다.
- `lockout_proof`만 `opaque_tokens`를 적는다. 이 앱에서 사실이라고 본 근거: 세션 토큰은 `Session.find_by(token:)`의 같음 비교로만, 솔트는
  비밀번호 대조와 링크 묶기(`password_salt.last(10)`)로만 쓰인다. 나머지 증명은 비밀번호 없는 사용자와 정해 둔 토큰으로 무작위를 피한다.
  다만 `ResponseCache`는 토큰을 열쇠의 일부로 쓴다(같음 비교).

### 2.1 고치지 않은 앱에서 이미 깨지는 것 넷

불변식을 적고 Proven 없이 걸음들을 밟아 보다가 나왔다. 심은 버그가 아니다. 처음 적은 증명은 이것에 맞춰 고치지 않았다: 반례가 나와야 맞다.

- **U1. 차단된 동안 열린 방은 차단이 풀려도 열리지 않는다.** `ban → 열린 방 만들기(또는 닫힌 방 열기) → unban` 뒤에 활성 사용자가 열린 방의 구성원이 아니다.
  `grant_access_to_all_users`는 `User.active`에게만 주고 `User#unban`은 다시 주지 않는다. 정상 화면의 단추만으로 일어난다. 나중에 가입한 사람은 그 방에 있다.
  `reenact/U1-unbanned-misses-open-rooms.rb`
- **U2. 탈퇴시킨 계정이 되살아난다.** `Users::BansController#set_user`는 `User.find`라서 탈퇴한 계정도 받는다. 해제 요청은 `active`로, 차단 요청은 `banned`로
  바꾼다(그 사람의 메시지도 지운다). 탈퇴한 계정의 화면에는 단추가 없으므로, 관리자가 탈퇴 전에 열어 둔 화면에서 누르거나 직접 요청해야 일어난다.
  되살아난 계정의 메일 주소는 `-deactivated-<uuid>`가 붙은 채라 본인이 곧바로 로그인하지는 못한다. `reenact/U2-deactivated-comes-back.rb`
- **U3. 어느 방에도 없는 사람이 검색 화면을 열면 예외가 난다.** `last_room_visited`가 `nil`이고 `searches/index.html.erb`가 `room_path(nil)`을 부른다
  (`ActionController::UrlGenerationError`). `reenact/U3-roomless-search.rb`

- **U4. 이미 읽은 말이 "놓친 말" 메일에 실린다.** `EmailNotification.create_for`가 그 말을 읽었는지가 아니라 "지금 그 방에 안 읽은 말이 있는가"를 본다.
  word1을 올리고, 읽고, word2가 올라온 뒤에야 word1의 `EmailNotification::CreateJob`이 실행되면(큐가 밀리면) word1도 메일에 실린다. 주석은
  "unless they read it before this ran"이라고 한다. 해는 작다(제가 있는 방의 말이다). `reenact/U4-mail-of-a-read-message.rb`

U1과 U2가 "버그"인지는 앱을 만든 사람들이 정할 일이다. U1은 코드의 주석과 어긋난다. U2의 "탈퇴는 끝"은 내가 코드(탈퇴는 메일 주소를 바꾸고
세션·구성원 자격을 지우며, 되돌리는 화면이 없다)에서 읽어 낸 규칙이다.

## 3. 증명과 판정

### 3.1 처음 적은 그대로 (`proofs/`, 고치지 않은 앱, 엔진 h11)

| 증명 | Proven이 적은 판정 | 상태 / 실행 / 초 | 이유 |
| --- | --- | --- | --- |
| room_access | 모름 5 | 0 / 0 / 0.5 안팎 | setup이 끝나지 않음: DB의 시계(5.1) |
| open_rooms | 모름 6 | 0 / 0 | 〃 |
| account_state | 모름 8 | 0 / 0 / 0.5 | 〃 |
| message_ledger | 모름 7 | 0 / 0 | 〃 |
| live_ledger | 모름 2 | 0 / 0 | 〃 |
| missed_mail | 모름 9 | 0 / 0 | 〃 |
| roomless | 모름 1 | 0 / 0 | 〃 |
| direct_rooms | 모름 6 | 2,651 / 8,200 / 242 | DB의 시계(첫 걸음에서). `--keep-going`으로 계속했고 시간 한도 200초에도 닿았다 |
| lockout | 모름 6, `sometimes` 셋은 증명됨 | 2,651 / 17,955 / 362 | 앱의 캐시(5.2). 시간 한도 240초에도 닿았다 |

성질 하나하나의 줄과 이유 원문은 `logs/phase2-<이름>.log`, `.json`. setup에서 막힌 일곱의 "모름"은 모두 같은 두 문장이다(5.1).
setup에서 막히면 행동 안의 단언은 판정 목록에 아예 나오지 않는다(그래서 roomless는 1개, room_access는 5개뿐이다).

### 3.2 다시 적은 판 (`proofs/second/`, 고치지 않은 앱, 엔진 h11)

바꾼 것은 아래 다섯이고 앱은 건드리지 않았다.

- **시작 상태**: 앱의 `create_for`·`Rooms::Open.create!` 대신 같은 행을 모델로 하나씩 만든다(`settled_world.rb`). 시각 말고는 앱이 만드는 행과 같음을 Proven 없이 확인했다
  (`reenact/settled-world.rb`, `logs/settled-world.log`: rooms 3행, memberships 7행).
- **`CAMPFIRE_RESPONSE_CACHE_MB=0`**: 앱의 `docs/configuration.md`에 있는 설정. 표에 "캐시 끔"이라고 적은 줄만. 캐시가 켜진 앱(기본값)은 이 판정이 말하지 않는다.
- **`opaque_tokens`**: 탈퇴한 사람의 메일 주소에 붙는 uuid. 앱에서 이 값을 쓰는 곳은 만드는 한 줄뿐이다(`user.rb:123`).
- **더 작은 세계**: 시간 한도로 끝나지 않은 것만. 무엇이 빠졌는지는 표에 적었다.
- **뺀 행동과 붙인 조건**: `grant_to`를 부르는 행동(구성원 더하기, 방 만들기·열기·닫기)은 뺐고, 세 번째 판 셋(buttons, after_push, other_pages)은 모름이나 반례를 내는 길을
  일부러 비켜 나머지를 묻는다. 그래서 이 판들의 "증명됨"은 처음 적은 불변식 전체의 증명이 아니다. 비켜 간 길은 표의 마지막 칸에 있다.

| 판 | 성질 | 판정(Proven이 적은 그대로) | 상태 / 실행 / 초 | 처음 판에서 잃은 것 |
| --- | --- | --- | --- | --- |
| room_access (캐시 끔) | 1:1 방의 구성원은 처음 그 두 사람이다 · 끝까지 1:1 방이다 · 행동 read, open_message, intrude, empty_out, open_up 안의 단언 | 증명됨 (7) | 3 / 111 / 82 | 구성원을 더하는 요청, 받아들여지는 "열린 방으로 바꾸기" |
| direct_rooms | 하나뿐이다 · ping 안의 단언 | 증명됨 (2) | 128 / 1,536 / 206 | 방을 **새로 만드는** 쪽. 일곱 방이 이미 있을 때 맞는 방을 찾는 쪽만 본다. leave_for_good도 없다 |
| open_rooms | 활성 사용자는 모두 … · 차단된 적 없는 … · 지운 방에는 구성원이 없다 | 증명됨 (3) | 139 / 811 / 177 | 방의 종류를 바꾸는 행동 둘(U1은 그 길에 있다) |
| unbanned | 활성 사용자는 모두 모든 열린 방의 구성원이다 | **반례 (U1)** | 2 / 1 / 17 | 방이 열리는 걸음은 시작 상태로 옮김 |
| account_state | 다섯 성질 | 모름 5: deactivate가 뽑는 uuid | 3 / 3 / 84 | (행동은 처음 그대로) |
| account_state_opaque `--keep-going` (캐시 끔) | 상태는 정해진 길로만 바뀐다 · 탈퇴한 계정은 다시 살아나지 않는다 | **반례 2 (U2)** | 2,383 / 7,792 / 451 | 없음 |
| 〃 | 세션이 없다 · 차단된 사람의 말 · 관리자의 말 · meddle 안의 단언 | 모름 4: 시간 한도 300초 | 〃 | U2가 세계를 끝없게 만든다(탈퇴→해제→탈퇴마다 메일 주소가 길어진다) |
| account_state_buttons (캐시 끔) | 위의 여섯 모두 | 가정 아래 범위 안에서 증명됨 (6) | 34 / 155 / 218 | 화면에 없는 단추(U2의 길) |
| lockout (캐시 끔) | 여섯 | 모름 6: 시간 한도 500초 | 4,818 / 45,369 / 586 | 로그인 3→2번. 차단·해제가 되풀이되면 끝나지 않는다(내 범위가 모자랐다) |
| lockout_small (캐시 끔) | 살아 있는 세션은 … · 다섯 행동 안의 단언 | 가정 아래 범위 안에서 증명됨 (6) | 201 / 2,243 / 572 | 로그인 2번, 차단 1번까지 |
| message_ledger | 네 성질 | 모름 4: 시간 한도 600초 | 8,884 / 33,289 / 656 | (행동·범위는 처음 그대로. 시각 순서를 빼면 928개) |
| message_ledger_one | 메시지 수 · 색인 · 고아 없음 · 검색 결과 | 범위 안에서 증명됨 (4) | 359 / 2,713 / 236 | 메시지 1개까지(행동은 전부) |
| message_ledger_two | 〃 | 범위 안에서 증명됨 (4) | 49 / 234 / 119 | 메시지 2개, 올리기·지우기·방 지우기만 |
| live_ledger | 수와 색인 | 모름: 예외로 끝난 작업(5.3) | 10 / 11 / 12, `--keep-going` 23 / 64 / 13 | |
| live_ledger_after_push | 〃 | 범위 안에서 증명됨 | 12 / 31 / 43 | 알림 작업이 기다리는 동안 지우는 경우 |
| missed_mail | 이미 읽은 말을 보내지 않는다 | **반례 (U4)** | 1,505 / 4,005 / 164 | (행동·범위는 처음 그대로. 반례에서 멈춰 나머지 여섯은 모름) |
| missed_mail_one | 안 읽음 표시 · 읽은 방의 알림 없음 · 두 번 안 보냄 · 구성원 아닌 방의 말 · 읽은 말 · (걸음마다) 두 시간 · sweep 안의 단언 | 범위 안에서 증명됨 (7) | 617 / 4,143 / 576 | 말이 하나뿐: 두 말이 섞이는 경우, U4의 길. **"두 시간" 성질은 메일이 한 번뿐이라 이 판에서는 헛되이 참이다**: 답을 얻은 것으로 치지 않는다 |
| roomless (캐시 켬 / 끔) | visit 안의 단언 | **반례 (U3)** 두 경우 모두 | 3 / 3 / 50, 3 / 11 / 36 | 구성원을 다시 들이는 길 |
| roomless_other_pages (캐시 끔) | visit 안의 단언 | 증명됨 | 3 / 18 / 50 | 검색 화면을 뺀 네 화면 |

`sometimes`는 끝까지 돈 판에서는 모두 "증명됨"이다(흥미로운 상태에 실제로 닿는다). 처음 판에서 지금도 답이 없는 것:
**"같은 사람들의 방이 둘 생기지 않는다"(만드는 쪽), 구성원 더하기, 열린 방으로 바꾸기, 메시지 둘에 모든 행동이 섞이는 장부, 말 둘이 섞이는 메일(U4 말고. "두 시간에 한 번"도 여기 든다), 캐시가 켜진 앱.**

Proven 없이 견준 것: 증명된 판들의 블록을 `reenact/walk.rb`로 무작위로 밟아(25번씩, 9걸음까지) 어긋남이 없었다(`logs/phase2-walks-second.log`). missed_mail_one의 산책은 메일이
나가는 데까지 가지 못했으므로 그 판에는 거의 아무 근거가 아니다. 증명된 판이 헛것이 아닌지는 심은 버그로도 보았다(4절).

## 4. 심은 버그

| 번호 | 무엇을 | 처음 판(그대로) | 다시 적은 판의 판정 | 반례의 걸음 | 상태 / 초 | Proven 없이: 버그 앱 / 원래 앱 | 앱 자신의 테스트 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 01 | 모델: `find_for`에서 `COUNT(*) = :size`를 뺌 | 모름(DB의 시계). `--keep-going`이면 깨진 걸음을 보여 주되 "반례로 삼지 않습니다" | **반례**: ping 안의 단언 | `ping(admin → jz)` 1걸음 | 1 / 18 | BROKEN / OK | 잡는다(1개) |
| 02 | 컨트롤러: `@room.messages.find` → `Message.find` | 모름(setup에서 막힘. 같은 까닭이라 버그를 넣고 따로 돌리지 않음) | **반례**: open_message 안의 단언 | admin이 1:1 방의 주소로 Designers의 메시지를 엶, 1걸음 | 1 / 21 | BROKEN / OK | **못 잡는다(753개 통과)** |
| 03 | 모델 콜백: 세션 끊기를 좁힘 | **반례**(캐시 켬, 70초) | **반례**: 살아 있는 세션은 … | sign_in → reset_password | 9 / 51 | BROKEN / OK | 잡는다(5개) |
| 04 | 작업이 부르는 모델: `delete_all` | 모름(02와 같음) | **반례 2**: 색인, 고아 없음 | post_message → destroy_room → `Room::DestroyJob` | 66 / 46 | BROKEN / OK | 잡는다(5개) |
| 05 | 모델: 지울 때 먼저 닫지 않음 | 모름(02와 같음) | **반례**: 지운 방에는 구성원이 없다 | destroy_room → join | 15 / 45 | BROKEN / OK | 잡는다(1개) |
| 06 | 모델: 구성원 자격을 다시 보지 않음 | 모름(02와 같음) | **반례**: 구성원 아닌 방의 말 | speak → `CreateJob` → kick_out → 16분 → sweep | 747 / 87 | BROKEN / OK | 잡는다(1개) |

여섯 모두 잡았고, 저마다 깨려던 바로 그 성질만 깨졌다. 끝까지 증명된 더 작은 판도 버그를 넣으면 반례를 낸다: 03 lockout_small, 04 message_ledger_one·two, 06 missed_mail_one
(`logs/phase2-third-bug*.log`). 심은 버그는 Proven을 돌려 보기 전에 골랐지만, 다시 적은 판은 버그의 자리를 아는 내가 적었다.

Proven 없는 재현은 세 가지로 했다(`logs/phase2-proven-steps.log`, `logs/reenact-*.log`).

1. 1단계의 스크립트(`reenact/01…06`): Proven과 같은 불변식을 깨뜨린다. 01은 핑을 보낸 사람과 받은 사람이, 02는 읽은 사람과 방이 Proven의 걸음과 다르고, 03은 새 비밀번호가 다르다(Proven은 같은 비밀번호로 재설정한다).
2. `reenact/proven-steps.rb`: **Proven의 걸음 그대로**, 시작 상태까지 앱의 길과 HTTP로 만들어 밟는다. 여섯 모두 버그 앱에서 BROKEN, 원래 앱에서 OK.
3. `reenact/replay.rb`: `--json`의 `recipe`를 기계로 읽어 증명의 블록을 Proven 없이 밟는다. 여섯 모두 버그 앱에서 재현, 원래 앱에서 재현 안 됨.

기준 스크립트 `reenact/truth.rb`는 장면 11개가 모두 OK다(1단계 보고의 "12개"는 잘못 센 것이다).

U1~U4도 2번(원래 앱에서 넷 다 BROKEN)과 3번(U2는 반례 둘 다)으로 재현된다(`logs/phase2-replay-original.log`). Proven의 걸음은 1단계에서 손으로 찾은 것보다 짧거나 같다:
U2는 `deactivate → ban`과 `deactivate → unban`, U4는 word1의 `CreateJob`만 실행해도 된다.

## 5. Proven이 다루지 못한 것

앞 엔진의 거부 둘(트리거, FTS5 가상 테이블)은 h11에서 풀렸다. 색인의 행이 상태와 반례에 그대로 보이고(`+ message_search_index#1 body: "word1"`), 트리거가 세는 `messages_count`도 바르게 따라온다.
거부 원문은 `logs/phase1-proven-*.log`.

### 5.1 데이터베이스의 시계 — 가장 큰 벽

```
문제  앱이 데이터베이스에게 지금 시각을 물었습니다(INSERT INTO "memberships" ("created_at","involvement","room_id","updated_at","user_id") VALUES (STRFTIME('%Y-%m-%d %H:%M:%f', 'NOW'), 'mentions', 1, STRFTIME('%). 데이터베이스의 시계는 Proven이 멈춰 둔 시계를 따르지 않고, travel로 움직이지도 않습니다. 시각에 따라 달라지는 일을 실제와 다르게 탐색했을 수 있습니다. Ruby의 시각(Time.current)을 SQL에 넘기도록 적으면 확인할 수 있습니다. insert_all·upsert_all은 created_at·updated_at을 데이터베이스의 시계로 채웁니다: 행마다 created_at: Time.current, updated_at: Time.current를 직접 넘기세요.
```

setup에서 일어나면 이 앞에 한 문장이 더 붙는다: `setup이 실행할 때마다 다른 상태를 만듭니다. 달랐던 곳: 같은 초 안에 있는 시각들의 앞뒤 순서. …`

- 가장 작은 증명: `proofs/blockers/closed_room_proof.rb`(닫힌 방 하나 만들기, 1걸음).
- 까닭: 앱에서 구성원을 넣는 길이 거의 모두 `Room#memberships.grant_to` 하나이고, 그것이 시각 없는 `Membership.insert_all`이다. **`Rooms::Closed.create_for`도 걸린다**(닫힌 방은
  괜찮다고 들었지만 그렇지 않다. 괜찮은 것은 구성원 없이 만드는 `Rooms::Closed.create!`뿐이다). 구성원 고치기는 이미 있는 사람을 남기기만 해도 부른다. 가입(`grant_membership_to_open_rooms`)은
  Ruby의 시각을 넘기는 SQL이라 괜찮고, `EmailNotification.insert_all`도 `created_at`을 넘겨서 괜찮다.
- 권하는 길은 듣는다: 같은 INSERT에 시각을 넘기면 증명된다(`closed_room_with_times_proof.rb`). 다만 그것은 **앱을 고치라는 말**이다. 남의 앱에서는 증명을 적는 사람이 할 수 있는 일이 없다.
  `insert_all`을 시각 없이 부르는 것은 Rails의 보통 쓰임이라 이 벽은 다른 앱에서도 흔할 것이다. 이 판정을 느슨하게 하는 대신, 어댑터가 넣는 그 STRFTIME 식에 멈춘 시계의 값을 주는 길이 있을지는
  저자들이 볼 일이다. 나는 시험하지 않았다(거부를 돌아가는 일이라서).

### 5.2 앱이 스스로 가진 프로세스 안의 캐시

```
문제  앱이 캐시에 값을 쓰거나, 캐시에 남아 있던 값을 읽었습니다(ActiveSupport::Cache::MemoryStore, 키 …ba62/2/session/ece9e513…). 캐시의 값은 데이터베이스 밖의 상태라서 Proven이 걸음마다 되돌리지 못하고, 언제 채워졌는지에 따라 결과가 달라집니다. test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다.
```

- 가장 작은 증명: `proofs/blockers/one_page_proof.rb`(로그인한 사람의 GET 하나).
- 까닭: `RecordCache`가 세션과 사용자를 `FragmentCache::STORE`(앱의 상수)에 둔다. 로그인한 모든 GET이 지나는 길이라 화면을 여는 증명은 전부 걸린다.
- 푸는 길: `CAMPFIRE_RESPONSE_CACHE_MB=0`. 이 앱에는 마침 문서에 있는 설정이 있었다. 그런 설정이 없는 앱이면 막힌다.
- 캐시가 낡은 화면을 보여 주는 버그(이 앱에서 있을 법한 버그다)는 Proven으로 볼 수 없다.

### 5.3 예외로 끝나는 작업

```
문제  예외로 끝난 작업: (작업) Room::PushMessageJob(Rooms::Closed#1, Message#1) — ActiveJob::DeserializationError::RecordNotFound: Error while trying to deserialize arguments: Couldn't find record for gid://campfire/Message/1. 실패한 작업을 실제 큐가 다시 시도할지는 Proven이 알 수 없습니다.
```

- 가장 작은 증명: `proofs/blockers/late_push_proof.rb`(speak → delete → 작업). 1단계에서 Proven 없이 확인한 사실과 같다. 앱에서 정말 일어나는 일이다: 다른 작업에 있는 `discard_on`이 이 작업에만 없다.
- 이것은 쓸모 있는 말이다(작은 결함을 짚어 준다). 다만 그 작업의 실패가 장부와 상관없다고 적을 길이 없어서, `--keep-going`으로 23개 상태를 다 보고도 "모름"이다.

### 5.4 무작위 값

- setup의 `Account.create!`(가입 코드): `모름`, `달랐던 곳: accounts#1의 join_code(…)`. 가장 작은 증명 `join_code_proof.rb`. 다음 줄에서 정해진 값으로 덮어쓰면 괜찮다(모든 증명이 그렇게 한다).
- 탈퇴 때의 `SecureRandom.uuid`: `같은 상태에서 같은 걸음을 다시 실행했더니 결과가 달랐습니다: deactivate(). 달랐던 곳: users#2의 email_address(…)`. `opaque_tokens`로 풀린다.

### 5.5 시간과 크기 (막힌 것이 아니라 한도에 닿은 것)

- 시간 한도로만 끝나지 못한 것: message_ledger 600초, lockout(캐시 끔) 500초, account_state_opaque 300초. 더 오래 주면 어떻게 되는지는 모른다. 뒤의 둘은 세계가 끝나지 않는 까닭이 따로 있다
  (lockout은 내 범위가 차단 횟수를 묶지 않았고, account_state는 U2가 세계를 끝없게 만든다).
- 실제 앱의 걸음은 느리다. HTTP 요청이 있는 증명은 상태 3개에 82초, 201개에 572초다. README의 "실행 16,000번에 3분"은 여기서 "실행 2,000~4,000번에 10분"이다(두 증명과 다른 일이 함께 돈 기계에서).
- 메시지 하나가 여러 표를 건드려 시각이 많다. message_ledger의 상태 8,884개는 시각의 앞뒤만 다른 것을 합치면 928개다. 이 앱에서 상태를 늘리는 가장 큰 것은 불변식과 상관없는 시각의 순서다.
- 동시에 들어온 요청은 보지 못한다(문서에 적힌 한계). `Rooms::Direct.find_or_create_for`의 주석이 걱정하는 바로 그 경우다.

## 6. Proven의 결함으로 보이는 것

**틀린 판정: 찾지 못했다.** 심은 버그 여섯과 U1~U4는 모두 반례였고 Proven 없이 재현됐다. 증명된 성질 가운데 내가 아는 사실이나 산책과 어긋난 것은 없다. 충돌도 없었다. 찾은 것은 말과 문서의 문제다.

1. **듣지 않는 조언.** 5.2의 끝 문장 "test 환경의 캐시 저장소가 :null_store이면 확인할 수 있습니다"는 이 앱에서 맞지 않다: test 환경은 이미 `config.cache_store = :null_store`(`config/environments/test.rb:29`)이고
   걸린 것은 앱이 상수로 가진 `MemoryStore`다. `Rails.cache`가 아닌 저장소라는 것을 알 수 있으니 그렇게 말해야 한다. 재현: `one_page_proof.rb`.
2. **한 까닭에 두 문제, 앞의 것이 길을 잘못 든다.** setup의 `insert_all`은 "setup이 실행할 때마다 다른 상태를 만듭니다 … 무작위 값이나 실제 시각에 기대는 값은 setup에서 정해진 값으로 적어 주세요"를 먼저 낸다.
   진짜 까닭(DB의 시계)은 둘째 문장에 있다. 둘째만 있으면 된다.
3. **문서가 엔진보다 뒤처졌다.** README "아직 못 하는 것"(968행)과 NOTES.md(170행)는 "트리거, 가상 테이블 … 이 있으면 실행을 거부합니다"라고 하지만 h11은 둘 다 받는다.
4. **판정이 환경을 말하지 않는다.** `CAMPFIRE_RESPONSE_CACHE_MB=0`으로 얻은 "증명됨"과 기본값의 결과가 보고서에서 구별되지 않는다. 결함이라기보다 남이 판정을 읽을 때의 빈틈이다. 로그 이름에 `nocache`를 붙여 두었다.
5. **깨진 걸음이 묻힌다.** 처음 판 direct_rooms에 버그 01을 넣으면 첫 걸음에서 DB의 시계 때문에 멈추고, 이미 있는 깨짐은 `--keep-going`을 주어야 "반례로 삼지 않습니다"와 함께 보인다. 판정은 정직하다. 다만 "문제" 뒤에 이 선택지로 더 볼 수 있다는 것은
   놓치기 쉽다(문장은 "끝까지 보려면 --keep-going"이라고만 한다).

Proven의 결함이 **아닌** 것: `bundle exec proven … 2> >(grep …)`처럼 셸이 자식을 물려주면 끝날 때 영영 기다린다. 까닭은 `debug` gem의 `at_exit`(`Process.waitpid`)이고 Proven 없이도 난다
(`logs/not-proven-hang/`). 첫 direct_rooms의 기록은 그래서 판정을 다 적은 뒤 내 시간 제한에 끊겼다(판정과 JSON은 온전하다. 로그에 `exit=` 줄만 없다).

## 7. 쓰기 쉬움

- 증명 아홉을 적는 데는 README의 "증명 쓰기"와 "모름이 나오면"으로 넉넉했다. DSL은 Rails 테스트와 거의 같다.
- 첫 실행에서 아홉이 모두 "모름"이다. 거기서부터 쓸 만한 판정까지 가려면 앱의 어느 줄이 `insert_all`이고 어느 설정이 캐시를 끄는지 앱을 읽어 알아야 했다. 문장이 SQL과 캐시 키를 보여 줘서 그 줄은 곧 찾았다.
- 시작 상태를 모델로 다시 만드는 도우미(`settled_world.rb`)와 여러 사람이 로그인한 세계의 도우미(`campfire_world.rb`)를 직접 만들었다. README에는 브라우저 하나의 예만 있다.
- 반례는 읽기 쉽다. 행의 변화가 그대로 보여 U4 같은 여섯 걸음짜리도 앱의 코드로 바로 옮길 수 있었다. `--json`의 `recipe`는 Proven 없이 되밟는 도구를 만들기에 충분했다.
- "상태마다 값이 가장 여러 가지였던 것"은 account_state에서는 까닭(`email_address`)을 바로 짚었고, lockout에서는 토큰만 가리켜서 진짜 까닭(차단·해제의 되풀이)은 내가 찾아야 했다.
- 내 실수: `pending_jobs`가 작업의 이름(문자열)을 준다는 것을 README가 말하지 않아 해시로 알고 적었더니 조건이 조용히 늘 참이었다. Proven이 그 길에서 예외를 찾아내서 알았다.
- README가 증명 블록을 Proven 없이 돌려 볼 방법을 주지 않는다. `reenact/walk.rb`를 만들었다.

## 8. 다시 실행하는 법

```
field/setup.sh campfire && cd field/campfire      # (저장소의 맨 위에서)
# Proven (exit 0 증명됨, 1 반례, 2 모름). record.sh는 logs/phase2-<이름>.log와 .json에 적는다(있던 것은 덮어쓴다).
./prove.sh proofs/open_rooms_proof.rb                                        # 처음 판: 모름
./prove.sh proofs/second/open_rooms_proof.rb --max-seconds 300               # 다시 적은 판: 증명됨
./prove.sh proofs/second/unbanned_proof.rb                                   # U1
./prove.sh proofs/second/missed_mail_proof.rb --max-seconds 600              # U4
CAMPFIRE_RESPONSE_CACHE_MB=0 ./prove.sh proofs/second/roomless_proof.rb      # U3
CAMPFIRE_RESPONSE_CACHE_MB=0 ./prove.sh proofs/second/account_state_opaque_proof.rb   # U2
./with_bug.sh bugs/05-join-a-doomed-room.patch ./prove.sh proofs/second/open_rooms_proof.rb
CAMPFIRE_RESPONSE_CACHE_MB=0 ./with_bug.sh bugs/02-message-of-another-room.patch ./prove.sh proofs/second/room_access_proof.rb
./prove.sh proofs/blockers/closed_room_proof.rb                              # 5절의 가장 작은 증명들

# Proven 없이
./run.sh ../reenact/truth.rb                                                 # 기준
./run.sh ../reenact/proven-steps.rb                                          # 원래 앱: 01~06 OK, U1~U4 BROKEN
./with_bug.sh bugs/01-direct-room-superset.patch ./run.sh ../reenact/proven-steps.rb 01
./run.sh ../reenact/replay.rb ../logs/phase2-second-missed_mail.json         # --json의 걸음을 기계로
./run.sh ../reenact/walk.rb ../proofs/second/open_rooms_proof.rb 100 8       # 무작위 산책
```

같은 사본(`APP=app2`, `APP=app3`로 고른다. 기본은 `app`)에서 두 가지를 함께 돌리지 않는다. Proven은 테스트 DB를 실행 전 내용으로 되돌리고, `run.sh`의 스크립트는 테스트 DB의 표를 비운 채로 끝낸다.
