set -eu
cd "$WORK"
# dalcy guide prints the agent instructions of the binary itself, so it needs no project and no footage.
run guide --list > "$OUT/list.txt"
run guide workflow > "$OUT/workflow.txt"
# An unknown topic must be refused with exit code 1 and this diagnostic. Any other status or text stops the build,
# so a crash or a usage change is never copied as the specimen.
status=0
run guide nosuch > refused.txt 2>&1 || status=$?
[ "$status" -eq 1 ] || { echo "guide nosuch exited $status, want 1" >&2; exit 1; }
want='dalcy: unknown topic "nosuch"; use workflow, project, checks, commands'
[ "$(cat refused.txt)" = "$want" ] || { echo "guide nosuch printed: $(cat refused.txt)" >&2; exit 1; }
cp refused.txt "$OUT/refused.txt"
echo "exit $status" > "$OUT/refused-exit.txt"
# The project topic is long; the page quotes its "Title style" section, cut out here without editing it.
run guide project > project.txt
sed -n '/^## Title style$/,/^## Transition kinds$/p' project.txt | sed '$d' | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$OUT/project-title-style.txt"
