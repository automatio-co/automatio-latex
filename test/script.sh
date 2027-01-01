#!/usr/bin/env bash
# test/script.sh <texlua>: the script alone, without LaTeX, for Windows and macOS
set -uo pipefail
cd "$(dirname "$0")"
bad=0 texlua=$1
check() { if eval "$2" > /dev/null 2>&1; then echo "ok    $1"; else echo "FAIL  $1"; bad=1; fi; }
mkdir -p alone && cd alone || exit 1
PYTHONUTF8=1 $(command -v python3 || command -v python) ../stand_in.py > stand_in.log 2>&1 &
trap "kill $!" EXIT
sleep 2
export AUTOMATIO_URL=http://127.0.0.1:9000 AUTOMATIO_API_KEY=test-key
printf 'number AA\r\nquestion SHAKY title\r\nnumber BB\r\ncolumns River; Length in km\r\nquestion Rivers\r\n' > paper.amq
"$texlua" ../../automatio.lua paper > ask.txt 2>&1; check "two answers" "grep '2 answered, 0 failed, 114 credits' ask.txt"; cat ask.txt
"$texlua" ../../automatio.lua paper > again.txt 2>&1; check "not asked again" "grep 'all questions have an answer' again.txt"
check "the file" "grep -F '{{Volga}{3530}}' paper.ama && grep -F 'AutomatioText{AA}' paper.ama"; cat paper.ama
unset AUTOMATIO_URL
"$texlua" ../../automatio.lua --again paper > real.txt 2>&1; check "the real server refuses a wrong key" "grep refused real.txt"
exit $bad
