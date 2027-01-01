import json
import os

import addon_utils
import bpy


modules = tuple("bl_ext.system." + name for name in json.loads('@extensions@')) + ("blendermcp", "rigify")


@bpy.app.handlers.persistent
def enable_addons(filepath):
    if os.getenv("BLENDER_NIX_ADDONS", "1") == "0":
        return
    for name in modules:
        if not addon_utils.check(name)[1]:
            addon_utils.enable(name, default_set=True, persistent=True)


def register():
    bpy.app.handlers.load_post.append(enable_addons)


def unregister():
    bpy.app.handlers.load_post.remove(enable_addons)
