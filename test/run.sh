#!/usr/bin/env bash
# test/run.sh: LaTeX, the script, LaTeX again, with pdfLaTeX, XeLaTeX and LuaLaTeX and a stand-in for automatio.ai
set -uo pipefail
cd "$(dirname "$0")"
bad=0
check() { if eval "$2" > /dev/null 2>&1; then echo "ok    $1"; else echo "FAIL  $1"; bad=1; fi; }
mkdir -p work && cd work || exit 1
python3 ../stand_in.py > stand_in.log 2>&1 &
trap "kill $!" EXIT
sleep 1
export TEXINPUTS=../..: AUTOMATIO_URL=http://127.0.0.1:9000 HOME=$PWD
script="texlua ../../automatio.lua"
for latex in pdflatex xelatex lualatex; do
  echo "== $latex"
  cp ../test.tex $latex.tex
  unset AUTOMATIO_API_KEY
  $latex -interaction=nonstopmode -halt-on-error $latex > $latex.1.txt 2>&1; check "runs without answers" "[ $? = 0 ]"
  check "and says what to do" "tr -d '\n' < $latex.1.txt | grep 'question(s) without an answer'"
  check "six questions, each once" "[ \$(grep -c ^question $latex.amq) = 6 ]"
  $script $latex > none.txt 2>&1; check "no key: the script says where it goes" "grep 'automatio-key.txt' none.txt"
  AUTOMATIO_API_KEY=wrong $script $latex > wrong.txt 2>&1; check "a wrong key" "grep refused wrong.txt"
  echo test-key > automatio-key.txt
  $script --max 2 $latex > max.txt 2>&1; check "the limit" "grep 'Nothing was asked' max.txt"
  $script $latex.tex > ask.txt 2>&1; check "two of six fail, and the script says so" "[ $? = 1 ] && grep '4 answered, 2 failed, 228 credits' ask.txt"
  check "why one failed" "grep 'the run ended as failed' ask.txt"
  for i in 2 3; do $latex -interaction=nonstopmode -halt-on-error $latex > $latex.$i.txt 2>&1; check "run $i with answers" "[ $? = 0 ]"; done
  sent=$(wc -l < sent.jsonl)
  $script $latex > again.txt 2>&1; check "answers are not asked again" "[ \$((\$(wc -l < sent.jsonl) - $sent)) = 2 ]"
  rm automatio-key.txt
  pdftotext -layout $latex.pdf; pdftoppm -r 80 -png $latex.pdf $latex
  check "the answer is whole" "grep -F 'S'$'\u00f6''hne: 50% of \$9_{x} #1 \\ ~ ^ <b>' $latex.txt"
  check "the address in the footnote" "grep -F 'https://example.org/a_b?c=%C3%A9&d=1%2C2#top, https://example.com/~x, $(date +%F)' $latex.txt"
  check "the table, a missing value and a bracket" "grep 'Danube & co *2850.5' $latex.txt && grep '\[Ural\] *--\|\[Ural\] *–' $latex.txt && grep '\[Ural\] *none' $latex.txt"
  check "the rows" "grep -F 'Volga=3530' $latex.txt"
  check "a question inside a command" "grep -F 'question Lengths of rivers' $latex.amq"
  check "what has no answer" "[ \$(grep -o '??' $latex.txt | wc -l) = 2 ]"
done
python3 ../read.py || bad=1
unset AUTOMATIO_URL
echo test-key > automatio-key.txt; $script pdflatex > real.txt 2>&1; check "the real server refuses a wrong key" "grep refused real.txt"
exit $bad
