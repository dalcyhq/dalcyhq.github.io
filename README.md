# dalcy website

Static site for [dalcy](https://github.com/dalcyhq/dalcy). Plain HTML and one stylesheet, no scripts, no external
resources. Open `index.html` from a file or serve the repository root.

- `python3 -I tools/check.py` checks titles, headings, local links and anchors, external resources, credits, captions and file sizes.
  `tools/test-check.sh` runs it on `tools/fixtures/`, where every case but `ok` must fail.
- Pages live in the top-level directory only.
- Every clip and still is made by dalcy from the footage listed in `credits.html`.

## Rules for pages

- Media comes from `media-src/<page>/make.sh`, run by `tools/render-media.sh <page>`. Do not edit files in `media/` by hand.
  Call dalcy in `make.sh` as `run <args>`, not `"$DALCY" <args>`: `run` writes each command to `media/<page>/commands.txt`,
  and a page shows commands only from that file. The checker fails a `dalcy ...` line in a `<pre>` that no `commands.txt` holds.
- Credit before media: each `<video>` and `<img>` sits in a `<figure>` (or a home card `<li>`) that starts with a
  `<p class="credit">` naming the work, its author, a source link and a link to the license (title, author, license,
  link). The credit comes before the media, not in the footer, and `credits.html` keeps the full list.
  A license link may point to creativecommons.org or, for content of 首相官邸, to its copyright policy (Public Data License 1.0).
- Every `<video>` has a `<track kind="captions" src=...>` with a WebVTT file, or every source file of it has no audio stream. A site copy of a
  clip may have its sound removed, and its caption says so.
- Describe images and shots from the actual frames. Open the still before writing the sentence.
- `tools/check.py` enforces these rules and `tools/test-check.sh` runs it against `tools/fixtures/`.

## Before publishing

- The Japanese captions page uses a clip from a 首相官邸 press conference. It shows people (the speaker and a sign-language
  interpreter). Public Data License 1.0 section 1.2 makes the user responsible for checking any portrait rights that apply,
  and neither the Kantei terms page nor the source page says that those rights are cleared. Replace the clip or clear the rights before GitHub Pages is
  turned on. The repository is private and Pages is off until then.
