# dalcy website

Static site for [dalcy](https://github.com/dalcyhq/dalcy), built with [Hugo](https://gohugo.io/). The pages use one
stylesheet and load no scripts and nothing from another host.

## Build and check

- Install the Hugo version that `.github/workflows/ci.yml` pins (`HUGO_VERSION`), for example
  `go install github.com/gohugoio/hugo@v0.170.1`. The site needs no extended build and no Node.
- `hugo --panicOnWarning -d public` builds the site into `public/`. Any warning fails the build.
- `hugo server` serves it locally and rebuilds on change.
- `python3 -I tools/check-site.py public` checks the build for what Hugo does not: local links, anchors and resources
  that point nowhere, resources loaded from another host, files over their size cap (200 KB for the dalcy-ui
  screenshots in `media/ui/`, 2 MB for any other file), and the home tagline (below).
- `tools/test-check-site.sh` runs the checker on `tools/fixtures/`. The case `ok` must pass. Every other case must
  fail, and the line in its `expect.txt` must appear in the checker output.
- CI (`.github/workflows/ci.yml`) runs all three in the job `build` on every PR and push. On a push to `main` it
  then deploys `public/` to GitHub Pages. The job `test` only repeats the result of `build` for branch protection
  that still requires the old check name.

## Layout

- `content/<name>.html` builds `<name>.html`, and `content/_index.html` builds `index.html`. Each file is the
  page's `<main>` in HTML, after YAML front matter.
- `layouts/baseof.html` wraps every page in the same head, header and footer (`layouts/_partials/`). The head
  writes the `<title>` (`<title> | dalcy`, or `html_title`), the meta description and the Open Graph and Twitter
  tags from the front matter.
- `media/`, `logo/` and `style.css` are copied into the build at the same paths (`module.mounts` in `hugo.toml`).
- Front matter fields:
  - `title`: the page name, as in its `<h1>`.
  - `html_title`: the whole `<title>`, only when it is not `<title> | dalcy`.
  - `description`: the meta description and the social-preview description.
- `data/features.yaml` holds one card per feature, in order within each group: `group` (an id in
  `data/groups.yaml`), `title`, `image`, `width`, `height`, `alt`, `text` (one line), `credit` (a key in
  `data/credits.yaml`) and an optional `credit_note`, added after the credit as a sentence. `features.html` shows the
  cards group by group (`{{< feature-groups >}}`), each as a picture and one line with no link.
- `data/groups.yaml` lists the five job groups in order: Assemble, Look and check, Picture, Sound and captions,
  Hand off and scale. Each has its heading id, its line on `features.html`, and its picture, credit and line on the
  home page. Each home row links its group's section on `features.html` (`{{< job-rows >}}`).

### Adding a feature

1. Make its picture from a dalcy render of the footage listed in `credits.html` (below).
2. Add its card to `data/features.yaml`.
3. Build and run the checker.

## Rules for pages

The checker enforces only the tagline rule and the link, resource and size rules above. Review enforces the rest.

- The site shows dalcy off. How-to detail (keys, flags, limits, checks, refusals) belongs in the dalcy manual, which
  is private, so no page links to it. No card and no home row links a page.
- The pages are the home page, `features.html`, `credits.html`, `ui.html`, `agents.html` and `editing-as-code.html`.
  The other pages (`guide.html` and one page per feature, such as `transitions.html`) hold detail that the manual
  does not have yet, and go once it does. `features.html` links the guide in a "For agents" line and dalcy-ui in its
  text, and `index.html` links the guide under the agent workflow picture.
- A feature whose page is gone keeps the picture its page showed (its `media/<page>/` holds only that file). The
  `media-src/<page>/make.sh` that made it was removed with the page and is in the git history.
- `logo/` holds the dalcy logo: the owner's original, a 256 px web copy (cropped to the oval, stray specks removed),
  a 32 px favicon and a 180 px apple-touch icon. The layout links both icons from every head and shows
  `logo/dalcy-logo-256.png` in the header.
- Media comes from `media-src/<page>/make.sh`, run by `tools/render-media.sh <page>`. Do not edit files in `media/` by
  hand. Call dalcy in `make.sh` as `run <args>`, not `"$DALCY" <args>`: `run` writes each command to
  `media/<page>/commands.txt` and its exit status to `media/<page>/exits.txt`.
- Every feature page still on the site shows at least one dalcy command in a `<pre>`, copied from its `commands.txt`. No command is typed
  by hand. A shown command that did not exit 0 is marked with
  `<span class="exit" data-exit="N" data-cmd="...">exit code N</span>`, where N is its status in `exits.txt`. A
  `make.sh` that expects a nonzero status checks it itself and stops the build on any other.
- `media-src/home/make.sh` makes JPEG copies of the PNG stills used as card pictures (`media/home/cards/`). It also
  still makes a contact sheet of the three-cut project (`media/home/sheet.jpg`), which no page shows now.
- Every clip and still is made by dalcy from the footage listed in `credits.html`. The one exception is the dalcy-ui
  screenshots on `ui.html`: headless Chromium takes them of a real dalcy-ui run on that footage, and
  `media-src/ui/make.sh` (with `SHOTS`, `DALCY_UI` and `UI_COMMIT` set) quantizes them into `media/ui/` and checks each
  against its expected size in one table. Each screenshot has alt text and the PNG's own width and height.
- Credit before media: each `<video>` and `<img>` sits in a `<figure>` (or a card or home row) that starts with a
  `<p class="credit">` naming the work, its author, a source link and a link to the license. `credits.html` keeps the
  full list.
- Every `<video>` has a `<track kind="captions" src=...>` with a WebVTT file, or none of its source files has an audio
  stream. A site copy of a clip may have its sound removed, and its caption says so.
- Describe images and shots from the actual frames. Open the still before writing the sentence.
- Japanese and Chinese text on an English page sits in an element with a `lang` attribute (`ja`, `zh-Hans`, ...).
- Prose must not say a render "writes only the output file" (it also writes working files in `.dalcy`; only the report
  files are opt-in), nor call a rerun "the commands this page's media ran". No page says a hard window edge is hard only
  on whole pixels.
- The site leads with agentic video editing, and Editing as Code is how the agent edits. The home page's tagline is
  "Agentic Video Editing. Editing as Code.": exactly one element of class `tagline` reads that, and the home
  `<title>` and meta description start with it. The checker fails the build otherwise (`TAGLINE` in
  `tools/check-site.py`). `agents.html` is named "Agentic video editing", and the header and footer link it as
  "Agentic editing".
- The home page is a highlight reel: it leads with editing by an agent and shows results (the agent's real run from
  `agents.html` and one picture and one line per feature group). It says "agent", links `editing-as-code.html`, says
  that dalcy renders with ffmpeg, and has no `<h2>` that starts with "Why" or "How". The discussion of Editing as Code
  (EaC), its principles and their example live on `editing-as-code.html`, which says "Editing as Code (EaC)", and no
  other page repeats the principles. `media-src/eac/make.sh` builds the example.
- No page says "AI-powered" or "FFmpeg wrapper", and a page that mentions Editing as Code does not say "coined" or
  "invented".
- og:image and twitter:image point at `https://dalcyhq.github.io/media/og.png`, which does not exist yet.
