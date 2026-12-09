#!/usr/bin/env python3
"""Write the social-preview tags of every page. Run as: python3 -I tools/og-tags.py [ROOT]

For each top-level .html file under ROOT (default: the repository), the script removes every
<meta property="og:..."> and <meta name="twitter:..."> line and writes the full set again right after the
<meta name="description"> line. og:title and twitter:title copy the page's <title>; og:description and
twitter:description copy its description. A page with no <title> or no description is reported and left alone.
tools/check.py checks the same set (OG_TAGS there).
"""
import os
import re
import sys

SITE_URL = "https://dalcyhq.github.io/"
OG_IMAGE = SITE_URL + "media/og.png"
ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

TITLE = re.compile(r"<title>(.*?)</title>", re.S)
DESCRIPTION = re.compile(r'^<meta name="description" content="([^"]*)">\n', re.M)
SOCIAL = re.compile(r'^<meta (?:property="og:|name="twitter:)[^\n]*\n', re.M)

status = 0
for name in sorted(os.listdir(ROOT)):
    path = os.path.join(ROOT, name)
    if not name.endswith(".html") or not os.path.isfile(path):
        continue
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    title, desc = TITLE.search(text), DESCRIPTION.search(text)
    if not title or not desc:
        print(f"{name}: no <title> or no <meta name=\"description\"> line; tags not written", file=sys.stderr)
        status = 1
        continue
    t = " ".join(title.group(1).split()).replace('"', "&quot;")
    d = desc.group(1)
    url = SITE_URL if name == "index.html" else SITE_URL + name
    tags = [
        ("property", "og:type", "website"),
        ("property", "og:site_name", "dalcy"),
        ("property", "og:url", url),
        ("property", "og:title", t),
        ("property", "og:description", d),
        ("property", "og:image", OG_IMAGE),
        ("name", "twitter:card", "summary_large_image"),
        ("name", "twitter:title", t),
        ("name", "twitter:description", d),
        ("name", "twitter:image", OG_IMAGE),
    ]
    block = "".join(f'<meta {k}="{p}" content="{v}">\n' for k, p, v in tags)
    text = SOCIAL.sub("", text)
    desc = DESCRIPTION.search(text)
    assert desc  # the description line is not one of the lines removed above
    text = text[:desc.end()] + block + text[desc.end():]
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)
sys.exit(status)
