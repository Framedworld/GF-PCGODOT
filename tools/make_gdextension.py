#!/usr/bin/env python3
"""Write pcgodot.gdextension for the native libraries found in a bin folder.

    python3 tools/make_gdextension.py [bin_dir]

The repository does not commit the .gdextension file or any library: without
them the addon runs on its GDScript fallback. Building with `scons` (or the
release workflow) puts libraries in bin/ and calls this script, which lists
exactly the libraries that are there.
"""
import os
import sys

ADDON_BIN = "demo/addons/pcgodot/bin"
RES_BIN = "res://addons/pcgodot/bin"
EXTENSIONS = (".so", ".dll", ".dylib", ".wasm")


def feature_key(file_name):
    """libpcgodot.<platform>.<target>[.dev][.double].<arch>... -> gdextension key."""
    parts = file_name.split(".")
    if len(parts) < 5 or parts[0] != "libpcgodot":
        return None
    platform, target = parts[1], parts[2]
    build = "release" if target == "template_release" else "debug"
    tags = [p for p in parts[3:-1] if p not in ("dev", "nothreads")]
    key = [platform, build]
    if "double" in tags:
        key.append("double")
        tags.remove("double")
    if tags and tags[0] != "universal":
        key.append(tags[0])
    return ".".join(key)


def main():
    bin_dir = sys.argv[1] if len(sys.argv) > 1 else ADDON_BIN
    entries = {}
    for name in sorted(os.listdir(bin_dir)):
        if name.endswith(EXTENSIONS):
            key = feature_key(name)
            # An editor build and a template_debug build share a key; keep the first.
            if key and key not in entries:
                entries[key] = name
    lines = [
        "[configuration]",
        'entry_symbol = "pcgodot_library_init"',
        'compatibility_minimum = "4.4"',
        "",
        "[libraries]",
    ]
    lines += ['%s = "%s/%s"' % (key, RES_BIN, name) for key, name in sorted(entries.items())]
    path = os.path.join(bin_dir, "pcgodot.gdextension")
    with open(path, "w", newline="\n") as handle:
        handle.write("\n".join(lines) + "\n")
    print("wrote %s (%d libraries)" % (path, len(entries)))


if __name__ == "__main__":
    main()
