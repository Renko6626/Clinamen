#!/usr/bin/env python3
"""Build model-independent, fixed-player bullet scenes (pixels, pixels/frame)."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

PRESETS = ("approach", "recede", "competition", "removed", "empty")


def make_scene(preset="approach", frames=61, player=(0.0, 360.0), bullets=None,
               fps=60.0, hit_radius=2.0, focus=False) -> dict:
    if frames < 1 or fps <= 0 or hit_radius < 0:
        raise ValueError("frames/fps must be positive; hit radius must be nonnegative")
    px, py = player
    if bullets is None:
        threat = ("threat", px, py - 230, 0, 3, 4)
        passing = ("passing", px + 80, py - 230, 0, 3, 4)
        if preset == "recede":
            threat = ("threat", px, py - 230 + 3 * (frames - 1), 0, -3, 4)
        bullets = {"approach": [threat], "recede": [threat],
                   "competition": [threat, passing], "removed": [passing], "empty": []}[preset]
    ids = [b[0] for b in bullets]
    if len(set(ids)) != len(ids) or any(not i or i.startswith("@") for i in ids):
        raise ValueError("bullet IDs must be unique, nonempty, and must not start with @")
    if any(b[5] < 0 for b in bullets):
        raise ValueError("bullet radius must be nonnegative")
    return {
        "version": 1, "name": preset,
        "fps": fps, "mode": "fixed_player", "units": "px, px/frame; y down",
        "player": {"x": px, "y": py, "hit_radius": hit_radius,
                   "speed": 2.0 if focus else 4.5, "focus": focus,
                   "prev_action": int(focus), "dir_held": 100, "slow_held": 100},
        "frames": [{"frame": t, "bullets": [
            {"id": bid, "x": x + vx * t, "y": y + vy * t,
             "vx": vx, "vy": vy, "radius": radius}
            for bid, x, y, vx, vy, radius in bullets]} for t in range(frames)],
    }


def preview(scene: dict, path: Path, show=False):
    import matplotlib
    if not show:
        matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from matplotlib.patches import Circle

    fig, ax = plt.subplots(figsize=(6, 7))
    p = scene["player"]
    ax.add_patch(Circle((p["x"], p["y"]), p["hit_radius"], color="black"))
    ax.scatter([p["x"]], [p["y"]], marker="+", c="black", s=100, label="Fixed player")
    ids = dict.fromkeys(b["id"] for f in scene["frames"] for b in f["bullets"])
    for bid in ids:
        rows = [b for f in scene["frames"] for b in f["bullets"] if b["id"] == bid]
        ax.plot([b["x"] for b in rows], [b["y"] for b in rows], label=bid)
        first, last = rows[0], rows[-1]
        ax.scatter(first["x"], first["y"], marker="o", facecolors="none", edgecolors="black")
        ax.annotate("", (last["x"], last["y"]), (first["x"], first["y"]),
                    arrowprops={"arrowstyle": "->", "color": "gray"})
    ax.set(xlim=(-192, 192), ylim=(448, 0), aspect="equal", xlabel="x (px)", ylabel="y (px)",
           title=f"{scene['name']} | fixed player, {len(scene['frames'])} frames")
    ax.legend(loc="upper left")
    ax.grid(alpha=.15)
    fig.tight_layout()
    fig.savefig(path, dpi=140)
    if show:
        plt.show()
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--preset", choices=PRESETS, default="approach")
    ap.add_argument("--frames", type=int, default=61)
    ap.add_argument("--fps", type=float, default=60)
    ap.add_argument("--player", type=float, nargs=2, default=(0, 360), metavar=("X", "Y"))
    ap.add_argument("--hit-radius", type=float, default=2)
    ap.add_argument("--focus", action="store_true")
    ap.add_argument("--bullet", nargs=6, action="append", metavar=("ID", "X", "Y", "VX", "VY", "R"),
                    help="repeat for custom bullets; replaces preset bullets")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--show", action="store_true", help="also open the preview in a local plotting window")
    a = ap.parse_args()
    bullets = [(b[0], *map(float, b[1:])) for b in a.bullet] if a.bullet else None
    scene = make_scene(a.preset, a.frames, a.player, bullets, a.fps, a.hit_radius, a.focus)
    if bullets is not None:
        scene["name"] = "custom"
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(json.dumps(scene, indent=2, allow_nan=False) + "\n")
    preview(scene, a.out.with_suffix(".png"), a.show)
    print(a.out)


if __name__ == "__main__":
    main()
