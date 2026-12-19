"""Optional Mac integration test using only generated clips and an independent decoder."""
import array
import cmath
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


def magnitude(movie, hz, start):
    raw = ffmpeg("-i", movie, "-map", "0:a", "-af", "aresample=async=1:first_pts=0",
                 "-ac", "1", "-ar", "16000", "-f", "s16le", "-")
    samples = array.array("h", raw)[int(start*16000):int(start*16000)+4000]
    if not samples:
        return 0
    return 2 * abs(sum(v*cmath.exp(-2j*math.pi*hz*i/16000) for i,v in enumerate(samples))) / 4000


def timeline(tool, source, music, name, original=True, long=False, captions=True, delayed=False):
    out = source.with_name(name + "-cut.mp4")
    files = [source] + ([music] if music else [])
    before = [hashlib.sha256(p.read_bytes()).digest() for p in files]
    run(tool, source, out, music or "none", "mix" if captions else "plain")
    assert before == [hashlib.sha256(p.read_bytes()).digest() for p in files]
    info = streams(out)
    vid, = [s for s in info if s["codec_type"] == "video"]
    assert abs(float(vid["duration"]) - 2) < 0.05
    frames = ffmpeg("-i", out, "-map", "0:v", "-vf", "scale=320:180", "-fps_mode", "passthrough",
                    "-pix_fmt", "gray", "-f", "rawvideo", "-")
    stride = 320 * 180
    counts = [sum(v > 190 for v in frames[i:i+stride]) for i in range(0,len(frames),stride)]
    visible = [i for i,v in enumerate(counts) if v > 5]
    expected = [6,7,8] + list(range(15,45)) if captions else []
    assert len(counts) == 60 and visible == expected, (name,len(counts),visible,counts)
    if captions:
        assert counts[7] < counts[35] / 2
    tones = []
    for when in [0.1,1.3]:
        base = magnitude(out,440,when)
        added = magnitude(out,880,when)
        tones.append((round(base),round(added)))
        assert magnitude(out,730,when) < 100
        if original and (not delayed or when > 1):
            assert 0.8 < base / magnitude(source,440,1.8) < 1.2, (name,tones)
        else:
            assert base < 120, (name,tones)
        if music and (long or when < 1):
            assert 0.19 < added / magnitude(music,880,0.1) < 0.31, (name,tones)
        else:
            assert added < 80, (name,tones)
    print(name,"60 frames, early and late tone levels",tones)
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
    short = folder / "short.wav"
    long = folder / "long.m4a"
    delayed = folder / "delayed.mp4"
    ffmpeg("-f","lavfi","-i","sine=frequency=880:duration=0.7",short)
    ffmpeg("-f","lavfi","-i","sine=frequency=880:duration=4",long)
    ffmpeg("-i",silent,"-itsoffset","1.25","-i",landscape,"-map","0:v","-map","1:a","-t","3","-c","copy",delayed)
    timeline(tool,landscape,short,"short")
    timeline(tool,portrait,long,"portrait",long=True)
    timeline(tool,silent,long,"music-only",original=False,long=True,captions=False)
    timeline(tool,delayed,short,"delayed",delayed=True)
    timeline(tool,landscape,None,"trim-only",captions=False)
    print("Video timing, dimensions, sound, silence and unchanged originals passed")
