# dalcy website

Static site for [dalcy](https://github.com/dalcyhq/dalcy). Plain HTML and one stylesheet, no scripts, no external
resources. Open `index.html` from a file or serve the repository root.

- `python3 -I tools/check.py` checks titles, headings, local links and anchors, external resources and file sizes.
  `tools/test-check.sh` runs it on `tools/fixtures/`, where every case but `ok` must fail.
- Pages live in the top-level directory only.
- Every clip and still is made by dalcy from the footage listed in `credits.html`.
