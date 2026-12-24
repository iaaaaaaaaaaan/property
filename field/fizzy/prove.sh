#!/bin/bash
# Proven을 앱에 돌린다: prove.sh <증명 파일(proofs/…)> [proven의 옵션…]
# APP=app2 를 주면 같은 커밋의 두 번째 사본(app을 그대로 복사한 것. 테스트 DB가 따로 있다)에서 돌린다.
root="$(dirname "$(readlink -f "$0")")"; proof="$(readlink -f "$1")"; shift
export LANG=C.UTF-8 RAILS_ENV=test
[ -n "$FIELD_RUBY_BIN" ] && export PATH="$FIELD_RUBY_BIN:$PATH"
cd "$root/${APP:-app}" || exit 9
BUNDLE_GEMFILE="$root/Gemfile.proven" bundle exec proven "$proof" "$@"
code=$?; echo "exit=$code"; exit $code
