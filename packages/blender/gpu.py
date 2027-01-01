import os

import bpy


hip = oidn = False


@bpy.app.handlers.persistent
def ensure_gpu(scene, depsgraph=None):
    if scene.library:
        return
    render = scene.render
    if render.compositor_device != "GPU":
        render.compositor_device = "GPU"
    if not hip:
        return
    settings = scene.cycles
    if settings.device != "GPU":
        settings.device = "GPU"
    if oidn:
        if render.compositor_denoise_device != "GPU":
            render.compositor_denoise_device = "GPU"
        if not settings.denoising_use_gpu:
            settings.denoising_use_gpu = True
        if not settings.preview_denoising_use_gpu:
            settings.preview_denoising_use_gpu = True
        if settings.denoiser != "OPENIMAGEDENOISE":
            settings.denoiser = "OPENIMAGEDENOISE"
        if settings.preview_denoiser != "OPENIMAGEDENOISE":
            settings.preview_denoiser = "OPENIMAGEDENOISE"


@bpy.app.handlers.persistent
def before_bake(obj):
    ensure_gpu(bpy.context.scene)


@bpy.app.handlers.persistent
def configure_gpu(filepath):
    global hip, oidn
    hip = oidn = False
    preferences = bpy.context.preferences
    system = preferences.system
    system.use_gpu_subdivision = True
    system.use_rt_shadows = True
    system.use_hardware_video_decoding = True
    system.video_decoding_device = "VULKAN"
    addon = preferences.addons.get("cycles")
    if not addon:
        return
    cycles = addon.preferences
    devices = cycles.get_devices_for_type("HIP")
    if not any(device.type == "HIP" for device in devices):
        return
    hip = True
    cycles.compute_device_type = "HIP"
    cycles.use_hiprt = True
    for device in devices:
        device.use = device.type == "HIP"
    oidn = cycles.has_oidn_gpu_devices()
    for scene in bpy.data.scenes:
        if scene.library:
            continue
        ensure_gpu(scene)
        if not filepath:
            settings = scene.cycles
            scene.render.use_persistent_data = True
            scene.eevee.taa_render_samples = 32
            scene.eevee.taa_samples = 8
            settings.use_adaptive_sampling = True
            settings.adaptive_threshold = 0.02
            settings.samples = 256
            settings.preview_samples = 64
            settings.use_denoising = True
            settings.use_preview_denoising = oidn


handlers = bpy.app.handlers
hooks = (
    (handlers.load_post, configure_gpu),
    (handlers.depsgraph_update_post, ensure_gpu),
    (handlers.frame_change_pre, ensure_gpu),
    (handlers.render_init, ensure_gpu),
    (handlers.object_bake_pre, before_bake),
)


def register():
    if os.getenv("BLENDER_NIX_GPU", "1") != "0":
        for callbacks, handler in hooks:
            callbacks.append(handler)


def unregister():
    for callbacks, handler in hooks:
        if handler in callbacks:
            callbacks.remove(handler)
