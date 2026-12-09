#!/bin/bash
# Run tools/check-site.py on tools/fixtures/. The case "ok" must pass. Every other case must fail, and the line in its
# expect.txt must appear in the checker output.
root=$(cd "$(dirname "$0")/.." && pwd)
status=0
for dir in "$root"/tools/fixtures/*/; do
  name=$(basename "$dir")
  out=$(python3 -I "$root/tools/check-site.py" "$dir" 2>&1)
  rc=$?
  if [ "$name" = ok ]; then
    [ "$rc" -eq 0 ] || { echo "FAIL: $name: exit $rc"; echo "$out"; status=1; }
  elif [ "$rc" -eq 0 ]; then
    echo "FAIL: $name: passed, want a failure"; status=1
  elif ! grep -qF -- "$(cat "$dir/expect.txt")" <<<"$out"; then
    echo "FAIL: $name: output lacks '$(cat "$dir/expect.txt")'"; echo "$out"; status=1
  fi
done
[ "$status" -eq 0 ] && echo "fixtures ok"
exit $status
