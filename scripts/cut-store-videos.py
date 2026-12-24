#!/usr/bin/env python3
"""Cuts the App Store previews from the raw scenes of record-store-videos.sh.

Format (App Store Connect): H.264 High 4.0, 30 fps, 10–12 Mbit/s, stereo AAC with
256 kbit/s, 15–30 s, 886×1920 (iPhone) and 1200×1600 (iPad 13").

needs ffmpeg and Pillow
usage: cut-store-videos.py RAW_DIR OUT_DIR [--font-dir DIR] [--only iphone-de-1 ...]
"""
import argparse, json, os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZES = {"iphone": (886, 1920), "ipad": (1200, 1600)}
LANGUAGES = ["de", "en", "fr"]
# scenes with text of the app; the app has no French, the store shows English there
LOCALIZED = {"learningMode", "effectsMenu"}
FADE = 0.4

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("raw")
parser.add_argument("out")
parser.add_argument("--font-dir", default=os.path.join(ROOT, "scripts", "fonts"))
parser.add_argument("--only", nargs="*")
args = parser.parse_args()
plan = json.load(open(os.path.join(ROOT, "scripts", "store-videos.json"), encoding="utf-8"))


def font(name, size):
    return ImageFont.truetype(os.path.join(args.font_dir, name + ".otf"), size)


def caption(path, size, title, subtitle, top=0.062, strength=0.8, solid=0):
    """Title and subtitle on a soft shadow at the top, clear of the sun and the dock.

    top: height of the title, below a panel of the app. strength: of the shadow, 0 for none.
    solid: opaque down to this height, hides the header of a sheet (all but strength: share of the height)."""
    w, h = size
    shade_height = int(h * 0.27)
    shade = Image.new("L", (1, shade_height))
    for y in range(shade_height):
        t = y / shade_height
        alpha = strength * (1 - t * t * (3 - 2 * t))
        if solid:
            alpha = min(1, max(0, 1 - (y / h - solid) / 0.03))
        shade.putpixel((0, y), int(255 * alpha))
    image = Image.new("RGBA", size, (0, 0, 0, 0))
    black = Image.new("RGBA", (w, shade_height), (0, 0, 0, 255))
    black.putalpha(shade.resize((w, shade_height)))
    image.paste(black, (0, 0))
    draw = ImageDraw.Draw(image)

    limit = w * 0.88
    title_size = int(w * (0.088 if h > 1.8 * w else 0.066))
    while font("InterDisplay-Bold", title_size).getlength(title) > limit:
        title_size -= 1
    sub_font = font("Inter-Medium", int(title_size * 0.47) if title_size > w * 0.06 else int(w * 0.034))
    lines, line = [], ""
    for word in subtitle.split():
        candidate = (line + " " + word).strip()
        if sub_font.getlength(candidate) > limit and line:
            lines.append(line)
            line = word
        else:
            line = candidate
    lines.append(line)

    y = int(h * top)
    draw.text((w / 2, y), title, font=font("InterDisplay-Bold", title_size), fill="white", anchor="ma")
    y += int(title_size * 1.38)
    for line in lines:
        draw.text((w / 2, y), line, font=sub_font, fill=(255, 214, 150, 255), anchor="ma")
        y += int(sub_font.size * 1.35)
    image.save(path)


def cut(kind, language, number, video, folder):
    w, h = SIZES[kind]
    inputs, filters = [], []
    clips = video["clips"]
    offset = 0.0
    for i, clip in enumerate(clips):
        scene = clip["scene"]
        source = "en" if scene in LOCALIZED and language != "de" else "de"
        take = clip.get(f"{kind}-{source}", clip[kind])
        speed = clip.get(f"speed-{kind}", clip.get("speed", 1))
        length = clip["length"] + (FADE if i < len(clips) - 1 else 0)
        inputs += ["-ss", str(take), "-t", str(length * speed + 0.5),
                   "-i", os.path.join(args.raw, f"{kind}-{source}", scene + ".mp4")]
        png = os.path.join(folder, f"{kind}-{language}-{number}-{i}.png")
        caption(png, (w, h), *clip["text"][language], top=clip.get(f"top-{kind}", 0.062),
                strength=clip.get("shade", 0.8), solid=clip.get(f"solid-{kind}", 0))
        inputs += ["-loop", "1", "-framerate", "30", "-t", str(length), "-i", png]
        filters.append(
            f"[{2*i}:v]setpts=(PTS-STARTPTS)/{speed},fps=30,"
            f"scale={w}:{h}:force_original_aspect_ratio=increase:flags=lanczos,crop={w}:{h},"
            f"tpad=stop_mode=clone:stop_duration=1,trim=duration={length:.3f},setpts=PTS-STARTPTS,setsar=1,format=yuv420p[c{i}]")
        filters.append(
            f"[{2*i+1}:v]format=rgba,fade=in:st=0.15:d=0.35:alpha=1,"
            f"fade=out:st={length-FADE-0.1:.3f}:d=0.35:alpha=1[t{i}]")
        filters.append(f"[c{i}][t{i}]overlay=shortest=1:format=auto,fps=30,settb=1/30,format=yuv420p[v{i}]")
    last = "v0"
    for i in range(1, len(clips)):
        offset += clips[i - 1]["length"]
        filters.append(f"[{last}][v{i}]xfade=transition=fade:duration={FADE}:offset={offset:.3f}[x{i}]")
        last = f"x{i}"
    total = sum(clip["length"] for clip in clips)
    if not 15 <= total <= 30:
        sys.exit(f"video {number}: {total} s, allowed are 15 to 30")
    filters.append(f"[{last}]fade=in:d=0.3,fade=out:st={total-0.5:.3f}:d=0.5[v]")
    music = 2 * len(clips)
    inputs += ["-ss", str(video["music"]), "-t", str(total), "-i", os.path.join(ROOT, "Graviton", "gravity.m4a")]
    filters.append(f"[{music}:a]afade=in:d=0.6,afade=out:st={total-1.5:.3f}:d=1.5,aresample=44100[a]")

    out = os.path.join(args.out, f"{kind}-{language}", f"{number}-{video['name']}.mp4")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *inputs, "-filter_complex", ";".join(filters),
         "-map", "[v]", "-map", "[a]", "-t", f"{total:.3f}", "-r", "30",
         "-c:v", "libx264", "-preset", "medium", "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p",
         "-b:v", "11M", "-minrate", "10M", "-maxrate", "12M", "-bufsize", "12M", "-x264-params", "nal-hrd=vbr",
         "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-c:a", "aac", "-b:a", "256k", "-ac", "2", "-movflags", "+faststart", out], check=True)
    print(out, f"{total:.1f} s", flush=True)


with tempfile.TemporaryDirectory() as folder:
    for kind in SIZES:
        for language in LANGUAGES:
            for number, video in enumerate(plan, 1):
                if args.only is None or f"{kind}-{language}-{number}" in args.only:
                    cut(kind, language, number, video, folder)
