#!/usr/bin/env python3
"""
Builds the font that draws AnalogWidget's ticking second hand.

Same trick as make_animation_fonts.py, only the picture is a clock hand rather
than a video frame. A widget cannot run a timer of its own, but the system
redraws `Text(date, style: .timer)` every second for free, and a `liga` rule
folds the timer's two seconds digits into a single glyph. So the font holds
sixty glyphs, one per second, each the hand turned another six degrees, and the
digits themselves are blank so only the hand ever shows.

Usage:
    python3 Tools/make_clock_hand_font.py

Requires fonttools. Writes Widgets/Fonts/ClockHand-Regular.ttf by default.
"""

import argparse
import math
import os
import sys

try:
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
except ImportError:
    sys.exit("fonttools is required: pip3 install fonttools")

# Measure everything below in font units where one em is deliberately the whole clock face
UNITS_PER_EM = 500

# Match the face AnalogWidget draws so the hand can be laid out in the same points it uses
FACE_POINTS = 130.0
UNITS_PER_POINT = UNITS_PER_EM / FACE_POINTS

# Run all the way out to the tick ring and carry a short tail behind the pivot
TIP_POINTS = 62.0
TAIL_POINTS = 15.0

# Taper from the pivot to the tip so the hand stays a hairline against the other two
PIVOT_WIDTH_POINTS = 1.8
TIP_WIDTH_POINTS = 1.3

DIGIT_NAMES = ["zero", "one", "two", "three", "four",
               "five", "six", "seven", "eight", "nine"]

# Start with the glyphs a timer can actually ask for before appending the hands
BASE_GLYPHS = [".notdef", "space"] + DIGIT_NAMES + ["colon"]


def second_glyph_name(second):
    return "s%02d" % second


def blank_glyph():
    return TTGlyphPen(None).glyph()


def hand_corners(second):
    """Turns the hand clockwise from twelve by six degrees per second."""
    angle = math.radians(second * 6)
    sine, cosine = math.sin(angle), math.cos(angle)
    center = UNITS_PER_EM / 2.0

    tip = TIP_POINTS * UNITS_PER_POINT
    tail = -TAIL_POINTS * UNITS_PER_POINT
    at_pivot = PIVOT_WIDTH_POINTS * UNITS_PER_POINT / 2.0
    at_tip = TIP_WIDTH_POINTS * UNITS_PER_POINT / 2.0

    # Wind the outline clockwise up the left side, across the tip, and back down
    corners = [(-at_pivot, tail), (-at_tip, tip), (at_tip, tip), (at_pivot, tail)]

    # Turn every corner about the center of the em, where the widget pins the pivot
    return [(round(center + x * cosine + y * sine),
             round(center - x * sine + y * cosine)) for x, y in corners]


def hand_glyph(corners):
    pen = TTGlyphPen(None)
    for index, point in enumerate(corners):
        pen.moveTo(point) if index == 0 else pen.lineTo(point)
    pen.closePath()
    return pen.glyph()


def ligature_feature():
    """Builds the `liga` feature that folds two digits into one hand."""
    rules = []

    # Stop the leading digit at five since a timer only shows 00 through 59
    for tens in range(6):
        for ones in range(10):
            rules.append("    sub %s %s by %s;" % (
                DIGIT_NAMES[tens], DIGIT_NAMES[ones],
                second_glyph_name(tens * 10 + ones)))
    return "feature liga {\n%s\n} liga;\n" % "\n".join(rules)


def build_font(family, path):
    hands = [second_glyph_name(second) for second in range(60)]
    glyph_order = BASE_GLYPHS + hands

    builder = FontBuilder(UNITS_PER_EM, isTTF=True)
    builder.setupGlyphOrder(glyph_order)
    builder.setupCharacterMap({
        0x20: "space", 0xA0: "space", 0x3A: "colon",
        **{0x30 + value: name for value, name in enumerate(DIGIT_NAMES)},
    })

    # Leave every character blank so a timer that somehow skips the ligature shows nothing
    corners = {second_glyph_name(second): hand_corners(second) for second in range(60)}
    builder.setupGlyf({name: hand_glyph(corners[name]) if name in corners else blank_glyph()
                       for name in glyph_order})

    # Report each hand's own left side bearing or the outline gets shifted flush to the origin
    builder.setupHorizontalMetrics({
        name: (UNITS_PER_EM, min(x for x, _ in corners[name]) if name in corners else 0)
        for name in glyph_order})

    # Leave no line gap so the em box lands exactly on the frame the widget gives it
    builder.setupHorizontalHeader(ascent=UNITS_PER_EM, descent=0, lineGap=0)
    builder.setupNameTable({
        "familyName": family,
        "styleName": "Regular",
        "psName": "%s-Regular" % family,
        "fullName": "%s Regular" % family,
        "version": "1.0",
    })
    builder.setupOS2(sTypoAscender=UNITS_PER_EM, sTypoDescender=0,
                     sTypoLineGap=0, usWinAscent=UNITS_PER_EM, usWinDescent=0)
    builder.setupPost(isFixedPitch=1)

    addOpenTypeFeaturesFromString(builder.font, ligature_feature())
    builder.save(path)
    return os.path.getsize(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--output", default="Widgets/Fonts",
                        help="where to write the font (default: Widgets/Fonts)")
    parser.add_argument("--family", default="ClockHand",
                        help="family name for the font")
    arguments = parser.parse_args()

    os.makedirs(arguments.output, exist_ok=True)
    path = os.path.join(arguments.output, "%s-Regular.ttf" % arguments.family)
    size = build_font(arguments.family, path)
    print("wrote %s (%.1f KB)" % (path, size / 1024.0))


if __name__ == "__main__":
    main()
