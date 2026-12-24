#!/usr/bin/env python3
"""Puts a real 1206 x 2622 capture under one headline on the 1320 x 2868 canvas App Store Connect asks for.

usage: frame_shots.py <out.png> <capture.png> <headline>
The capture is only scaled and its corners rounded: no device frame, no edit of what the app shows.
"""
import sys
from PIL import Image, ImageDraw, ImageFont

W, H, TOP = 1320, 2868, 330
out, src, title = sys.argv[1:4]
canvas = Image.new("RGB", (W, H), (10, 10, 12))
shot = Image.open(src).convert("RGB")
h = H - TOP - 60
w = round(shot.width * h / shot.height)
shot = shot.resize((w, h), Image.LANCZOS)
mask = Image.new("L", (w * 2, h * 2), 0)
ImageDraw.Draw(mask).rounded_rectangle((0, 0, w * 2 - 1, h * 2 - 1), 240, fill=255)
canvas.paste(shot, ((W - w) // 2, TOP), mask.resize((w, h), Image.LANCZOS))
font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", 92)
font.set_variation_by_axes([100, 28, 400, 600])  # width, optical size, grade, weight
ImageDraw.Draw(canvas).text((W / 2, TOP / 2 + 10), title, font=font, fill="white", anchor="mm")
canvas.save(out)
