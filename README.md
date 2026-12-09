# dalcy website

Static site for [dalcy](https://github.com/dalcyhq/dalcy). Plain HTML and one stylesheet, no scripts, no external
resources. Open `index.html` from a file or serve the repository root.

- `python3 -I tools/check.py` checks titles, headings, local links and anchors, external resources, credits, captions and file sizes.
  `tools/test-check.sh` runs it on `tools/fixtures/`. Cases named `ok*` must pass. Every other case must fail, and the
  line in its `expect.txt` must appear in the checker output. CI (`.github/workflows/ci.yml`) runs both on every PR;
  the aggregate job `test` is the one check to require.
- Pages live in the top-level directory only.
- The guide (`guide.html`) is not a feature: it has no card on `features.html`, no pager and no place in the pager order.
  `features.html` links it in a "For agents" line, and `index.html` links it under the agent workflow picture. The checker fails a grid card with no picture, and any link to the guide from inside a features list
  (`ul.grid`, `ul.jobs`, `nav.pager`).
- `logo/` holds the dalcy logo: the owner's original, a 256 px web copy (cropped to the oval, stray
  specks removed), a 32 px favicon and a 180 px apple-touch icon. Every page links both icons from its head and shows
  `logo/dalcy-logo-256.png` in its header; the checker requires both.
- `features.html` holds one card per feature page, under five job headings (Assemble, Look and check, Picture,
  Sound and captions, Hand off and scale). `index.html` links each feature page by name in its job's row. A new
  feature page gets a card in its group on `features.html`, a link in that group's row on `index.html`, and a place
  in the pager order, which follows the order on `features.html`.
- `media-src/home/make.sh` makes JPEG copies of the PNG stills used as card pictures (`media/home/cards/`). It also
  still makes a contact sheet of the three-cut project (`media/home/sheet.jpg`), which no page shows now.
- Every feature page (one with the pager) shows at least one dalcy command in a `<pre>` that a build logged; the
  checker enforces it.
- Every clip and still is made by dalcy from the footage listed in `credits.html`. The one exception is the dalcy-ui
  screenshots on `ui.html`: headless Chromium takes them of a real dalcy-ui run on that footage, and
  `media-src/ui/make.sh` (with `SHOTS`, `DALCY_UI` and `UI_COMMIT` set) quantizes them into `media/ui/` and checks
  each against its expected size in one table. Every command there runs through its `step` helper, which checks the
  exit status and that the output is not empty. The checker requires each screenshot to be a whole valid PNG of at
  most 200 KB, with alt text and the PNG's own width and height (`SCREENSHOT_DIR` in `tools/check.py`), and every
  local resource path on any page to be canonical (no `./`, `..` or `//`). `ui.html` is not a feature page: it has no card and no pager, and `features.html`,
  `index.html` and `guide.html` link it in their text.
- Prose must not say a render "writes only the output file" (it also writes working files in `.dalcy`; only the report
  files are opt-in), nor call a rerun "the commands this page's media ran". The checker fails both.
- The site leads with agentic video editing, and Editing as Code is how the agent edits. The home page's tagline is
  "Agentic Video Editing. Editing as Code."; the checker fails `index.html` unless exactly one element of class
  `tagline` reads that, and its `<title>` and meta description start with it (`TAGLINE` in `tools/check.py`).
  `agents.html` is named "Agentic video editing", and the header and footer link it as "Agentic editing".
- The home page is a highlight reel: it leads with editing by an agent and shows results (the agent's real run from
  `agents.html` and one picture and one line per feature group). The discussion of Editing as Code (EaC), its
  principles and their example live on `editing-as-code.html`, and no other page repeats the principles.
  These lead rules read only the visible text and links inside `<main>`; an element with `hidden`,
  `aria-hidden="true"` or a hiding style does not count, and neither do `<head>`, the site header or the footer.
  The checker fails when `editing-as-code.html` is missing or does not say "Editing as Code (EaC)" there; when
  `index.html` does not say "agent" or does not link `editing-as-code.html` there; when `index.html`
  does not say that dalcy renders with ffmpeg (for example "renders it with ffmpeg") or has an `<h2>` that starts
  with "Why" or "How"; when any page says "AI-powered" or "FFmpeg wrapper", in its text or in a `<meta>` content attribute;
  and when a page that mentions Editing as Code says "coined" or "invented". `media-src/eac/make.sh` builds the example on `editing-as-code.html`.
- Every page's header nav links `editing-as-code.html` as "Editing as code", after the guide.

- Every page carries one `<meta name="description">` and the social-preview tags (Open Graph and Twitter card).
  `python3 -I tools/og-tags.py` writes the tags from each page's `<title>` and description; run it after changing
  either, or after adding a page. The checker fails a page with a missing, duplicate, extra or mismatched tag
  (`OG_TAGS` in `tools/check.py`). og:image and twitter:image point at `https://dalcyhq.github.io/media/og.png`.
  That file does not exist yet: `FILES_NOT_YET_ADDED` in `tools/check.py` lets it be missing, and the checker fails
  once the file exists while it is still listed there, so remove the entry in the PR that adds the image.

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
