#!/usr/bin/env python
# Builds the optional PCGODOT native library (nearest-point and box-overlap
# indexes, sort orders) into the addon's bin/ folder and refreshes
# bin/pcgodot.gdextension so it lists the libraries that are there.
#
#   scons                                   editor/debug build for this machine
#   scons target=template_release           export-template build
#   scons platform=windows arch=x86_64      see godot-cpp for the full option list
import subprocess
import sys

ADDON = "demo/addons/pcgodot"

env = SConscript("godot-cpp/SConstruct")
env.Append(CPPPATH=[ADDON + "/native/src"])

library = env.SharedLibrary(
    target="{}/bin/libpcgodot{}{}".format(ADDON, env["suffix"], env["SHLIBSUFFIX"]),
    source=Glob(ADDON + "/native/src/*.cpp"),
)


def write_gdextension(target, source, env):
    subprocess.check_call([sys.executable, "tools/make_gdextension.py", ADDON + "/bin"])


env.AddPostAction(library, write_gdextension)
Default(library)
