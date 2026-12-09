set -eu
cd "$WORK"
for p in plain qualifier window both; do
  "$DALCY" check -p $p.dalcy.yaml | tee check-$p.txt
  "$DALCY" still --at 1s -p $p.dalcy.yaml --json > s.json
  cp "$(jq -r .output s.json)" "$OUT/$p-1s.png"
done
cp check-both.txt "$OUT/check.txt"
