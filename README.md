# dalcy website

Static site for [dalcy](https://github.com/dalcyhq/dalcy). Plain HTML and one stylesheet, no scripts, no external
resources. Open `index.html` from a file or serve the repository root.

- `python3 -I tools/check.py` checks titles, headings, local links and anchors, external resources, credits, captions and file sizes.
  `tools/test-check.sh` runs it on `tools/fixtures/`. Cases named `ok*` must pass. Every other case must fail, and the
  line in its `expect.txt` must appear in the checker output. CI (`.github/workflows/ci.yml`) runs both on every PR;
  the aggregate job `test` is the one check to require.
- Pages live in the top-level directory only.
- The guide (`guide.html`) is not a feature: it has no card on `features.html`, no pager and no place in the pager order.
  `features.html` and `index.html` link it in a "For agents" line. The checker fails a grid card with no picture, and any link to the guide from inside a features list
  (`ul.grid`, `ul.jobs`, `nav.pager`).
- `logo/` holds the dalcy logo: the owner's original, a 256 px web copy (cropped to the oval, stray
  specks removed), a 32 px favicon and a 180 px apple-touch icon. Every page links both icons from its head and shows
  `logo/dalcy-logo-256.png` in its header; the checker requires both.
- `features.html` holds one card per feature page, under five job headings (Assemble, Look and check, Picture,
  Sound and captions, Hand off and scale). `index.html` links each feature page by name in its job's row. A new
  feature page gets a card in its group on `features.html`, a link in that group's row on `index.html`, and a place
  in the pager order, which follows the order on `features.html`.
- `media-src/home/make.sh` makes the home page's contact sheet and JPEG copies of the PNG stills used as card
  pictures (`media/home/cards/`).
- Every feature page (one with the pager) shows at least one dalcy command in a `<pre>` that a build logged; the
  checker enforces it.
- Every clip and still is made by dalcy from the footage listed in `credits.html`.
- Prose must not say a render "writes only the output file" (it also writes working files in `.dalcy`; only the report
  files are opt-in), nor call a rerun "the commands this page's media ran". The checker fails both.
- The site presents dalcy as Editing as Code (EaC). The checker fails `index.html` when its text lacks
  "Editing as Code (EaC)", does not say that dalcy renders with ffmpeg (for example "renders it with ffmpeg"), or
  says "AI-powered". It fails any page that mentions Editing as Code and says "coined" or "invented".
  `media-src/eac/make.sh` builds the home page's example.

## Rules for pages

- Media comes from `media-src/<page>/make.sh`, run by `tools/render-media.sh <page>`. Do not edit files in `media/` by hand.
  Call dalcy in `make.sh` as `run <args>`, not `"$DALCY" <args>`: `run` writes each command to `media/<page>/commands.txt`,
  and a page shows commands only from that file. The checker fails a `dalcy ...` line in a `<pre>` that no `commands.txt` holds.
  `run` also writes each command's exit status to `media/<page>/exits.txt`. A page that shows a command that did not
  exit 0 marks it with `<span class="exit" data-exit="N" data-cmd="...">exit code N</span>`; the checker compares N with
  `exits.txt`. A `make.sh` that expects a nonzero status checks it itself and stops the build on any other.
- Credit before media: each `<video>` and `<img>` sits in a `<figure>` (or a home card `<li>`) that starts with a
  `<p class="credit">` naming the work, its author, a source link and a link to the license (title, author, license,
  link). The credit comes before the media, not in the footer, and `credits.html` keeps the full list.
- Every `<video>` has a `<track kind="captions" src=...>` with a WebVTT file, or every source file of it has no audio stream. A site copy of a
  clip may have its sound removed, and its caption says so.
- Describe images and shots from the actual frames. Open the still before writing the sentence.
- `tools/check.py` enforces these rules and `tools/test-check.sh` runs it against `tools/fixtures/`.
