#!/usr/bin/env python3
"""Check a built site for what the Hugo build does not. Run as: python3 -I tools/check-site.py public

- Every local link and resource (href, src, srcset, poster, data, and url() or @import in a stylesheet, <style> block
  or style attribute) points at a file in the build, and a #fragment names an id in the target page. A site-root path
  (/guide.html) and a link to SITE_HOST count as local.
- No page or stylesheet loads a resource from another host (scripts, styles, icons, images, media, frames, fonts).
  Plain <a href> links to other sites are fine.
- No file is over its size cap (SIZE_CAPS: the dalcy-ui screenshots, then every other file).
- index.html has exactly one element of class "tagline" reading TAGLINE, and its <title> and meta description start
  with TAGLINE.
"""
import os
import posixpath
import re
import sys
from html.parser import HTMLParser
from urllib.parse import unquote, urlsplit

TAGLINE = "Agentic Video Editing. Editing as Code."
SITE_HOST = "dalcyhq.github.io"
CSS_URL = re.compile(r"""url\(\s*['"]?([^'")]+)|@import\s+['"]([^'"]+)""", re.I)
# First matching path prefix wins.
SIZE_CAPS = [("media/ui/", 200 * 1024), ("", 2 * 1024 * 1024)]
LINK_ATTRS = {"href", "src", "srcset", "poster", "data"}
# <a href> may leave the site. Everything else that names a URL loads it as part of the page.
NAVIGATION = {("a", "href")}
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}


class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.urls = []  # (tag, attr, url)
        self.ids = set()
        self.title = ""
        self.description = ""
        self.taglines = []
        self.stack = []  # open tags; the index of an open tagline element is kept in self.open_tagline
        self.open_tagline = None
        self.in_title = False
        self.in_style = False

    def handle_starttag(self, tag, attrs):
        a = {k: v or "" for k, v in attrs}
        for k in ("id", "name"):
            if a.get(k) and (k == "id" or tag == "a"):
                self.ids.add(a[k])
        for k, v in a.items():
            if k not in LINK_ATTRS or tag == "meta":
                continue
            if k == "srcset":
                self.urls += [(tag, k, c.split()[0]) for c in v.split(",") if c.strip()]
            else:
                self.urls.append((tag, k, v))
        self.urls += [(tag, "style", u) for u in css_urls(a.get("style", ""))]
        if tag == "meta" and a.get("name") == "description":
            self.description = a.get("content", "")
        self.in_title = tag == "title"
        self.in_style = tag == "style"
        if tag in VOID:
            return
        self.stack.append(tag)
        if self.open_tagline is None and "tagline" in a.get("class", "").split():
            self.open_tagline = len(self.stack)
            self.taglines.append("")

    def handle_endtag(self, tag):
        self.in_title = self.in_style = False
        if tag in self.stack:
            while self.stack and self.stack.pop() != tag:
                pass
            if self.open_tagline is not None and len(self.stack) < self.open_tagline:
                self.open_tagline = None

    def handle_data(self, data):
        if self.in_title:
            self.title += data
        if self.in_style:
            self.urls += [("style", "css", u) for u in css_urls(data)]
        if self.open_tagline is not None:
            self.taglines[-1] += data


def css_urls(text):
    return [a or b for a, b in CSS_URL.findall(re.sub(r"/\*.*?\*/", "", text, flags=re.S))]


def external(url):
    u = urlsplit(url)
    if u.netloc == SITE_HOST and u.scheme in ("http", "https", ""):
        return False
    return bool(u.scheme or u.netloc)


def main(root):
    errors = []
    pages, css, sizes = {}, {}, {}
    for d, _, files in os.walk(root):
        for f in files:
            rel = os.path.relpath(os.path.join(d, f), root).replace(os.sep, "/")
            sizes[rel] = os.path.getsize(os.path.join(d, f))
            if f.endswith(".html"):
                p = Page()
                with open(os.path.join(d, f), encoding="utf-8") as fh:
                    p.feed(fh.read())
                pages[rel] = p
            elif f.endswith(".css"):
                with open(os.path.join(d, f), encoding="utf-8") as fh:
                    css[rel] = css_urls(fh.read())

    refs = [(src, tag, attr, url) for src, p in pages.items() for tag, attr, url in p.urls]
    refs += [(src, "css", "url", u) for src, found in css.items() for u in found]
    for src, tag, attr, url in refs:
        where = f"{src}: <{tag} {attr}={url!r}>"
        if url.startswith(("mailto:", "tel:")):
            continue
        if external(url):
            if (tag, attr) not in NAVIGATION:
                errors.append(f"{where} loads a resource from another host")
            continue
        u = urlsplit(url)
        path = unquote(u.path)
        if path.endswith("/"):
            path += "index.html"
        if path.startswith("/"):
            target = posixpath.normpath(path).lstrip("/")
        elif path:
            target = posixpath.normpath(posixpath.join(posixpath.dirname(src), path))
        else:
            target = src
        if target not in sizes:
            errors.append(f"{where} points at a missing file {target}")
        elif u.fragment and target in pages and unquote(u.fragment) not in pages[target].ids:
            errors.append(f"{where}: {target} has no id {u.fragment!r}")

    for rel, size in sorted(sizes.items()):
        cap = next(c for prefix, c in SIZE_CAPS if rel.startswith(prefix))
        if size > cap:
            errors.append(f"{rel}: {size} bytes, over the {cap}-byte cap")

    home = pages.get("index.html")
    if home is None:
        errors.append("index.html: missing")
    else:
        taglines = [" ".join(t.split()) for t in home.taglines]
        if taglines != [TAGLINE]:
            errors.append(f"index.html: want one tagline element reading {TAGLINE!r}, found {taglines!r}")
        if not " ".join(home.title.split()).startswith(TAGLINE):
            errors.append(f"index.html: the <title> does not start with {TAGLINE!r}")
        if not " ".join(home.description.split()).startswith(TAGLINE):
            errors.append(f"index.html: the meta description does not start with {TAGLINE!r}")

    for e in errors:
        print("ERROR: " + e)
    if errors:
        return 1
    print(f"site check ok ({len(pages)} pages, {len(sizes)} files)")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: check-site.py BUILD_DIR")
    sys.exit(main(sys.argv[1]))
