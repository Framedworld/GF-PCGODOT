#!/usr/bin/env python3
"""Assemble the GitHub wiki from wiki/ and docs/, and check every link on the way.

    python3 tools/wiki/build_wiki.py <output folder>

The pages in wiki/ and the guides in docs/ link to each other as files, so they
can be read in the repository. A GitHub wiki has flat page names instead, so
this script copies the guides in under the names in DOC_PAGES and rewrites the
links: pages by name, images and other files by their address in the repository.
It writes nothing and exits with an error when a link or an anchor is broken.
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
REPOSITORY = "Framedworld/GF-PCGODOT"
RAW_URL = "https://raw.githubusercontent.com/%s/main/" % REPOSITORY
FILE_URL = "https://github.com/%s/blob/main/" % REPOSITORY
IMAGES = (".png", ".jpg", ".webp", ".gif", ".svg")

# Guide in docs/ -> its page in the wiki. Links to these files become page links.
DOC_PAGES = {
    "docs/API.md": "Scripting-API",
    "docs/COMING_FROM_UNREAL_PCG.md": "Coming-from-Unreal-PCG",
    "docs/COMPUTE_KERNEL.md": "Compute-Kernel",
    "docs/CUSTOM_NODES.md": "Writing-Your-Own-Nodes",
    "docs/DEPRECATIONS.md": "Upgrade-Notes",
    "docs/DEVELOPMENT.md": "Developing-PCGODOT",
    "docs/MANUAL_EDITOR_CHECK.md": "Manual-Editor-Check",
    "docs/ROADMAP.md": "Known-Gaps",
    "docs/TUTORIALS.md": "Tutorials",
}
# The wiki has its own, fuller node reference.
SAME_PAGE = {"demo/addons/pcgodot/doc/nodes_reference.md": "Node-Reference"}

LINK = re.compile(r"(\]\()([^)\s]+)(\))")
CODE = re.compile(r"(```.*?```|`[^`\n]*`)", re.S)


def anchors(text):
    """The heading anchors GitHub gives a page."""
    found, seen = set(), {}
    for heading in re.findall(r"^#{1,6} +(.+?)\s*$", re.sub(r"```.*?```", "", text, flags=re.S), re.M):
        heading = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading)
        slug = re.sub(r"[^\w\- ]", "", heading.lower()).replace(" ", "-")
        count = seen.get(slug, 0)
        seen[slug] = count + 1
        found.add("%s-%d" % (slug, count) if count else slug)
    return found


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    pages = dict(DOC_PAGES)
    for file in sorted(os.listdir(os.path.join(ROOT, "wiki"))):
        pages["wiki/" + file] = file.removesuffix(".md")
    texts = {}
    for path in pages:
        with open(os.path.join(ROOT, path), encoding="utf-8") as source:
            texts[path] = source.read()
    page_anchors = {pages[path]: anchors(text) for path, text in texts.items()}
    names = {**pages, **SAME_PAGE}
    problems = []

    def rewrite(path, target):
        if re.match(r"\w+:", target):
            return target
        file, _, anchor = target.partition("#")
        full = os.path.normpath(os.path.join(os.path.dirname(path), file)).replace(os.sep, "/") if file else path
        if full in names:
            if anchor and full in pages and anchor not in page_anchors[names[full]]:
                problems.append("%s: no heading for %s" % (path, target))
            page = names[full] if file else ""
            return page + ("#" + anchor if anchor and full not in SAME_PAGE else "")
        if not os.path.exists(os.path.join(ROOT, full)):
            problems.append("%s: no file for %s" % (path, target))
        return (RAW_URL if full.endswith(IMAGES) else FILE_URL) + full + ("#" + anchor if anchor else "")

    output = {}
    for path, text in texts.items():
        parts = CODE.split(text)
        for i in range(0, len(parts), 2):  # the odd parts are code
            parts[i] = LINK.sub(lambda link: link[1] + rewrite(path, link[2]) + link[3], parts[i])
        # The wiki shows the page's name as its title, so the page's own title would repeat it.
        output[pages[path]] = re.sub(r"\A(<!--.*?-->\s*)?# .*\n+", r"\1", "".join(parts))

    if problems:
        sys.exit("Broken links:\n  " + "\n  ".join(problems))
    os.makedirs(sys.argv[1], exist_ok=True)
    for name, text in output.items():
        with open(os.path.join(sys.argv[1], name + ".md"), "w", encoding="utf-8", newline="\n") as file:
            file.write(text)
    print("%d pages written to %s" % (len(output), sys.argv[1]))


if __name__ == "__main__":
    main()
