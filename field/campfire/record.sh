#!/bin/bash
# 한 번의 실행을 기록한다: record.sh <이름> <증명 파일> [옵션…] → logs/phase2-<이름>.log / .json
root="$(dirname "$(readlink -f "$0")")"; name="$1"; proof="$2"; shift 2
cd "$root"
mkdir -p logs
{ echo "\$ ./prove.sh $proof $*   (APP=${APP:-app}, $(date -u +%H:%M))"; ./prove.sh "$proof" "$@" --json "$root/logs/phase2-$name.json"; } > "logs/phase2-$name.log" 2>&1
tail -1 "logs/phase2-$name.log"
