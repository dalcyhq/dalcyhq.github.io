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
Files over 2 MB fail.
"""
import os
import re
import sys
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

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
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
        if tag == "a" and a.get("href"):
            self.refs.append(("nav", a["href"]))
        if "style" in a:
            err(f"{self.path}: has a style attribute")

    def handle_endtag(self, tag):
        if tag == "title":
            self.in_title = False

    def handle_data(self, data):
        if self.in_title:
            self.title += data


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
    for kind, url in pg.refs:
        url = url.strip()
        if is_external(url):
            if kind == "res":
                err(f"{pg.path}: external resource {url}")
            continue
        u = urlsplit(url)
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

for p in walk(".css"):
    with open(p, encoding="utf-8") as fh:
        check_css(p, fh.read())

for d, dirs, files in os.walk(ROOT):
    dirs[:] = [x for x in dirs if x not in SKIP and os.path.join(d, x) not in SKIP_PATHS]
    for f in files:
        fp = os.path.join(d, f)
        if os.path.getsize(fp) > 2 * 1024 * 1024:
            err(f"{os.path.relpath(fp, ROOT)}: over 2 MB")

if errors:
    print("\n".join("ERROR: " + e for e in errors))
    sys.exit(1)
print(f"site check ok ({len(pages)} pages)")
