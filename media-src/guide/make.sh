set -eu
cd "$WORK"
# dalcy guide prints the agent instructions of the binary itself, so it needs no project and no footage.
run guide --list > "$OUT/list.txt"
run guide workflow > "$OUT/workflow.txt"
# An unknown topic is refused with exit code 1 and the list of topics.
run guide nosuch > refused.txt 2>&1 || echo "exit $?" > refused-exit.txt
cp refused.txt "$OUT/refused.txt"
cp refused-exit.txt "$OUT/refused-exit.txt"
