#!/bin/bash
# Run tools/check.py on each fixture.
#   ok* fixtures must pass.
#   Every other fixture must fail, and its expect.txt (one line) must appear in the checker's output,
#   so a fixture that fails for some other reason is an error.
cd "$(dirname "$0")" || exit 1
status=0
for d in fixtures/*/; do
  name=$(basename "$d")
  out=$(python3 -I check.py "$d" 2>&1)
  rc=$?
  case "$name" in
    ok*)
      if [ "$rc" -ne 0 ]; then echo "FAIL: $name exited $rc, want 0"; status=1; fi
      ;;
    *)
      if [ "$rc" -ne 1 ]; then echo "FAIL: $name exited $rc, want 1"; status=1; continue; fi
      if [ ! -s "$d/expect.txt" ]; then echo "FAIL: $name has no expect.txt"; status=1; continue; fi
      want=$(head -n 1 "$d/expect.txt")
      if ! grep -qF -- "$want" <<<"$out"; then
        echo "FAIL: $name failed for another reason; want: $want"
        echo "$out" | head -3
        status=1
      fi
      ;;
  esac
done
[ "$status" -eq 0 ] && echo "checker fixtures ok"
exit "$status"
