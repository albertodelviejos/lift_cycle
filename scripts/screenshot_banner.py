#!/usr/bin/env python3
"""Composes the README banners from the captures in docs/screenshots.

Run `make screenshots` instead of calling this directly: it first renders the
captures with test/screenshots_test.dart. Needs Pillow (`pip install pillow`).
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

SHOTS = Path(__file__).resolve().parent.parent / 'docs' / 'screenshots'
SCREENS = ['home', 'workout', 'progress', 'nutrition']
PHONE_WIDTH = 380
GAP = 44
MARGIN = 64
LIFT = 36  # the middle phones sit higher than the outer ones
BACKGROUNDS = {
    '': ((0xE9, 0xF0, 0xDC), (0xF7, 0xF8, 0xF2)),
    '-dark': ((0x0B, 0x10, 0x0D), (0x1B, 0x26, 0x1D)),
}


def phone(screen: Image.Image) -> Image.Image:
    """The capture inside a rounded bezel with a camera island."""
    scale = PHONE_WIDTH / screen.width
    inner = screen.resize(
        (PHONE_WIDTH, round(screen.height * scale)), Image.LANCZOS)
    bezel = 12
    radius = round(47 * 2 * scale)
    w, h = inner.width + 2 * bezel, inner.height + 2 * bezel
    frame = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(frame)
    draw.rounded_rectangle((0, 0, w - 1, h - 1), radius + bezel,
                           fill=(0x1A, 0x1C, 0x1B, 255))
    mask = Image.new('L', inner.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, inner.width - 1, inner.height - 1), radius, fill=255)
    frame.paste(inner, (bezel, bezel), mask)
    island_w, island_h = round(inner.width * 0.3), round(inner.width * 0.085)
    top = bezel + round(inner.width * 0.03)
    draw.rounded_rectangle(
        ((w - island_w) // 2, top, (w + island_w) // 2, top + island_h),
        island_h // 2, fill=(0, 0, 0, 255))
    return frame


def banner(suffix: str) -> Image.Image:
    phones = [phone(Image.open(SHOTS / f'{name}{suffix}.png').convert('RGB'))
              for name in SCREENS]
    pw, ph = phones[0].size
    width = MARGIN * 2 + pw * len(phones) + GAP * (len(phones) - 1)
    height = MARGIN * 2 + ph + LIFT
    top, bottom = BACKGROUNDS[suffix]
    gradient = Image.linear_gradient('L').resize((width, height))
    canvas = Image.composite(Image.new('RGB', (width, height), bottom),
                             Image.new('RGB', (width, height), top), gradient)
    for i, image in enumerate(phones):
        x = MARGIN + i * (pw + GAP)
        y = MARGIN + (0 if i in (1, 2) else LIFT)
        shadow = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            (x + 6, y + 18, x + pw - 6, y + ph + 10), 60,
            fill=(0, 0, 0, 110 if suffix else 60))
        canvas.paste(shadow.filter(ImageFilter.GaussianBlur(22)), (0, 0),
                     shadow.filter(ImageFilter.GaussianBlur(22)))
        canvas.paste(image, (x, y), image)
    return canvas


def main() -> None:
    for suffix in BACKGROUNDS:
        banner(suffix).save(SHOTS / f'banner{suffix}.png', optimize=True)
    for path in SHOTS.glob('*.png'):
        if not path.stem.startswith('banner'):
            Image.open(path).save(path, optimize=True)


if __name__ == '__main__':
    main()
