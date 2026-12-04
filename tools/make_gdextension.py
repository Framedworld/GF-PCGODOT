#!/usr/bin/env python3
"""Write pcgodot.gdextension for the native libraries found in a bin folder.

    python3 tools/make_gdextension.py [bin_dir]

The repository does not commit the .gdextension file or any library: without
them the addon runs on its GDScript fallback. Building with `scons` (or the
release workflow) puts libraries in bin/ and calls this script, which lists
exactly the libraries that are there, so Godot never looks for a file that is
missing. A platform with no library gets no entry and uses the fallback; Godot
then prints one "No GDExtension library found" error per start, which is
harmless (see the addon README).

Keys follow Godot's feature tags. When a platform/architecture has both a
debug and a release build, each gets its own key (`linux.debug.x86_64`,
`linux.release.x86_64`). When it has only one of them, the key leaves the
build out (`linux.x86_64`), so the same library also serves the other kind of
export instead of failing it. Web builds get the `threads` tag unless they
were built with `threads=no` (the `.nothreads` file), so an export with thread
support picks the threaded library and one without it the other.
"""
import os
import sys

ADDON_BIN = "demo/addons/pcgodot/bin"
RES_BIN = "res://addons/pcgodot/bin"
EXTENSIONS = (".so", ".dll", ".dylib", ".wasm")
# The oldest Godot the addon supports (the docked editor needs 4.6).
COMPATIBILITY_MINIMUM = "4.6"


def parse_library(file_name):
    """libpcgodot.<platform>.<target>[.dev][.double].<arch>[.nothreads].<ext>

    Returns (variant, build): `variant` is the tuple of feature tags other
    than debug/release, `build` is "debug" or "release". None for other files.
    """
    parts = file_name.split(".")
    if len(parts) < 5 or parts[0] != "libpcgodot":
        return None
    platform, target = parts[1], parts[2]
    build = "release" if target == "template_release" else "debug"
    tags = parts[3:-1]
    if "simulator" in tags:
        # iOS simulator builds are not exported; Godot has no tag for them.
        return None
    variant = [platform]
    if "double" in tags:
        variant.append("double")
    archs = [t for t in tags if t not in ("dev", "double", "nothreads")]
    if archs and archs[0] != "universal":
        variant.append(archs[0])
    if platform == "web" and "nothreads" not in tags:
        variant.append("threads")
    return tuple(variant), build


def library_entries(file_names):
    """gdextension key -> file name for the loadable libraries in `file_names`."""
    builds = {}
    for name in sorted(file_names):
        if not name.endswith(EXTENSIONS):
            continue
        parsed = parse_library(name)
        if parsed is None:
            continue
        variant, build = parsed
        # An editor build and a template_debug build share a key; keep the first.
        builds.setdefault(variant, {}).setdefault(build, name)
    entries = {}
    for variant, by_build in builds.items():
        platform, rest = variant[0], list(variant[1:])
        if len(by_build) == 1:
            ((_build, name),) = by_build.items()
            entries[".".join([platform] + rest)] = name
        else:
            for build, name in by_build.items():
                entries[".".join([platform, build] + rest)] = name
    return entries


def main():
    bin_dir = sys.argv[1] if len(sys.argv) > 1 else ADDON_BIN
    entries = library_entries(os.listdir(bin_dir))
    lines = [
        "[configuration]",
        'entry_symbol = "pcgodot_library_init"',
        'compatibility_minimum = "%s"' % COMPATIBILITY_MINIMUM,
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
