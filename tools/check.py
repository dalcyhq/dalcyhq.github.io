#!/usr/bin/env python3
"""Check the site. Run as: python3 -I tools/check.py [ROOT]

For every .html file under the repository (outside .git, .worktrees, .tmp, tools/fixtures):
  - it is in the top-level directory;
  - <html lang>, a non-empty <title> and exactly one <h1>;
  - no <script>, <base>, <style> block or style= attribute, no on* attributes, no javascript: URLs;
  - resource attributes (img/source/video/audio src, video poster, link href, iframe src, srcset)
    point at a local file that exists;
  - <a href> may be external (http, https, mailto); a local one must exist, and a #fragment
    must name an id in the target page.
  - every <video> has a <track kind=captions> with a src, or every source file has no audio stream (needs ffprobe;
    a failed probe is an error);
  - every <video> and <img> inside <main> or a card sits in a <figure> or <li> whose credit element
    (class "credit") comes before the media and holds a link to a creativecommons.org license.
Every top-level page other than index.html must be linked from index.html, and every page links guide.html (GUIDE_PAGE).
Every page links the favicon and the apple-touch icon (FAVICON, TOUCH_ICON) from its head, and its <header class="site">
holds the logo: one <img> (LOGO_SRC, an alt attribute (empty is right, since the name text sits beside it), numeric width and height) inside the <a class="name" href="index.html"> link.
The icon links count only inside <head>.
That header image and the images listed in NO_CREDIT_IMAGES (the owner's own artwork, which has no CC license to cite;
srcset candidates are not exempt on their own) are the only <img> elements that need no credit.
Every <li> in a <ul class="grid"> (a feature card) holds an <img>. No element inside a features list (<ul class="grid">,
<ul class="jobs">, <nav class="pager">) links GUIDE_PAGE.
Every page has exactly one parsed <footer> element (a commented-out one is not an element), and it has exactly the form
in FOOTER_LINKS: class "site" and no other attribute, holding one <nav aria-label="Footer"> of those links in that order.
In the text of every <pre> and <code> element (tags stripped, spaces collapsed), every line that starts with "dalcy " must be a line of some media/*/commands.txt, which
media-src/*/make.sh writes through tools/render-media.sh, so that no shown command is typed by hand.
A shown <pre> command whose build exit status in media/*/exits.txt is not 0 needs a <span class="exit" data-exit="N" data-cmd="...">exit code N</span> on the page,
and every such span must name a logged command and the status the build logged.
On a page whose language is English, Han, Hiragana and Katakana characters (text, alt, title, label)
must sit in an element with a lang attribute that is not English (ja, zh-Hans, ...).
A literal backslash followed by n inside <pre> or <code> fails.
Prose outside <pre> and <code> must not say that a render "writes only the output file" (it also writes working files in
.dalcy; the report files are the opt-in ones), nor call a rerun "the commands this page's media ran" (a rerun with a later
dalcy is not what made the media shown; label it as a repeat).
No page says a hard window edge is hard only on whole pixels (EDGE_CLAIMS); dalcy decides each pixel by its centre.
A .dalcy directory anywhere fails (dalcy's scratch files; /.dalcy/ is ignored by git).
Every <img> outside the header has an alt attribute and numeric width and height.
EAC_PAGE (editing-as-code.html) exists and its lead text holds EAC_TERM. In its lead text, index.html links EAC_PAGE
and says agent (AGENT_WORD). Every such lead rule reads lead_text(): the visible text and links inside <main>. Visible
leaves out any element with a hidden attribute, aria-hidden="true", or a style of display:none or visibility:hidden, and
everything inside it, so text in <head>, the site header, the footer or a hidden element does not count. index.html names ffmpeg as the renderer (RENDERER), and has no <h2> titled like a discussion section
(DISCUSSION_H2: "Why ...", "How ..."); the discussion lives on EAC_PAGE. In lead_text(), index.html has exactly one visible element of class "tagline", its text is TAGLINE, and its <title> and
<meta name="description"> both start with TAGLINE. No page says a BANNED phrase ("AI-powered",
"FFmpeg wrapper") in its text or in a <meta> content attribute. A page whose text holds "Editing as Code" may not say "coined" or "invented" (TERM_ORIGIN).
Every page's <head> has exactly one <meta name="description"> and exactly one of each social-preview tag in OG_TAGS,
and no other og: or twitter: tag. og:title and twitter:title equal the <title>; og:description and twitter:description
equal the description; og:url is SITE_URL plus the page (SITE_URL alone for index.html); og:image and twitter:image are
OG_IMAGE, whose file must exist unless its path is in FILES_NOT_YET_ADDED (and must not be listed there once it exists).
tools/og-tags.py writes the tags.
Every local resource path (src, srcset, poster, link href, ...) is canonical: relative, with no "./", "..", "//" or
backslash (canonical()).
Every <img> whose src resolves into SCREENSHOT_DIR (dalcy-ui screenshots) has non-empty alt text, is a whole valid PNG
(read_png: signature, chunk CRCs, IEND last, IHDR values the PNG specification allows, chunk order, and image data
that inflates to exactly the scanlines needed, each with a filter type of 0 to 4) of at most SCREENSHOT_MAX
bytes, and has width and height attributes equal to the PNG's pixel size.
Files over 2 MB fail.
"""
import os
import posixpath
import re
import shutil
import subprocess
import sys
import zlib
from html.parser import HTMLParser
from urllib.parse import unquote, urlsplit

ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP = {".git", ".worktrees", ".tmp"}
SKIP_PATHS = {os.path.join(ROOT, "tools", "fixtures")}
RES_ATTRS = {
    "img": ["src", "srcset"], "source": ["src", "srcset"], "video": ["src", "poster"],
    "audio": ["src"], "link": ["href"], "iframe": ["src"], "embed": ["src"],
    "object": ["data"], "track": ["src"], "input": ["src"],
}
errors = []


def err(msg):
    errors.append(msg)


def is_external(u):
    return bool(urlsplit(u).scheme) or u.startswith("//")


CJK = re.compile("[\u3000-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uff66-\uff9f]")
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}
TEXT_ATTRS = ("alt", "title", "label", "aria-label", "content")


HIDING_STYLE = re.compile(r"display\s*:\s*none|visibility\s*:\s*hidden", re.I)


def is_hidden(attrs):
    """True when an element with these attributes is not shown: hidden, aria-hidden="true", or a hiding style."""
    return "hidden" in attrs or (attrs.get("aria-hidden") or "").strip().lower() == "true" \
        or bool(HIDING_STYLE.search(attrs.get("style") or ""))


def lead_text(pg):
    """What a visitor sees in a page's main content: its visible text, its visible links, and the visible text of each
    visible element of class "tagline", all inside <main>."""
    return " ".join(pg.main_text.split()), pg.main_hrefs, [" ".join(t.split()) for t in pg.taglines]


def canonical(path):
    """The one form of a local resource path: relative, no "." or ".." parts, no empty parts, forward slashes."""
    return posixpath.normpath(unquote(path).replace("\\", "/")).lstrip("/")


def is_canonical(path):
    """True when a local resource path is written in its one form: no "./", "..", "//" or backslash, not absolute."""
    raw = unquote(path)
    return raw == canonical(path) and ".." not in raw.split("/")


def is_cjk_lang(lang):
    """True when the text is tagged with a language other than English, such as ja or zh-Hans."""
    return lang.split("-")[0] not in ("", "en")


BUILT = set()   # every line of every media/*/commands.txt: the dalcy commands that site builds ran
for _d, _dirs, _files in os.walk(os.path.join(ROOT, "media")):
    if "commands.txt" in _files:
        with open(os.path.join(_d, "commands.txt"), encoding="utf-8") as _fh:
            BUILT.update(l.strip() for l in _fh if l.strip())


# Every other line of every media/*/*.txt log: what the commands printed and what the meters measured.
LOGGED = set()
for _d, _dirs, _files in os.walk(os.path.join(ROOT, "media")):
    for _f in _files:
        if _f.endswith(".txt") and _f not in ("commands.txt", "exits.txt"):
            with open(os.path.join(_d, _f), encoding="utf-8") as _fh:
                LOGGED.update(" ".join(l.split()) for l in _fh if l.strip())
# A <pre> line that gives a check status ("pass  hum: ...") or a level in dB must be a line of such a log.
OUTPUT_LINE = re.compile(r"^(pass|warn|fail|error) {1,2}[a-z_]+: |\d dB$")


# media/*/exits.txt: one line per command a build ran, "<exit status> <command line>". A page that shows a command
# that did not exit 0 must say so with <span class="exit" data-exit="N" data-cmd="...">exit code N</span>.
EXITS = {}
for _d, _dirs, _files in os.walk(os.path.join(ROOT, "media")):
    if "exits.txt" in _files:
        with open(os.path.join(_d, "exits.txt"), encoding="utf-8") as _fh:
            for _l in _fh:
                _st, _, _cmd = _l.strip().partition(" ")
                if _cmd:
                    EXITS.setdefault(_cmd, set()).add(_st)


FOOTER_LINKS = [("features.html", "Features"), ("agents.html", "Agentic editing"),
                ("guide.html", "Guide for agents"), ("credits.html", "Credits"), ("credits.html#license", "License"), ("https://github.com/dalcyhq", "GitHub")]
FOOTER_CLASS = "site"
GUIDE_PAGE = "guide.html"
# The features lists: the features grid, the home page's jobs list and the feature pager. The guide is in none of them.
FEATURE_LIST_TAGS = {("ul", "grid"), ("ul", "jobs"), ("nav", "pager")}
FAVICON = "logo/favicon-32.png"
TOUCH_ICON = "logo/apple-touch-icon.png"
LOGO_SRC = "logo/dalcy-logo-256.png"
NO_CREDIT_IMAGES = {"media/home/agentic-workflow-1200.png"}
HOME_HREF = "index.html"
EAC_TERM = "Editing as Code (EaC)"
EAC_PAGE = "editing-as-code.html"
TAGLINE = "Agentic Video Editing. Editing as Code."
SITE_URL = "https://dalcyhq.github.io/"
OG_IMAGE_PATH = "media/og.png"
OG_IMAGE = SITE_URL + OG_IMAGE_PATH
# Files a page points at that the owner has not added yet. The checker allows them to be missing, and fails once one
# exists while still listed here. Remove the entry when the owner adds the file.
FILES_NOT_YET_ADDED = {
    OG_IMAGE_PATH: "the social-preview image; the owner makes it",
}
# The social-preview tags: (attribute, key) -> the value, from the page's title, description and path.
OG_TAGS = {
    ("property", "og:type"): lambda t, d, u: "website",
    ("property", "og:site_name"): lambda t, d, u: "dalcy",
    ("property", "og:url"): lambda t, d, u: u,
    ("property", "og:title"): lambda t, d, u: t,
    ("property", "og:description"): lambda t, d, u: d,
    ("property", "og:image"): lambda t, d, u: OG_IMAGE,
    ("name", "twitter:card"): lambda t, d, u: "summary_large_image",
    ("name", "twitter:title"): lambda t, d, u: t,
    ("name", "twitter:description"): lambda t, d, u: d,
    ("name", "twitter:image"): lambda t, d, u: OG_IMAGE,
}
RENDERER = re.compile(r"\brenders? (it |the edit )?with ffmpeg\b", re.I)
AGENT_WORD = re.compile(r"\bagents?\b", re.I)
DISCUSSION_H2 = re.compile(r"^\s*(why|how)\b", re.I)
BANNED = re.compile(r"\bAI[- ]powered\b|\bffmpeg[- ]wrapper\b", re.I)
TERM_ORIGIN = re.compile(r"\b(coined|invented)\b", re.I)
FOOTER_TOKENS = [("<", "nav", (("aria-label", "Footer"),))]
# Screenshots of dalcy-ui (media-src/ui/make.sh): each is a PNG of at most SCREENSHOT_MAX bytes, shown at its own pixel
# size with alt text.
SCREENSHOT_DIR = "media/ui/"
SCREENSHOT_MAX = 200 * 1024
for _href, _text in FOOTER_LINKS:
    FOOTER_TOKENS += [("<", "a", (("href", _href),)), _text, (">", "a")]
FOOTER_TOKENS.append((">", "nav"))


class Page(HTMLParser):
    def __init__(self, path):
        super().__init__(convert_charrefs=True)
        self.path = path
        self.ids = set()
        self.h1 = 0
        self.title = ""
        self.in_title = False
        self.lang = False
        self.refs = []   # (kind, url) kind: "res" or "nav"
        self.built_pre = 0     # lines of <pre> blocks that a build logged in commands.txt
        self.pre_cmds = set()  # lines of <pre> blocks that a build logged
        self.exit_spans = []   # (data-cmd, data-exit, text) of every <span class="exit">
        self.exit_span = None  # the open one: [data-cmd, data-exit, text so far]
        self.is_feature = False   # the page has the feature pager
        self.stack = []        # open <figure>/<li> containers: [credit_seen]
        self.credit_tag = None   # tag name of the open credit element
        self.credit_depth = 0
        self.video = None      # open <video>: [src, has_track]
        self.videos = []
        self.code_depth = 0    # open <pre>/<code> elements
        self.code_stack = []   # open <pre>/<code> elements: [tag, text so far]
        self.langs = []        # (tag, language) of open elements; language is inherited
        self.page_lang = ""
        self.footers = []      # every parsed <footer>: (class attribute, its content as tokens); comments are not parsed
        self.foot = None       # tokens of the open <footer>
        self.in_header = False   # inside <header class="site">
        self.in_name = None      # attributes of the open <a class="name"> of that header, else None
        self.in_head = False     # inside <head>
        self.header_imgs = []    # every <img> in the header: (attributes of the name link it is in or None, attributes)
        self.icons = []          # every <link> whose rel has "icon" in it: (rel tokens, href, inside <head>)
        self.lists = []          # every open <ul> and <nav>: [tag, features-list class or None]
        self.cards = []          # every <li> of a grid: [has a picture, hrefs inside it]
        self.feat_hrefs = []     # every href inside a features list
        self.prose = []          # text outside <pre> and <code>
        self.text = ""           # all text of the page, tags stripped
        self.main_depth = 0      # open <main> elements
        self.hidden = []         # (tag, hidden) of open elements; hidden is inherited from the parent
        self.main_hrefs = []     # every visible <a href> inside <main>; read it through lead_text()
        self.main_text = ""      # all visible text inside <main>; read it through lead_text()
        self.meta_text = []      # the content attribute of every <meta>
        self.description = None  # the content of <meta name="description">
        self.descriptions = 0    # <meta name="description"> elements inside <head>
        self.social = []         # every og: or twitter: <meta>: (attribute, key, content, inside <head>)
        self.taglines = []       # the visible text of every visible element of class "tagline" in <main>; read it through lead_text()
        self.tagline = None      # the open one: [tag, depth]
        self.h2s = []            # the text of every <h2>
        self.in_h2 = False
        self.shots = []          # attributes of every <img>; the screenshot rules use those under SCREENSHOT_DIR

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if self.foot is not None:
            self.foot.append(("<", tag, tuple(sorted(attrs))))
        if tag == "footer":
            self.foot = []
            self.footers.append((attrs, self.foot))
        if tag == "head":
            self.in_head = True
        if tag == "meta" and a.get("content"):
            self.meta_text.append(a["content"])
        if tag == "meta" and (a.get("name") or "").lower() == "description":
            # A description outside <head> still replaces the value the preview tags are compared with; only the
            # count in <head> is checked. Left as is by review decision (PR 54): tools/og-tags.py writes one
            # description in <head>, and the preview checks get tightened when the owner adds media/og.png.
            self.description = a.get("content") or ""
            self.descriptions += self.in_head
        if tag == "meta":
            for attr in ("property", "name"):
                key = (a.get(attr) or "").strip()
                if key.lower().startswith(("og:", "twitter:")):
                    self.social.append((attr, key, a.get("content"), self.in_head))
        hidden = bool(self.hidden and self.hidden[-1][1]) or is_hidden(a)
        if tag not in VOID:
            self.hidden.append((tag, hidden))
        if tag == "main":
            self.main_depth += 1
        if self.tagline is not None and tag == self.tagline[0]:
            self.tagline[1] += 1
        elif self.tagline is None and tag not in VOID and self.main_depth and not hidden \
                and "tagline" in (a.get("class") or "").split():
            self.tagline = [tag, 1]
            self.taglines.append("")
        if tag == "a" and self.main_depth and not hidden and a.get("href"):
            self.main_hrefs.append(a["href"])
        if tag == "h2":
            self.in_h2 = True
            self.h2s.append("")
        if tag == "header" and "site" in (a.get("class") or "").split():
            self.in_header = True
        if self.in_header and tag == "a" and "name" in (a.get("class") or "").split():
            self.in_name = a
        if self.in_header and tag == "img":
            self.header_imgs.append((self.in_name, a))
        if tag == "link" and any("icon" in r for r in (a.get("rel") or "").lower().split()):
            self.icons.append((tuple((a.get("rel") or "").lower().split()), (a.get("href") or "").strip(), self.in_head))
        if tag == "html":
            self.page_lang = (a.get("lang") or "").lower()
        lang = (a.get("lang") or (self.langs[-1][1] if self.langs else self.page_lang)).lower()
        if self.page_lang.startswith("en") and not is_cjk_lang(lang):
            for k in TEXT_ATTRS:
                if CJK.search(a.get(k) or "") and not (tag == "meta" and k == "content" and a.get("name") != "description"):
                    err(f"{self.path}: <{tag} {k}> has Japanese or Chinese text and not tagged with its language; tag it with the right language (ja, zh-Hans, ...)")
        if tag not in VOID:
            self.langs.append((tag, lang))
        if tag in ("pre", "code"):
            self.code_depth += 1
        if tag in ("pre", "code"):
            self.code_stack.append([tag, ""])
        if tag in ("ul", "nav"):
            kind = next((k for k in (a.get("class") or "").split() if (tag, k) in FEATURE_LIST_TAGS), None)
            self.lists.append([tag, kind])
        in_feat = any(k for _, k in self.lists)
        if in_feat and tag == "a" and a.get("href"):
            self.feat_hrefs.append(a["href"])
        if tag == "li" and self.lists and self.lists[-1][1] == "grid":
            self.cards.append([False, []])   # a card is an <li> directly in a grid, not one in a list inside a card
        if self.cards and any(k == "grid" for _, k in self.lists):
            if tag == "img":
                self.cards[-1][0] = True
            if tag == "a" and a.get("href"):
                self.cards[-1][1].append(a["href"])
        if tag in ("figure", "li"):
            self.stack.append([False])
        if self.credit_tag:
            if tag == self.credit_tag:
                self.credit_depth += 1
            if tag == "a" and "creativecommons.org" in (a.get("href") or "").lower() and self.stack:
                self.stack[-1][0] = True
        elif "credit" in (a.get("class") or "").lower().split():
            self.credit_tag = tag
            self.credit_depth = 1
        if tag in ("img", "video") and not (tag == "img" and (self.in_header or a.get("src") in NO_CREDIT_IMAGES)):
            if not self.stack or not self.stack[-1][0]:
                err(f"{self.path}: <{tag}> has no credit with a license link before it in its figure")
        if tag == "img":
            self.shots.append(a)   # the screenshot rules pick the ones that resolve into SCREENSHOT_DIR
        if tag == "img" and not self.in_header:
            if a.get("alt") is None or not ((a.get("width") or "").isdigit() and (a.get("height") or "").isdigit()):
                err(f"{self.path}: <img src=\"{a.get('src')}\"> needs an alt attribute and numeric width and height")
        if tag == "video":
            self.video = [[a["src"]] if a.get("src") else [], False]
        if tag == "source" and self.video is not None and a.get("src"):
            self.video[0].append(a["src"])
        if tag == "track" and self.video is not None and (a.get("kind") or "").lower() == "captions" \
                and (a.get("src") or "").strip():
            self.video[1] = True
        if "id" in a:
            self.ids.add(a["id"])
        if tag == "html" and a.get("lang"):
            self.lang = True
        if tag == "h1":
            self.h1 += 1
        if tag == "title":
            self.in_title = True
        if tag == "script":
            err(f"{self.path}: has a script")
        if tag == "style":
            err(f"{self.path}: has a <style> block")
        if tag == "base":
            err(f"{self.path}: has a <base>")
        for k, v in a.items():
            if k.startswith("on"):
                err(f"{self.path}: event attribute {k}")
            if v and v.strip().lower().startswith("javascript:"):
                err(f"{self.path}: javascript: URL")
        for k in RES_ATTRS.get(tag, []):
            if k in a and a[k]:
                if k == "srcset":
                    for part in a[k].split(","):
                        if part.strip():
                            self.refs.append(("res", part.split()[0]))
                else:
                    self.refs.append(("res", a[k]))
        if tag == "span" and "exit" in (a.get("class") or "").split():
            self.exit_span = [a.get("data-cmd", ""), a.get("data-exit", ""), ""]
        if tag == "nav" and a.get("class") == "pager":
            self.is_feature = True
        if tag == "a" and a.get("href"):
            self.refs.append(("nav", a["href"]))
        if "style" in a:
            err(f"{self.path}: has a style attribute")

    def handle_endtag(self, tag):
        if tag == "span" and self.exit_span is not None:
            self.exit_spans.append(tuple(self.exit_span))
            self.exit_span = None
        if tag in ("ul", "nav") and self.lists and self.lists[-1][0] == tag:
            self.lists.pop()
        if tag == "head":
            self.in_head = False
        if tag == "h2":
            self.in_h2 = False
        if tag not in VOID and self.hidden and self.hidden[-1][0] == tag:
            self.hidden.pop()
        if self.tagline is not None and tag == self.tagline[0]:
            self.tagline[1] -= 1
            if self.tagline[1] == 0:
                self.tagline = None
        if tag == "main" and self.main_depth:
            self.main_depth -= 1
        if tag == "header":
            self.in_header = False
        if tag == "a":
            self.in_name = None
        if tag == "footer":
            self.foot = None
        elif self.foot is not None:
            self.foot.append((">", tag))
        if tag not in VOID and self.langs and self.langs[-1][0] == tag:
            self.langs.pop()
        if tag in ("pre", "code") and self.code_depth:
            self.code_depth -= 1
        if tag in ("pre", "code") and self.code_stack and self.code_stack[-1][0] == tag:
            kind, text = self.code_stack.pop()
            if not self.code_stack:   # the outermost pre or code element: its whole text, tags stripped
                for line in text.split("\n"):
                    line = " ".join(line.split())
                    # Why the two differ: a <pre> block is a command to copy, so it must be exactly what a build ran.
                    # Prose inside <code> names a command, such as `dalcy scope`, so it may be the start of a logged
                    # line. Prose that names a command no build ran must drop the "dalcy " prefix.
                    if kind == "pre" and line in BUILT:
                        self.built_pre += 1
                        self.pre_cmds.add(line)
                    if kind == "pre" and OUTPUT_LINE.search(line) and line not in LOGGED:
                        err(f"{self.path}: a status or meter line that no media/*/*.txt log has, so a build did not print it: {line[:70]!r}")
                    if line.startswith("dalcy ") and line not in BUILT and not (
                            kind == "code" and any(b == line or b.startswith(line + " ") for b in BUILT)):
                        err(f"{self.path}: command not in any media/*/commands.txt, so no build ran it: {line[:60]!r}")
        if self.credit_tag and tag == self.credit_tag:
            self.credit_depth -= 1
            if self.credit_depth == 0:
                self.credit_tag = None
        if tag in ("figure", "li") and self.stack:
            self.stack.pop()
        if tag == "video" and self.video is not None:
            self.videos.append(self.video)
            self.video = None
        if tag == "title":
            self.in_title = False

    def handle_data(self, data):
        if self.exit_span is not None:
            self.exit_span[2] += data
        if self.foot is not None and data.strip():
            self.foot.append(" ".join(data.split()))
        for item in self.code_stack:
            item[1] += data
        if not self.code_stack:
            self.prose.append(data)
        lang = self.langs[-1][1] if self.langs else self.page_lang
        if self.page_lang.startswith("en") and not is_cjk_lang(lang) and CJK.search(data):
            err(f"{self.path}: Japanese or Chinese text not tagged with its language; tag it with the right language (ja, zh-Hans, ...): {data.strip()[:30]!r}")
        if self.code_depth and "\\n" in data:
            err(f"{self.path}: a literal backslash-n inside <pre> or <code>; use a real newline")
        if self.in_title:
            self.title += data
        if self.in_h2:
            self.h2s[-1] += data
        if self.main_depth and not (self.hidden and self.hidden[-1][1]):
            self.main_text += data
            if self.tagline is not None:
                self.taglines[-1] += data
        self.text += data


def check_css(path, text):
    """A stylesheet may not use @import. Every url(...) must be a relative path to an existing file."""
    rel = os.path.relpath(path, ROOT)
    if re.search(r"@import", text, re.I):
        err(f"{rel}: @import")
    for m in re.finditer(r"url\(\s*['\"]?([^'\")]*)['\"]?\s*\)", text, re.I):
        u = m.group(1).strip()
        if not u or is_external(u) or u.startswith("/") or u.lower().startswith(("data:", "javascript:")):
            err(f"{rel}: url({u}) is not a relative file path")
            continue
        target = os.path.normpath(os.path.join(os.path.dirname(path), unquote(u.split("#")[0].split("?")[0])))
        if not target.startswith(ROOT + os.sep) or not os.path.isfile(target):
            err(f"{rel}: url({u}) names no file in the repository")


def walk(ext):
    for d, dirs, files in os.walk(ROOT):
        dirs[:] = [x for x in dirs if x not in SKIP and os.path.join(d, x) not in SKIP_PATHS]
        for f in files:
            if f.endswith(ext):
                yield os.path.join(d, f)


pages = {}
for p in walk(".html"):
    with open(p, encoding="utf-8") as fh:
        pg = Page(os.path.relpath(p, ROOT))
        pg.feed(fh.read())
    pages[os.path.abspath(p)] = pg

for p, pg in pages.items():
    if os.path.dirname(p) != ROOT:
        err(f"{pg.path}: pages must be in the top-level directory")
    if not pg.lang:
        err(f"{pg.path}: no lang on <html>")
    if not pg.title.strip():
        err(f"{pg.path}: no title")
    if pg.h1 != 1:
        err(f"{pg.path}: {pg.h1} h1 elements, want 1")
    for srcs, has_track in pg.videos:
        if has_track:
            continue
        if not srcs:
            err(f"{pg.path}: <video> has no source")
        for src in srcs:
            f = os.path.normpath(os.path.join(os.path.dirname(p), unquote(urlsplit(src).path)))
            if not os.path.isfile(f):
                continue   # the missing file is reported below
            if not shutil.which("ffprobe"):
                err("ffprobe is needed to check videos without a caption track")
                continue
            r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a", "-show_entries",
                                "stream=index", "-of", "csv=p=0", f], capture_output=True, text=True)
            if r.returncode != 0:
                err(f"{pg.path}: ffprobe failed on {src}")
            elif r.stdout.strip():
                err(f"{pg.path}: video {src} has sound and no <track kind=captions src=...>")
    for kind, url in pg.refs:
        url = url.strip()
        if is_external(url):
            if kind == "res":
                err(f"{pg.path}: external resource {url}")
            continue
        u = urlsplit(url)
        if kind == "res" and u.path and not is_canonical(u.path):
            err(f"{pg.path}: resource path {url} is not canonical; write it as {canonical(u.path)!r}")
        target = p if not u.path else os.path.normpath(os.path.join(os.path.dirname(p), unquote(u.path)))
        if not target.startswith(ROOT):
            err(f"{pg.path}: link leaves the site: {url}")
            continue
        if os.path.isdir(target):
            target = os.path.join(target, "index.html")
        if not os.path.exists(target):
            err(f"{pg.path}: missing {url}")
            continue
        if u.fragment and target.endswith(".html"):
            other = pages.get(target)
            if other is None or u.fragment not in other.ids:
                err(f"{pg.path}: no id #{u.fragment} in {os.path.relpath(target, ROOT)}")

def home_path(h): return os.path.join(ROOT, h.path)


# The features and home leads promise every feature page shows the commands that ran, so each one must show one.
for p, pg in pages.items():
    if pg.is_feature and pg.built_pre == 0:
        err(f"{pg.path}: a feature page must show at least one dalcy command in a <pre> that a build logged")

# Two claims that are wrong about dalcy or about the media: see the module text.
WRONG_PROSE = [
    (re.compile(r"writes? only (?:its|the) output file", re.I),
     "says a render writes only the output file; it also writes working files in .dalcy, and only the report files are opt-in"),
    (re.compile(r"commands? (?:that )?this page['\u2019]s media ran", re.I),
     "calls its commands the ones this page's media ran; a rerun with a later dalcy is a repeat, so label it as one"),
    # With no feather a pixel is in a window or out of it by its centre; a moving edge changes which pixels are in, not how soft
    # the edge is (the build of window-keys.html shows it).
    (re.compile(r"hard[- ]edged only|edge moves between pixels|between pixels,? so it is hard", re.I),
     "says an edge is hard or soft depending on whether it falls on a whole pixel; dalcy tests pixel centres, so a hard edge between pixels does not blur"),
]
for p, pg in pages.items():
    text = " ".join("".join(pg.prose).split())
    for rx, why in WRONG_PROSE:
        m = rx.search(text)
        if m:
            err(f"{pg.path}: {why}: {m.group(0)!r}")

# A command a build ran and that did not exit 0 is shown with its exit status, and the status is the one logged.
for p, pg in pages.items():
    for cmd, want, text in pg.exit_spans:
        if cmd not in EXITS:
            err(f"{pg.path}: exit status given for a command no build logged in exits.txt: {cmd[:60]!r}")
        elif EXITS[cmd] != {want}:
            err(f"{pg.path}: {cmd[:60]!r} says exit {want}, but the build logged {sorted(EXITS[cmd])}")
        if " ".join(text.split()) != f"exit code {want}":
            err(f"{pg.path}: the exit span for {cmd[:60]!r} must read 'exit code {want}', not {text!r}")
    given = {cmd for cmd, want, text in pg.exit_spans}
    for cmd in sorted(pg.pre_cmds):
        if EXITS.get(cmd, {"0"}) != {"0"} and cmd not in given:
            err(f"{pg.path}: shows {cmd[:60]!r}, which exited {sorted(EXITS[cmd])} in the build; add <span class=\"exit\" ...>")

for p, pg in pages.items():
    if len(pg.footers) != 1:
        err(f"{pg.path}: {len(pg.footers)} <footer> elements, want 1")
    elif pg.footers[0] != ([("class", FOOTER_CLASS)], FOOTER_TOKENS):
        err(f"{pg.path}: the <footer> is not exactly class=\"{FOOTER_CLASS}\" with the nav of FOOTER_LINKS in tools/check.py")

for p, pg in pages.items():
    for rel, want in ((("icon",), FAVICON), (("apple-touch-icon",), TOUCH_ICON)):
        if sum(1 for r, h, in_head in pg.icons if r == rel and h == want and in_head) != 1 or len(pg.icons) != 2:
            err(f"{pg.path}: the <head> must hold exactly one <link rel=\"{rel[0]}\" href=\"{want}\"> and no other icon link anywhere")
    imgs = pg.header_imgs
    if len(imgs) != 1:
        err(f"{pg.path}: {len(imgs)} <img> elements in <header class=\"site\">, want 1 (the logo)")
    else:
        in_name, a = imgs[0]
        if in_name is None or in_name.get("href") != HOME_HREF or a.get("src") != LOGO_SRC:
            err(f"{pg.path}: the header logo must be <img src=\"{LOGO_SRC}\"> inside the <a class=\"name\" href=\"{HOME_HREF}\"> link")
        if a.get("alt") is None:
            err(f"{pg.path}: the header logo has no alt attribute (use alt=\"\": the name text sits beside it)")
        if not ((a.get("width") or "").isdigit() and (a.get("height") or "").isdigit()):
            err(f"{pg.path}: the header logo needs numeric width and height attributes")

for p, pg in pages.items():
    if not any(k == "nav" and os.path.normpath(os.path.join(os.path.dirname(p), unquote(urlsplit(u).path))) == os.path.join(ROOT, GUIDE_PAGE)
               for k, u in pg.refs if not is_external(u.strip()) and urlsplit(u).path):
        err(f"{pg.path}: no link to {GUIDE_PAGE}")

# A features grid holds feature cards: each has a picture like its siblings, and none is the guide, which is not a feature.
for p, pg in pages.items():
    for has_pic, hrefs in pg.cards:
        links_guide = [h for h in hrefs if urlsplit(h.strip()).path and not is_external(h.strip())
                       and os.path.normpath(os.path.join(os.path.dirname(p), unquote(urlsplit(h.strip()).path)))
                       == os.path.join(ROOT, GUIDE_PAGE)]
        if links_guide:
            err(f"{pg.path}: a card in a grid links {GUIDE_PAGE}; the guide is not a feature, link it in the text")
        if not has_pic:
            err(f"{pg.path}: a card in a grid has no <img>; every card has a picture like its siblings")
    for h in pg.feat_hrefs:
        h = h.strip()
        if urlsplit(h).path and not is_external(h) and os.path.normpath(
                os.path.join(os.path.dirname(p), unquote(urlsplit(h).path))) == os.path.join(ROOT, GUIDE_PAGE):
            err(f"{pg.path}: {GUIDE_PAGE} is linked from a features list (grid, jobs or pager); the guide is not a feature")

home = pages.get(os.path.join(ROOT, "index.html"))
if home is None:
    err("index.html: the site has no home page")
else:
    linked = {os.path.normpath(os.path.join(ROOT, unquote(urlsplit(u).path)))
              for k, u in home.refs if k == "nav" and not is_external(u.strip()) and urlsplit(u).path}
    for p in pages:
        if os.path.dirname(p) == ROOT and p != home_path(home) and p not in linked:
            err(f"{os.path.relpath(p, ROOT)}: not linked from index.html")
    # The home page shows results: it says an agent drives dalcy, says plainly that ffmpeg does the rendering, and
    # links the page that holds the discussion instead of carrying it.
    home_text = " ".join(home.text.split())
    lead, lead_hrefs, taglines = lead_text(home)
    if not AGENT_WORD.search(lead):
        err("index.html: does not say agent; the home page leads with editing by an agent")
    if not RENDERER.search(home_text):
        err("index.html: does not name ffmpeg as the renderer (for example 'renders it with ffmpeg')")
    if not any(urlsplit(h.strip()).path == EAC_PAGE for h in lead_hrefs if not is_external(h.strip())):
        err(f"index.html: does not link {EAC_PAGE} from the visible text of its <main>; the home page links the discussion")
    # The home page carries the owner's tagline, and its <title> and description start with it.
    if taglines != [TAGLINE]:
        err(f"index.html: the tagline element must read {TAGLINE!r} and appear once, found {taglines!r}")
    if not " ".join(home.title.split()).startswith(TAGLINE):
        err(f"index.html: the <title> does not start with the tagline {TAGLINE!r}")
    if not " ".join((home.description or "").split()).startswith(TAGLINE):
        err(f"index.html: the meta description does not start with the tagline {TAGLINE!r}")
    for h in home.h2s:
        if DISCUSSION_H2.search(h):
            err(f"index.html: has the heading {' '.join(h.split())!r}; a discussion section belongs on {EAC_PAGE}")

eac = pages.get(os.path.join(ROOT, EAC_PAGE))
if eac is None:
    err(f"{EAC_PAGE}: the site has no page for the Editing as Code discussion")
elif EAC_TERM not in lead_text(eac)[0]:
    err(f"{EAC_PAGE}: does not name {EAC_TERM!r}; the page introduces the term in full")

for p, pg in pages.items():
    for m in BANNED.finditer(" ".join((pg.text + " " + " ".join(pg.meta_text)).split())):
        err(f"{pg.path}: says {m.group(0)!r}; dalcy is not described that way")

# No page claims the term was made up here.
for p, pg in pages.items():
    text = " ".join(pg.text.split())
    m = TERM_ORIGIN.search(text) if "Editing as Code" in text else None
    if m:
        err(f"{pg.path}: says {m.group(0)!r} on a page about Editing as Code; do not claim the term")

# Social previews: the full tag set on every page, with values that match the page.
for p, pg in pages.items():
    if pg.descriptions != 1:
        err(f"{pg.path}: {pg.descriptions} <meta name=\"description\"> in <head>, want 1")
    title = " ".join(pg.title.split())
    desc = " ".join((pg.description or "").split())
    url = SITE_URL if os.path.basename(p) == "index.html" else SITE_URL + os.path.basename(p)
    seen = {}
    for attr, key, content, in_head in pg.social:
        if (attr, key) not in OG_TAGS:
            err(f"{pg.path}: <meta {attr}=\"{key}\"> is not a social-preview tag the site uses (OG_TAGS in tools/check.py)")
            continue
        if not in_head:
            err(f"{pg.path}: <meta {attr}=\"{key}\"> is outside <head>")
        seen[(attr, key)] = seen.get((attr, key), 0) + 1
        want = OG_TAGS[(attr, key)](title, desc, url)
        if " ".join((content or "").split()) != want:
            err(f"{pg.path}: <meta {attr}=\"{key}\"> is {content!r}, want {want!r}")
    for (attr, key), n in sorted(seen.items()):
        if n > 1:
            err(f"{pg.path}: <meta {attr}=\"{key}\"> appears {n} times, want 1")
    for attr, key in OG_TAGS:
        if (attr, key) not in seen:
            err(f"{pg.path}: no <meta {attr}=\"{key}\">; run tools/og-tags.py")
# Only the file's presence is checked, not that it is a readable PNG. Left as is by review decision (PR 54): the image
# is not in the repo yet. When the owner adds media/og.png, tighten this: check the PNG signature, and give the ok*
# fixtures a small PNG.
og_file = os.path.join(ROOT, OG_IMAGE_PATH)
if not os.path.isfile(og_file) and OG_IMAGE_PATH not in FILES_NOT_YET_ADDED:
    err(f"{OG_IMAGE_PATH}: the pages point og:image at it, and the file is missing")
for rel in sorted(FILES_NOT_YET_ADDED):
    if os.path.isfile(os.path.join(ROOT, rel)):
        err(f"{rel}: the file exists now; remove it from FILES_NOT_YET_ADDED in tools/check.py")

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PNG_CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}   # colour type -> samples per pixel
# colour type -> the bit depths the PNG specification allows for it (section 11.2.2, table 11.1)
PNG_DEPTHS = {0: (1, 2, 4, 8, 16), 2: (8, 16), 3: (1, 2, 4, 8), 4: (8, 16), 6: (8, 16)}
# The Adam7 interlace passes: (first column, first row, column step, row step).
ADAM7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4), (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]


def read_png(path):
    """Validate a whole PNG file and return ((width, height), None), or (None, the reason it is not a valid PNG).
    It checks the signature, every chunk's length and CRC, that the file ends with IEND, and IHDR: first, 13 bytes,
    a size of 1 to 2**31-1, a colour type and bit depth the PNG specification allows together (PNG_DEPTHS),
    compression 0, filter 0 and interlace 0 or 1. IHDR, PLTE and IEND appear once at most, IDAT chunks are
    consecutive, a palette image has a PLTE before IDAT that fits its bit depth, and a gray image has none. The image
    data must inflate completely to exactly the scanlines the image needs (each Adam7 pass for an interlaced one), and
    every scanline's filter type must be 0 to 4."""
    with open(path, "rb") as fh:
        data = fh.read()
    if data[:8] != PNG_SIGNATURE:
        return None, "no PNG signature"
    pos, chunks, idat = 8, [], b""
    while True:
        if pos + 12 > len(data):
            return None, f"truncated at byte {pos}: no IEND"
        n = int.from_bytes(data[pos:pos + 4], "big")
        kind, body = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + n]
        if pos + 12 + n > len(data):
            return None, f"chunk {kind!r} at byte {pos} runs past the end of the file"
        if zlib.crc32(kind + body) != int.from_bytes(data[pos + 8 + n:pos + 12 + n], "big"):
            return None, f"chunk {kind!r} at byte {pos} has a bad CRC"
        chunks.append(kind)
        if kind == b"IDAT":
            idat += body
        pos += 12 + n
        if kind == b"IEND":
            break
    if pos != len(data):
        return None, f"{len(data) - pos} bytes after IEND"
    if chunks[0] != b"IHDR":
        return None, "IHDR is not the first chunk"
    if int.from_bytes(data[8:12], "big") != 13:
        return None, "IHDR is not 13 bytes long"
    body = data[16:29]
    w, h = int.from_bytes(body[0:4], "big"), int.from_bytes(body[4:8], "big")
    depth, ctype, compression, filtering, interlace = body[8], body[9], body[10], body[11], body[12]
    if not 0 < w < 2 ** 31 or not 0 < h < 2 ** 31:
        return None, f"IHDR size {w}x{h} is out of range"
    if depth not in PNG_DEPTHS.get(ctype, ()):
        return None, f"IHDR colour type {ctype} with bit depth {depth} is not allowed"
    if compression != 0 or filtering != 0 or interlace not in (0, 1):
        return None, f"IHDR compression {compression}, filter {filtering} or interlace {interlace} is not allowed"
    if chunks.count(b"IHDR") != 1 or chunks.count(b"IEND") != 1 or chunks.count(b"PLTE") > 1:
        return None, "IHDR, IEND or PLTE appears more than once"
    if b"IDAT" not in chunks:
        return None, "no IDAT chunk"
    first, last = chunks.index(b"IDAT"), len(chunks) - 1 - chunks[::-1].index(b"IDAT")
    if any(c != b"IDAT" for c in chunks[first:last + 1]):
        return None, "IDAT chunks are not consecutive"
    if ctype == 3 and b"PLTE" not in chunks[:first]:
        return None, "a palette image has no PLTE before its IDAT"
    if ctype in (0, 4) and b"PLTE" in chunks:
        return None, f"colour type {ctype} may not have a PLTE"
    if b"PLTE" in chunks:
        plte = plte_len(data)
        if plte % 3 or not 3 <= plte <= 768 or (ctype == 3 and plte // 3 > 2 ** depth):
            return None, f"PLTE of {plte} bytes does not fit colour type {ctype} at bit depth {depth}"
    d = zlib.decompressobj()
    try:
        raw = d.decompress(idat) + d.flush()
    except zlib.error as e:
        return None, f"image data does not inflate: {e}"
    if not d.eof:
        return None, "image data is cut short"
    # The scanlines: one pass for a plain image, the seven Adam7 passes for an interlaced one. Each row is a filter
    # type byte (0 to 4) and the row's pixels.
    passes = [(0, 0, 1, 1)] if interlace == 0 else ADAM7
    pos = 0
    for xs, ys, dx, dy in passes:
        pw, ph = max(0, (w - xs + dx - 1) // dx), max(0, (h - ys + dy - 1) // dy)
        if not pw or not ph:
            continue
        row = 1 + (pw * PNG_CHANNELS[ctype] * depth + 7) // 8
        for y in range(ph):
            if pos + row > len(raw):
                return None, f"image data is {len(raw)} bytes, too short for a {w}x{h} image"
            if raw[pos] > 4:
                return None, f"a row has filter type {raw[pos]}, above 4"
            pos += row
    if pos != len(raw):
        return None, f"image data is {len(raw)} bytes, not the {pos} a {w}x{h} image needs"
    return (w, h), None


def plte_len(data):
    """The length of the PLTE chunk of a PNG whose chunks were already walked."""
    pos = 8
    while data[pos + 4:pos + 8] != b"PLTE":
        pos += 12 + int.from_bytes(data[pos:pos + 4], "big")
    return int.from_bytes(data[pos:pos + 4], "big")


SHOT_ROOT = os.path.join(ROOT, SCREENSHOT_DIR.rstrip("/"))
for p, pg in pages.items():
    for a in pg.shots:
        src = a.get("src") or ""
        if is_external(src):
            continue
        f = os.path.normpath(os.path.join(os.path.dirname(p), unquote(urlsplit(src).path)))
        if os.path.dirname(f) != SHOT_ROOT and not f.startswith(SHOT_ROOT + os.sep):
            continue
        if not os.path.isfile(f):
            continue   # the missing file is reported above
        if not (a.get("alt") or "").strip():
            err(f"{pg.path}: screenshot {src} has empty alt text; say what the screenshot shows")
        size, why = read_png(f)
        if size is None:
            err(f"{pg.path}: screenshot {src} is not a valid PNG: {why}")
            continue
        if os.path.getsize(f) > SCREENSHOT_MAX:
            err(f"{pg.path}: screenshot {src} is {os.path.getsize(f)} bytes, over {SCREENSHOT_MAX}; optimize it")
        if (a.get("width"), a.get("height")) != (str(size[0]), str(size[1])):
            err(f"{pg.path}: screenshot {src} is {size[0]}x{size[1]}, but the <img> says "
                f"{a.get('width')}x{a.get('height')}")

for p in walk(".css"):
    with open(p, encoding="utf-8") as fh:
        check_css(p, fh.read())

for d, dirs, files in os.walk(ROOT):
    dirs[:] = [x for x in dirs if x not in SKIP and os.path.join(d, x) not in SKIP_PATHS]
    if ".dalcy" in dirs:
        err(f"{os.path.relpath(os.path.join(d, '.dalcy'), ROOT)}: dalcy scratch directory; delete it")
    for f in files:
        fp = os.path.join(d, f)
        if os.path.getsize(fp) > 2 * 1024 * 1024:
            err(f"{os.path.relpath(fp, ROOT)}: over 2 MB")

if errors:
    print("\n".join("ERROR: " + e for e in errors))
    sys.exit(1)
print(f"site check ok ({len(pages)} pages)")
