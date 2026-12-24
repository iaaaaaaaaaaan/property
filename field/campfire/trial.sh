#!/bin/bash
# 시험 전체를 다시 돌린다: 고치지 않은 앱의 증명들, 심은 버그 여섯, 그리고 반례마다 Proven 없는 재현.
# 한 줄에 한 실행씩 적고, 원문은 logs/<이름>.log 와 .json 에 남긴다.
#   ./trial.sh                                   전부, app/ 에서 차례로
#   ./trial.sh 1/2 &  APP=app2 ./trial.sh 2/2    반씩 나란히 (app2 = app의 사본: cp -r app app2)
root="$(dirname "$(readlink -f "$0")")"; cd "$root" || exit 9
export APP="${APP:-app}"
part="${1:-1/1}"; mine=$(( ${part%/*} - 1 )); of=${part#*/}
C=CAMPFIRE_RESPONSE_CACHE_MB=0
# 이름 | 증명 | 심은 버그(없으면 -) | 환경(없으면 -) | proven의 옵션
runs=(
  "first-open_rooms|proofs/open_rooms_proof.rb|-|-|--max-seconds 120"
  "first-roomless|proofs/roomless_proof.rb|-|-|--max-seconds 120"
  "blocker-closed_room|proofs/blockers/closed_room_proof.rb|-|-|--max-seconds 120"
  "blocker-one_page|proofs/blockers/one_page_proof.rb|-|-|--max-seconds 120"
  "blocker-late_push|proofs/blockers/late_push_proof.rb|-|-|--max-seconds 120"
  "blocker-join_code|proofs/blockers/join_code_proof.rb|-|-|--max-seconds 120"
  "second-unbanned|proofs/second/unbanned_proof.rb|-|-|--max-seconds 150"
  "second-roomless-nocache|proofs/second/roomless_proof.rb|-|$C|--max-seconds 300"
  "second-room_access-nocache|proofs/second/room_access_proof.rb|-|$C|--max-seconds 600"
  "second-live_ledger_after_push|proofs/second/live_ledger_after_push_proof.rb|-|-|--max-seconds 300"
  "second-open_rooms|proofs/second/open_rooms_proof.rb|-|-|--max-seconds 300"
  "second-message_ledger_two|proofs/second/message_ledger_two_proof.rb|-|-|--max-seconds 500"
  "second-direct_rooms|proofs/second/direct_rooms_proof.rb|-|-|--max-seconds 400"
  "second-missed_mail|proofs/second/missed_mail_proof.rb|-|-|--max-seconds 600"
  "second-account_state_buttons-nocache|proofs/second/account_state_buttons_proof.rb|-|$C|--max-seconds 500"
  "second-message_ledger_one|proofs/second/message_ledger_one_proof.rb|-|-|--max-seconds 500"
  "second-lockout_small-nocache|proofs/second/lockout_small_proof.rb|-|$C|--max-seconds 800"
  "second-account_state_opaque-nocache|proofs/second/account_state_opaque_proof.rb|-|$C|--keep-going --max-seconds 300"
  "bug01-direct_rooms|proofs/second/direct_rooms_proof.rb|01-direct-room-superset|-|--max-seconds 300"
  "bug02-room_access-nocache|proofs/second/room_access_proof.rb|02-message-of-another-room|$C|--max-seconds 300"
  "bug03-lockout-nocache|proofs/second/lockout_proof.rb|03-reset-keeps-sessions|$C|--max-seconds 300"
  "bug04-message_ledger|proofs/second/message_ledger_proof.rb|04-room-delete-leaves-index|-|--max-seconds 300"
  "bug05-open_rooms|proofs/second/open_rooms_proof.rb|05-join-a-doomed-room|-|--max-seconds 300"
  "bug06-missed_mail|proofs/second/missed_mail_proof.rb|06-mail-to-a-former-member|-|--max-seconds 500"
)
mkdir -p logs
[ -z "$(git -C "$APP" status --porcelain)" ] || { echo "앱 나무가 깨끗하지 않습니다: $APP" >&2; exit 4; }
replayed() { # 환경, [버그] → 그 JSON의 반례가 Proven 없이 재현됐는가
  local out
  if [ -n "$2" ]; then out=$(env $1 ./with_bug.sh "bugs/$2.patch" ./run.sh ../reenact/replay.rb "$json" 2>&1 | tail -1)
  else out=$(env $1 ./run.sh ../reenact/replay.rb "$json" 2>&1 | tail -1); fi
  case "$out" in *'"reproduced_without_proven":true'*) echo "재현됨";; *'"reproduced_without_proven":false'*) echo "재현 안 됨";; *) echo "알 수 없음(${out:0:80})";; esac
}
index=0
for run in "${runs[@]}"; do
  turn=$(( index % of )); index=$(( index + 1 )); [ "$turn" = "$mine" ] || continue
  IFS='|' read -r name proof bug envs options <<< "$run"
  [ "$envs" = - ] && envs="TRIAL=1"
  log="logs/$name.log"; json="$root/logs/$name.json"; rm -f "$json"
  if [ "$bug" = - ]; then env $envs timeout 1000 ./prove.sh "$proof" $options --json "$json" > "$log" 2>&1 < /dev/null
  else env $envs timeout 1000 ./with_bug.sh "bugs/$bug.patch" ./prove.sh "$proof" $options --json "$json" > "$log" 2>&1 < /dev/null; fi
  code=$(grep -a '^exit=' "$log" | tail -1); summary=$(grep -a '^요약:' "$log" | tail -1)
  size=$(grep -a '탐색   상태' "$log" | head -1 | sed 's/^ *탐색 *//; s/\. .*//')
  line="$name | ${code:-exit=?} | ${summary#요약: } | $size"
  if [ "$code" = "exit=1" ]; then
    if [ "$bug" = - ]; then line="$line | Proven 없이, 원래 앱: $(replayed "$envs")"
    else line="$line | Proven 없이, 버그 앱: $(replayed "$envs" "$bug") / 원래 앱: $(replayed "$envs")"; fi
  fi
  echo "$line"
done
[ -z "$(git -C "$APP" status --porcelain)" ] || echo "!! 앱 나무가 바뀌어 있습니다: $APP"
