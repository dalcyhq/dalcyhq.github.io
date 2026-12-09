#!/bin/bash
# Run tools/check.py on each fixture: fixtures named ok* must pass, every other fixture must fail.
cd "$(dirname "$0")" || exit 1
status=0
for d in fixtures/*/; do
  name=$(basename "$d")
  python3 -I check.py "$d" >/dev/null 2>&1
  rc=$?
  case "$name" in ok*) ok=1 ;; *) ok=0 ;; esac
  if [ "$ok" = 1 ]; then want=0; else want=1; fi
  if [ "$rc" -ne "$want" ]; then echo "FAIL: $name exited $rc, want $want"; status=1; fi
done
[ "$status" -eq 0 ] && echo "checker fixtures ok"
exit "$status"
