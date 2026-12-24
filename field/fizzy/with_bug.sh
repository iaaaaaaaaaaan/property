#!/bin/bash
# 심은 버그 하나를 앱에 넣고 명령을 실행한 뒤 반드시 되돌린다: with_bug.sh bugs/NN-이름.patch 명령...
root="$(dirname "$(readlink -f "$0")")"; patch="$(readlink -f "$1")"; shift
[ -z "$(git -C "$root/${APP:-app}" status --porcelain)" ] || { echo "앱 나무가 깨끗하지 않습니다" >&2; exit 4; }
git -C "$root/${APP:-app}" apply "$patch" || exit 4
trap 'git -C "$root/${APP:-app}" apply -R "$patch"' EXIT
"$@"
