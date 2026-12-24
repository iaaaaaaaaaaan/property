#!/bin/bash
# 시험 전체를 다시 돌린다: 고치지 않은 앱의 증명들, 심은 버그 일곱, 그리고 반례마다 Proven 없는 재현.
# 한 줄에 한 실행씩 적고, 원문은 logs/<이름>.log 와 .json 에 남긴다. 오래 걸린다(큰 것은 하나에 수십 분).
#   ./trial.sh                                   전부, app/ 에서 차례로
#   ./trial.sh 1/2 &  APP=app2 ./trial.sh 2/2    반씩 나란히 (app2 = app의 사본: cp -r app app2)
#   ./trial.sh 1/1 bug                           이름에 bug가 든 것만
root="$(dirname "$(readlink -f "$0")")"; cd "$root" || exit 9
export APP="${APP:-app}"
part="${1:-1/1}"; mine=$(( ${part%/*} - 1 )); of=${part#*/}; only="$2"
C=CSP_TRUSTED_TYPES_SAMPLE_RATE=0
# 이름 | 증명 | 심은 버그(없으면 -) | 환경(없으면 -) | proven의 옵션
runs=(
  # 가장 작게 줄인 것들: 무엇이 되고 무엇이 막히는가
  "min-uuid|proofs/min/uuid_proof.rb|-|-|--max-seconds 300"
  "min-uuid_plain|proofs/min/uuid_plain_proof.rb|-|-|--max-seconds 300"
  "min-uuid_two_actions|proofs/min/uuid_two_actions_proof.rb|-|-|--max-seconds 300"
  "min-uuid_travel_apart|proofs/min/uuid_travel_apart_proof.rb|-|-|--max-seconds 300"
  "min-revoke|proofs/min/revoke_proof.rb|-|-|--max-seconds 300"
  "min-revoke_by_name|proofs/min/revoke_by_name_proof.rb|-|-|--max-seconds 300"
  "min-grant_to|proofs/min/grant_to_proof.rb|-|-|--max-seconds 300"
  "min-attachment|proofs/min/attachment_proof.rb|-|-|--max-seconds 600"
  # 처음 적은 증명들(세계가 크다)
  "original-card_lifecycle|proofs/card_lifecycle_proof.rb|-|-|--max-seconds 400"
  "original-card_postpone|proofs/card_postpone_proof.rb|-|-|--max-seconds 400"
  "original-revoked_access|proofs/revoked_access_proof.rb|-|-|--max-seconds 400"
  "original-account_owner|proofs/account_owner_proof.rb|-|-|--max-seconds 400"
  "original-board_access|proofs/board_access_proof.rb|-|-|--max-seconds 400"
  "original-auto_postpone|proofs/auto_postpone_proof.rb|-|-|--max-seconds 400"
  "original-column_order|proofs/column_order_proof.rb|-|-|--max-seconds 400"
  "storage_ledger|proofs/storage_ledger_proof.rb|-|-|--max-seconds 300"
  "storage_ledger_apart|proofs/storage_ledger_apart_proof.rb|-|-|--max-seconds 300"
  # 같은 성질을 작은 세계로 다시 적은 증명들
  "small-card_postpone_closed|proofs/small/card_postpone_closed_proof.rb|-|-|--max-seconds 400"
  "small-board_access_revoke_by_record|proofs/small/board_access_revoke_by_record_proof.rb|-|-|--max-seconds 600"
  "small-auto_postpone_by_record|proofs/small/auto_postpone_by_record_proof.rb|-|-|--max-seconds 1500"
  "small-revoked_access_race|proofs/small/revoked_access_race_proof.rb|-|-|--max-seconds 700"
  "small-account_owner-csp0|proofs/small/account_owner_proof.rb|-|$C|--max-seconds 1200"
  "small-column_order_by_record|proofs/small/column_order_by_record_proof.rb|-|-|--max-seconds 1500"
  "small-comment_events|proofs/small/comment_events_proof.rb|-|-|--max-seconds 1200"
  "small-board_access_move|proofs/small/board_access_move_proof.rb|-|-|--max-seconds 1200"
  "small-card_place|proofs/small/card_place_proof.rb|-|-|--max-seconds 1500"
  # 심은 버그: 처음 적은 증명으로
  "bug01-card_lifecycle|proofs/card_lifecycle_proof.rb|01-close-keeps-not-now|-|--max-seconds 400"
  "bug02-card_lifecycle|proofs/card_lifecycle_proof.rb|02-move-leaves-comment-events|-|--max-seconds 400"
  "bug03-board_access|proofs/board_access_proof.rb|03-card-found-by-account|-|--max-seconds 400"
  "bug04-revoked_access|proofs/revoked_access_proof.rb|04-notify-without-access-check|-|--max-seconds 400"
  "bug05-account_owner|proofs/account_owner_proof.rb|05-admin-administers-owner|-|--max-seconds 400"
  "bug06-auto_postpone|proofs/auto_postpone_proof.rb|06-sweep-ignores-board|-|--max-seconds 400"
  "bug07-column_order|proofs/column_order_proof.rb|07-move-left-jumps-to-front|-|--max-seconds 400"
  # 심은 버그: 작은 세계의 증명으로
  "small-bug01|proofs/small/card_place_proof.rb|01-close-keeps-not-now|-|--max-seconds 400"
  "small-bug02|proofs/small/comment_events_proof.rb|02-move-leaves-comment-events|-|--max-seconds 400"
  "small-bug03|proofs/small/board_access_revoke_by_record_proof.rb|03-card-found-by-account|-|--max-seconds 400"
  "small-bug04|proofs/small/revoked_access_race_proof.rb|04-notify-without-access-check|-|--max-seconds 400"
  "small-bug05|proofs/small/account_owner_proof.rb|05-admin-administers-owner|-|--max-seconds 400"
  "small-bug06|proofs/small/auto_postpone_by_record_proof.rb|06-sweep-ignores-board|-|--max-seconds 400"
  "small-bug07|proofs/small/column_order_by_record_proof.rb|07-move-left-jumps-to-front|-|--max-seconds 400"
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
  IFS='|' read -r name proof bug envs options <<< "$run"
  case "$name" in *"$only"*) ;; *) continue;; esac
  turn=$(( index % of )); index=$(( index + 1 )); [ "$turn" = "$mine" ] || continue
  [ "$envs" = - ] && envs="TRIAL=1"
  log="logs/$name.log"; json="$root/logs/$name.json"; rm -f "$json"; start=$(date +%s)
  if [ "$bug" = - ]; then env $envs timeout 5400 ./prove.sh "$proof" $options --json "$json" > "$log" 2>&1 < /dev/null
  else env $envs timeout 5400 ./with_bug.sh "bugs/$bug.patch" ./prove.sh "$proof" $options --json "$json" > "$log" 2>&1 < /dev/null; fi
  code=$(grep -a '^exit=' "$log" | tail -1); summary=$(grep -a '^요약:' "$log" | tail -1)
  size=$(grep -a '탐색   상태' "$log" | head -1 | sed 's/^ *탐색 *//; s/\. .*//')
  line="$name | ${code:-exit=?} | ${summary#요약: } | $size | $(( $(date +%s) - start ))초"
  if [ "$code" = "exit=1" ]; then
    if [ "$bug" = - ]; then line="$line | Proven 없이, 원래 앱: $(replayed "$envs")"
    else line="$line | Proven 없이, 버그 앱: $(replayed "$envs" "$bug") / 원래 앱: $(replayed "$envs")"; fi
  fi
  echo "$line"
done
[ -z "$(git -C "$APP" status --porcelain)" ] || echo "!! 앱 나무가 바뀌어 있습니다: $APP"
