"""Optional Mac integration test using only generated clips and an independent decoder."""
import array
import hashlib
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def run(*args):
    return subprocess.check_output(args, cwd=ROOT)


def ffmpeg(*args):
    return run("ffmpeg", "-nostdin", "-loglevel", "error", *args)


def streams(movie):
    return json.loads(run("ffprobe", "-v", "error", "-show_streams", "-of", "json", movie))["streams"]


def white_pixels(movie, instant):
    rgb = ffmpeg("-i", movie, "-ss", str(instant), "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "-")
    assert len(rgb) == 640 * 360 * 3
    return sum(min(r, g, b) > 190 for r, g, b in zip(rgb[0::3], rgb[1::3], rgb[2::3]))


def check_clip(tool, path, portrait=False, silent=False):
    digest = hashlib.sha256(path.read_bytes()).digest()
    out = path.with_name(path.stem + "-captioned.mp4")
    print(run(tool, path, out).decode().strip())
    assert hashlib.sha256(path.read_bytes()).digest() == digest
    info = streams(out)
    video, = [s for s in info if s["codec_type"] == "video"]
    size = int(video["width"]), int(video["height"])
    assert size == ((360, 640) if portrait else (640, 360)), size
    assert abs(float(video["duration"]) - 3) < 0.08
    audio = [s for s in info if s["codec_type"] == "audio"]
    assert len(audio) == (0 if silent else 1)
    if audio:
        pcm = array.array("h", ffmpeg("-i", out, "-map", "0:a", "-ac", "1", "-ar", "16000", "-f", "s16le", "-"))
        assert abs(len(pcm) - 48000) < 1600
        middle = pcm[16000:32000]
        crossings = sum(a < 0 <= b for a, b in zip(middle, middle[1:]))
        assert 435 <= crossings <= 445 and math.sqrt(sum(n*n for n in middle)/len(middle)) > 500
    counts = [white_pixels(out, t) for t in (0.4, 0.5, 1, 1.45, 1.5, 2)]
    print(path.stem, size, "white pixels", counts)
    assert max(counts[0], *counts[-2:]) < 10 and min(counts[1:4]) > 90
    assert not list(out.parent.glob(".Proxa-*"))


with tempfile.TemporaryDirectory(prefix="proxa-movie-") as work:
    folder = Path(work).resolve()
    tool = folder / "video-check"
    run("swiftc", "-parse-as-library", "-module-cache-path", os.path.join(tempfile.gettempdir(), "proxa-modules"),
        *sorted((ROOT / "core").glob("*.swift")), "apps/macos/VideoExporter.swift", "tools/VideoExportCheck.swift", "-o", tool)
    landscape = folder / "landscape.mp4"
    portrait = folder / "portrait.mp4"
    silent = folder / "silent.mp4"
    ffmpeg("-f", "lavfi", "-i", "color=c=0x174a83:s=640x360:r=30:d=3", "-f", "lavfi", "-i",
           "sine=frequency=440:duration=3", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", landscape)
    ffmpeg("-display_rotation", "90", "-i", landscape, "-map", "0", "-c", "copy", portrait)
    ffmpeg("-i", landscape, "-an", "-c:v", "copy", silent)
    mov = folder / "quicktime.mov"
    ffmpeg("-i", landscape, "-c", "copy", mov)
    check_clip(tool, mov)
    check_clip(tool, landscape)
    check_clip(tool, portrait, portrait=True)
    check_clip(tool, silent, silent=True)
    print("Video timing, dimensions, sound, silence and unchanged originals passed")
