#!/bin/bash
# 앱 자신의 Gemfile로 스크립트 하나를 실행한다(Proven 없음): run.sh <script> [인자...]
export LANG=C.UTF-8
[ -n "$FIELD_RUBY_BIN" ] && export PATH="$FIELD_RUBY_BIN:$PATH"
cd "$(dirname "$(readlink -f "$0")")/${APP:-app}" && exec bin/rails runner --skip-executor -e test "$@" 2> >(grep -v "literal string will be frozen" >&2)
