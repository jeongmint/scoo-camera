#!/usr/bin/env python3
"""Checks that every character picture fills its square about the same, so friends look the same size on the
camera, in the friend box and in the collection.

  python3 scripts/check_character_sizes.py                 # list pictures that fill less than 90% of the square
  python3 scripts/check_character_sizes.py --fit ID SOURCE # make Species-ID from a transparent PNG at 96% fill

Needs Pillow (pip install pillow).
"""
import json
import pathlib
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "ios" / "SCOO" / "Resources" / "Assets.xcassets"
FILL, SIDE, MINIMUM = 0.96, 512, 0.90


def picture(imageset):
    contents = json.loads((imageset / "Contents.json").read_text())
    names = [i["filename"] for i in contents["images"] if i.get("filename")]
    return imageset / names[0]


def fill(path):
    image = Image.open(path).convert("RGBA")
    box = image.split()[3].point(lambda v: 255 if v > 24 else 0).getbbox()
    return max(box[2] - box[0], box[3] - box[1]) / max(image.size) if box else 0


def fit(character, source):
    imageset = ASSETS / f"Species-{character}.imageset"
    art = Image.open(source).convert("RGBA")
    art = art.crop(art.split()[3].point(lambda v: 255 if v > 8 else 0).getbbox())
    scale = FILL * SIDE / max(art.size)
    art = art.resize((round(art.width * scale), round(art.height * scale)), Image.LANCZOS)
    out = Image.new("RGBA", (SIDE, SIDE), (0, 0, 0, 0))
    out.paste(art, ((SIDE - art.width) // 2, (SIDE - art.height) // 2), art)
    out.save(picture(imageset), optimize=True)
    print(f"{imageset.name}: {fill(picture(imageset)):.2f}")


def main():
    if sys.argv[1:2] == ["--fit"] and len(sys.argv) == 4:
        fit(sys.argv[2], sys.argv[3])
        return
    small = []
    for imageset in sorted(ASSETS.glob("*.imageset")):
        if imageset.name.startswith(("Species-", "Companion-")):
            value = fill(picture(imageset))
            if value < MINIMUM:
                small.append(f"{imageset.name[:-9]} {value:.2f}")
    if small:
        print("작게 보이는 그림이 있어요 (--fit 으로 맞추세요):\n  " + "\n  ".join(small))
        sys.exit(1)
    print("모든 캐릭터 그림이 비슷한 크기예요.")


if __name__ == "__main__":
    main()
