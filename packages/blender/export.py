import os
from contextlib import ExitStack
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import bpy
from bpy_extras.io_utils import ExportHelper


DEVICE = "/dev/dri/by-path/pci-0000:03:00.0-render"
QUALITY = {"PERC_LOSSLESS": 12, "HIGH": 18, "MEDIUM": 23, "LOW": 28, "VERYLOW": 33, "LOWEST": 38}
active = None


@bpy.app.handlers.persistent
def defaults(filepath):
    if filepath or bpy.app.background or os.getenv("BLENDER_NIX_GPU") == "0":
        return
    render = bpy.context.scene.render
    image = render.image_settings
    if render.filepath == "/tmp/" and image.media_type == "IMAGE" and image.file_format == "PNG":
        image.media_type = "VIDEO"
        image.file_format = "FFMPEG"
        render.ffmpeg.format = "MPEG4"
        render.ffmpeg.codec = "H264"
        render.ffmpeg.constant_rate_factor = "HIGH"
        render.ffmpeg.audio_codec = "AAC"


def supported(scene):
    r = scene.render
    f = r.ffmpeg
    image = r.image_settings
    return (
        os.getenv("BLENDER_NIX_GPU") != "0" and os.access(DEVICE, os.R_OK | os.W_OK)
        and image.media_type == "VIDEO" and image.file_format == "FFMPEG"
        and f.format == "MPEG4" and f.codec == "H264"
        and f.constant_rate_factor in QUALITY and not f.use_lossless_output
        and not f.use_autosplit and not f.use_max_b_frames
        and (f.audio_codec == "NONE" or (f.audio_codec == "AAC" and f.audio_channels == "STEREO" and f.audio_volume == 1))
        and image.color_depth == "8" and image.color_mode == "RGB"
        and scene.display_settings.display_device == "sRGB" and image.color_management == "FOLLOW_SCENE"
        and scene.frame_step == 1 and not scene.use_preview_range and not r.use_multiview
        and r.pixel_aspect_x == r.pixel_aspect_y and r.use_file_extension
        and not scene.library and not r.use_border
    )


class RadeonJob:
    def __init__(self, scene, output):
        self.scene = scene
        self.output = output
        self.stack = ExitStack()
        self.expected = scene.frame_end - scene.frame_start + 1
        self.count = 0
        self.error = None
        self.complete = False
        self.cancelled = False

    def start(self, audio, quality, interactive):
        global active
        scene = self.scene
        r = scene.render
        self.output.parent.mkdir(parents=True, exist_ok=True)
        folder = self.folder = Path(self.stack.enter_context(TemporaryDirectory(dir=self.output.parent)))
        command = [
            "@ffmpeg@", "-nostdin", "-loglevel", "error", "-vaapi_device", DEVICE,
            "-f", "image2pipe", "-framerate", str(r.fps / r.fps_base), "-c:v", "bmp", "-i", "pipe:0",
        ]
        if audio:
            wave = folder / "sound.wav"
            result = bpy.ops.sound.mixdown(filepath=str(wave), container="WAV", codec="PCM", format="S16",
                                           mixrate=r.ffmpeg.audio_mixrate, channels="STEREO")
            if "FINISHED" not in result:
                raise RuntimeError("Audio mixdown failed")
            command += ["-i", str(wave), "-c:a", "aac", "-b:a", f"{r.ffmpeg.audio_bitrate}k"]
        command += [
            "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2,format=bgr0,hwupload,scale_vaapi=format=nv12:out_color_matrix=bt709",
            "-colorspace", "bt709", "-c:v", "h264_vaapi", "-qp", str(quality),
            "-g", str(max(1, r.ffmpeg.gopsize)), "-movflags", "+faststart", str(folder / "export.mp4"),
        ]
        self.temp = scene.copy()
        self.stack.callback(bpy.data.scenes.remove, self.temp)
        target = self.temp.render
        target.image_settings.media_type = "IMAGE"
        target.image_settings.file_format = "BMP"
        target.image_settings.color_mode = "RGB"
        target.filepath = str(folder / "frame_########")
        target.use_file_extension = True
        target.use_placeholder = False
        target.use_overwrite = True
        target.use_persistent_data = True
        env = os.environ.copy()
        env.pop("LD_LIBRARY_PATH", None)
        self.log = self.stack.enter_context((folder / "encoder.log").open("w+"))
        self.encoder = self.stack.enter_context(subprocess.Popen(
            command, stdin=subprocess.PIPE, stderr=self.log, env=env
        ))
        handlers = bpy.app.handlers
        for callbacks, fn in ((handlers.render_write, self.write), (handlers.render_complete, self.done),
                              (handlers.render_cancel, self.cancel)):
            callbacks.append(fn)
            self.stack.callback(callbacks.remove, fn)
        active = self
        mode = "INVOKE_DEFAULT" if interactive else "EXEC_DEFAULT"
        result = bpy.ops.render.render(mode, animation=True, scene=self.temp.name, use_viewport=interactive)
        if "RUNNING_MODAL" in result:
            bpy.app.timers.register(self.poll, first_interval=0.1)
            return {"FINISHED"}
        if "FINISHED" not in result:
            self.cancelled = True
        return self.finish()

    def write(self, current, depsgraph=None):
        if current != self.temp:
            return
        try:
            path = Path(current.render.frame_path(frame=current.frame_current))
            if path.parent != self.folder or not path.name.startswith("frame_"):
                raise OSError("Unexpected render path")
            if not self.error:
                self.encoder.stdin.write(path.read_bytes())
            path.unlink()
            self.count += 1
        except OSError as error:
            self.error = error

    def done(self, scene, depsgraph=None):
        self.complete = True

    def cancel(self, scene, depsgraph=None):
        self.cancelled = True

    def poll(self):
        if bpy.app.is_job_running("RENDER"):
            return 0.1
        try:
            self.finish()
        except (RuntimeError, OSError) as error:
            message = str(error)
            print("Radeon export failed:", message)
            bpy.context.window_manager.popup_menu(
                lambda menu, context: menu.layout.label(text=message[:180]), title="Radeon export failed", icon="ERROR"
            )

    def close(self):
        global active
        active = None
        self.stack.close()

    def finish(self):
        try:
            self.encoder.stdin.close()
            status = self.encoder.wait()
            if self.cancelled:
                return {"CANCELLED"}
            if status or self.error:
                self.log.seek(0)
                raise RuntimeError(self.log.read()[-600:] or str(self.error))
            if not self.complete or self.count != self.expected:
                raise RuntimeError(f"Received {self.count} of {self.expected} frames")
            os.replace(self.folder / "export.mp4", self.output)
            print(f"Radeon H.264 VA-API exported {self.count} frames to {self.output}", flush=True)
            return {"FINISHED"}
        finally:
            self.close()


def run(operator, scene, output, audio, quality, interactive):
    if active or bpy.app.is_job_running("RENDER"):
        operator.report({"ERROR"}, "A render is already running")
        return {"CANCELLED"}
    job = RadeonJob(scene, output)
    try:
        return job.start(audio, quality, interactive)
    except Exception as error:
        job.close()
        operator.report({"ERROR"}, str(error))
        return {"CANCELLED"}


class RENDER_OT_radeon_animation(bpy.types.Operator):
    bl_idname = "render.radeon_animation"
    bl_label = "Render Animation"
    bl_description = "Use Radeon hardware encoding for compatible H.264 MP4 output, otherwise use Blender"

    def invoke(self, context, event):
        return self.render(context, True)

    def execute(self, context):
        return self.render(context, False)

    def render(self, context, interactive):
        scene = context.scene
        r = scene.render
        if not supported(scene):
            mode = "INVOKE_DEFAULT" if interactive else "EXEC_DEFAULT"
            result = bpy.ops.render.render(mode, animation=True, use_viewport=interactive)
            return {"CANCELLED"} if "CANCELLED" in result else {"FINISHED"}
        output = Path(r.frame_path(frame=scene.frame_start)).absolute()
        if output.exists() and not r.use_overwrite:
            self.report({"WARNING"}, "Output exists and Overwrite is disabled")
            return {"CANCELLED"}
        return run(self, scene, output, r.ffmpeg.audio_codec == "AAC", QUALITY[r.ffmpeg.constant_rate_factor], interactive)


class RENDER_OT_radeon_mp4(bpy.types.Operator, ExportHelper):
    bl_idname = "render.radeon_mp4"
    bl_label = "Export Radeon MP4"
    bl_description = "Render the full frame range to SDR H.264 with the Radeon hardware encoder"
    filename_ext = ".mp4"
    filter_glob: bpy.props.StringProperty(default="*.mp4", options={"HIDDEN"})
    audio: bpy.props.BoolProperty(name="Include Audio", default=True)

    def execute(self, context):
        scene = context.scene
        if scene.frame_step != 1 or scene.render.use_multiview or scene.use_preview_range:
            self.report({"ERROR"}, "Use a single view, frame step 1 and the full timeline")
            return {"CANCELLED"}
        output = Path(bpy.path.abspath(self.filepath)).absolute()
        if output.suffix.lower() != ".mp4":
            self.report({"ERROR"}, "Choose an MP4 output path")
            return {"CANCELLED"}
        return run(self, scene, output, self.audio, 18, not bpy.app.background)


def menu(self, context):
    self.layout.operator("render.radeon_mp4", text="Render Animation to Radeon MP4…", icon="RENDER_ANIMATION")
    props = self.layout.operator("render.render", text="Render Animation with Blender Encoder")
    props.animation = True
    props.use_viewport = True


def register():
    bpy.utils.register_class(RENDER_OT_radeon_animation)
    bpy.utils.register_class(RENDER_OT_radeon_mp4)
    bpy.types.TOPBAR_MT_render.append(menu)
    bpy.app.handlers.load_post.append(defaults)


def unregister():
    bpy.app.handlers.load_post.remove(defaults)
    bpy.types.TOPBAR_MT_render.remove(menu)
    bpy.utils.unregister_class(RENDER_OT_radeon_mp4)
    bpy.utils.unregister_class(RENDER_OT_radeon_animation)
