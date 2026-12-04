"""Inspect native 480-point QA captures and export the two replay clips (Pillow, ffmpeg)."""
import argparse
import csv
import json
import shutil
import statistics
import subprocess
from pathlib import Path

from PIL import Image, ImageStat


def verify(folder, destination, theme, require_key_window=False):
    with (folder / "frames.csv").open() as source:
        rows = list(csv.DictReader(source))
    if require_key_window:
        reading = [row for row in rows if row["phase"] in ("stream", "done")]
        if not reading or any(row["key"] != "1" for row in reading):
            raise ValueError(f"{theme}: the panel must own keyboard focus while the translation is visible")
    paths = [folder / f"{i:04d}.png" for i in range(len(rows))]
    assert len(rows) > 40 and all(path.is_file() for path in paths)
    shade = 239 if theme == "light" else 41

    def composite(path):
        with Image.open(path) as frame:
            backing = Image.new("RGBA", frame.size, (shade, shade, shade, 255))
            return Image.alpha_composite(backing, frame).convert("RGB")

    # The first four glyphs occupy this fixed region at the standard panel width.
    glyphs = (27, 125, 92, 146)
    card = (228, 102, 250, 112)
    reference = composite(paths[-1])
    assert reference.width == 480
    reference_ink = reference.crop(glyphs).convert("L").tobytes()
    mask = [i for i, v in enumerate(reference_ink) if (v < 130 if theme == "light" else v > 160)]
    assert len(mask) >= 100
    reference_color = ImageStat.Stat(reference.crop(card)).mean
    times = [float(row["time"]) for row in rows]
    intervals = [b - a for a, b in zip(times, times[1:])]
    rate = (len(rows) - 1) / (times[-1] - times[0])
    first_visible = None
    cleared = flashes = 0
    last_size = (max(int(float(row["width"])) for row in rows),
                 max(int(float(row["height"])) for row in rows))
    width, height = (n + n % 2 for n in last_size)
    command = ["ffmpeg", "-y", "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
               "-s", f"{width}x{height}", "-r", str(rate), "-i", "pipe:0", "-an", "-c:v", "libx264",
               "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(destination / f"{theme}.mp4")]
    with subprocess.Popen(command, stdin=subprocess.PIPE) as movie:
        for i, path in enumerate(paths):
            frame = composite(path)
            ink = frame.crop(glyphs).convert("L").tobytes()
            visible = sum((ink[j] < 155 if theme == "light" else ink[j] > 140) for j in mask) / len(mask) >= .90
            if first_visible is None and visible:
                first_visible = i
            if first_visible is not None:
                cleared += not visible
                color = ImageStat.Stat(frame.crop(card)).mean
                flashes += max(abs(x - y) for x, y in zip(color,reference_color)) > 12
            canvas = Image.new("RGB", (width, height), (200, 203, 201) if theme == "light" else (24, 25, 25))
            canvas.paste(frame)
            movie.stdin.write(canvas.tobytes())
        movie.stdin.close()
        assert movie.wait() == 0

    done = next(i for i, row in enumerate(rows) if row["phase"] == "done")
    streaming = [i for i, row in enumerate(rows) if row["phase"] == "stream"]
    assert first_visible is not None and first_visible < done
    def geometry(i):
        return tuple(float(rows[i][key]) for key in ("x", "top", "width", "height"))
    changes = [i for i in range(1,len(rows)) if geometry(i) != geometry(i-1)]
    initial = geometry(streaming[0])
    report = {
        "samples": len(rows), "effective_fps": round(rate,2), "maximum_gap_ms": round(max(intervals)*1000,1),
        "median_interval_ms": round(statistics.median(intervals)*1000,1), "first_glyph_sample_s": times[first_visible],
        "complete_sample_s": times[done], "cleared_frames": cleared, "card_color_flashes": flashes,
        "window_hidden_samples": sum(r["visible"] != "1" for r in rows[first_visible:]),
        "key_state_changes": sum(rows[i]["key"] != rows[i-1]["key"] for i in range(first_visible+1,len(rows))),
        "key_at_start": rows[first_visible]["key"] == "1",
        "stream_frame_changes": sum(streaming[0] < i < done for i in changes),
        "maximum_top_or_width_shift_pt": max(abs(geometry(i)[j]-initial[j]) for i in streaming for j in (1,2)),
        "preparation_resizes": sum(i <= streaming[0] for i in changes),
        "completion_resizes": sum(i >= done for i in changes),
    }
    with (folder / "window-events.csv").open() as source:
        events = list(csv.DictReader(source))
    active = [event for event in events if event["phase"] == "stream"]
    report["stream_resize_notifications"] = sum(e["event"] == "resize" for e in active)
    report["stream_move_notifications"] = sum(e["event"] == "move" for e in active)
    report["stream_visibility_losses"] = sum(e["event"] == "visibility" and e["visible"] != "1" for e in active)
    report["stream_key_resignations"] = sum(e["event"] == "resign" for e in active)
    report["visible_text_publications"] = sum(e["event"] == "phase" for e in active)
    lengths = [int(e["chars"]) for e in events if e["event"] == "phase"]
    assert lengths == sorted(lengths) and all(float(b["time"]) >= float(a["time"]) for a,b in zip(events,events[1:]))
    assert not any(report[k] for k in ("stream_resize_notifications","stream_move_notifications",
                                        "stream_visibility_losses","stream_key_resignations")), report
    shutil.copyfile(folder / "window-events.csv", destination / f"{theme}-events.csv")
    assert rate >= 30 and not any(report[k] for k in ("cleared_frames","card_color_flashes","window_hidden_samples",
                                                      "key_state_changes","stream_frame_changes")), report
    assert report["preparation_resizes"] <= 1 and report["completion_resizes"] <= 1
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--require-key-window", action="store_true",
                        help="also verify keyboard focus throughout an unlocked desktop replay")
    args = parser.parse_args()
    source, target = args.source, args.target
    target.mkdir(parents=True,exist_ok=True)
    results = {theme: verify(source/theme, target, theme, args.require_key_window) for theme in ("light", "dark")}
    (target/"visual.json").write_text(json.dumps(results,indent=2)+"\n")
    print(json.dumps(results,ensure_ascii=False))
