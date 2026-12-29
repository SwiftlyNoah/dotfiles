#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow>=11"]
# ///
"""Cut each frame of a panorama into one slice per display, left to right.

    uv run span.py <frames dir> <seam px> <width> [<width> ...]

The panorama was rendered as wide as the displays together plus a seam between each two: the
strip the bezels hide, dropped here, so a ridge or the shoreline carries on across the gap as if
the displays were one window with a frame down the middle. Slice i of every frame goes to
<frames dir>/slice-<i>/, named as the frame is.
"""

import sys
from pathlib import Path

from PIL import Image


def main() -> None:
    frames, seam, widths = Path(sys.argv[1]), int(sys.argv[2]), [int(w) for w in sys.argv[3:]]
    pngs = sorted(frames.glob("[0-9][0-9]-*.png"))
    if not pngs or not widths:
        sys.exit("span.py: no frames, or no widths")
    for i in range(len(widths)):
        (frames / f"slice-{i + 1}").mkdir(exist_ok=True)
    for png in pngs:
        with Image.open(png) as im:
            if im.width != sum(widths) + seam * (len(widths) - 1):
                sys.exit(f"span.py: {png.name} is {im.width} wide, not the displays and seams together")
            x = 0
            for i, w in enumerate(widths):
                im.crop((x, 0, x + w, im.height)).save(frames / f"slice-{i + 1}" / png.name)
                x += w + seam


if __name__ == "__main__":
    main()
