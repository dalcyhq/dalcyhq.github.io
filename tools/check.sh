#!/bin/bash
# Check the site: every page has lang, a title and one h1; every local href/src exists;
# no page loads a script or an external stylesheet or font.
# Run from anywhere: tools/check.sh
set -u
cd "$(dirname "$0")/.."
fail=0
err() { echo "ERROR: $*"; fail=1; }

for f in *.html; do
  grep -q '<html lang="' "$f" || err "$f: no lang on <html>"
  grep -q '<title>[^<]' "$f" || err "$f: no title"
  n=$(grep -o '<h1[ >]' "$f" | wc -l)
  [ "$n" -eq 1 ] || err "$f: $n h1 elements, want 1"
  grep -qi '<script' "$f" && err "$f: has a script"
  grep -Eq '(href|src)="https?:[^"]*\.(css|woff2?|js)"' "$f" && err "$f: loads an external resource"
  grep -Eo '(href|src|poster)="[^"]+"' "$f" | sed -E 's/^[a-z]+="//; s/"$//' | while read -r link; do
    case "$link" in
      http:*|https:*|mailto:*|\#*) continue ;;
    esac
    path="${link%%#*}"
    [ -z "$path" ] && continue
    [ -e "$path" ] || echo "ERROR: $f: missing $link"
  done
done > .tmp-check.out 2>&1
if [ -s .tmp-check.out ]; then cat .tmp-check.out; fail=1; fi
rm -f .tmp-check.out

big=$(find . -path ./.git -prune -o -type f -size +2M -print)
[ -z "$big" ] || err "files over 2 MB: $big"

[ "$fail" -eq 0 ] && echo "site check ok"
exit "$fail"
