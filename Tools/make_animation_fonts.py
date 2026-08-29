#!/usr/bin/env python3
"""
Turns an animated GIF into the set of color fonts that LiveWidget.swift plays back.

The technique is Bryce Bostwick's (https://github.com/brycebostwick/WidgetAnimation),
with the OT-SVG/base64 frame packing from Caden Warren's Motionary
(https://github.com/cifyr/motionary). A widget cannot run a timer of its own, but
`Text(date, style: .timer)` is redrawn by the system every second for free. So the
animation is baked into fonts: the last two digits of the ticking timer are turned
into a single ligature glyph, and that glyph is a picture rather than a number.

One font advances a frame every two seconds, which is far too slow, so the frames
are dealt out across sixteen fonts like cards. Font 0 holds frames 0, 16, 32...,
font 1 holds frames 1, 17, 33..., and so on. Sixteen timers are then stacked on top
of each other and revealed one at a time by a seventeenth "blink" font, which flips
between an opaque square and nothing on every whole second. The result is 8 FPS
over a 30 second loop.

Usage:
    python3 Tools/make_animation_fonts.py path/to/clip.gif

Requires fonttools and Pillow. Writes into Widgets/Fonts by default.
"""

import argparse
import base64
import io
import os
import sys

try:
    from PIL import Image
except ImportError:
    sys.exit("Pillow is required: pip3 install Pillow")

try:
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
    from fontTools.ttLib.tables.S_V_G_ import table_S_V_G_
except ImportError:
    sys.exit("fonttools is required: pip3 install fonttools")

# Measure everything below in font units where one em is deliberately the whole picture
UNITS_PER_EM = 500

# Fit 15 distinct frames per font since each glyph covers two of the 60 second ticks
LANES_PER_FONT = 15

# Stack one timer per frame of a second
FONT_COUNT = 16

# Play all 240 frames over the 30 second loop at 8 FPS
FRAMES_PER_SECOND = 8
TOTAL_FRAMES = FONT_COUNT * LANES_PER_FONT
LOOP_SECONDS = TOTAL_FRAMES / FRAMES_PER_SECOND

DIGIT_NAMES = ["zero", "one", "two", "three", "four",
               "five", "six", "seven", "eight", "nine"]

# Start every font with these glyphs before appending the picture glyphs
BASE_GLYPHS = [".notdef", "space"] + DIGIT_NAMES + ["colon"]


def lane_glyph_name(lane):
    return "l%02d" % lane


def read_gif_frames(path):
    """Flattens a GIF into a list of (RGB image, duration in seconds)."""
    image = Image.open(path)
    if not getattr(image, "is_animated", False):
        return [(image.convert("RGB"), 1.0)]

    frames = []
    for index in range(image.n_frames):
        image.seek(index)

        # Convert through RGBA so Pillow composes each frame over the last
        frames.append((image.convert("RGBA").convert("RGB"),
                       max(image.info.get("duration", 100), 10) / 1000.0))
    return frames


def square_crop(image, pixels):
    """Centre crops to a square and resizes, matching the widget's aspect fill."""
    width, height = image.size
    edge = min(width, height)
    left = (width - edge) // 2
    top = (height - edge) // 2
    cropped = image.crop((left, top, left + edge, top + edge))
    return cropped.resize((pixels, pixels), Image.LANCZOS)


def sample_animation(frames, pixels):
    """Resamples the GIF onto the fixed 240 frame timeline, looping as needed."""
    total_duration = sum(duration for _, duration in frames)
    if total_duration <= 0:
        total_duration = len(frames) / FRAMES_PER_SECOND

    # Precompute the end time of every source frame so lookups are a simple scan
    boundaries = []
    running = 0.0
    for _, duration in frames:
        running += duration
        boundaries.append(running)

    sampled = []
    for index in range(TOTAL_FRAMES):
        target = (index / FRAMES_PER_SECOND) % total_duration
        chosen = len(frames) - 1
        for position, boundary in enumerate(boundaries):
            if target < boundary:
                chosen = position
                break
        sampled.append(square_crop(frames[chosen][0], pixels))
    return sampled


def svg_document(image, glyph_id, quality):
    """Wraps one frame in the OT-SVG document that the glyph will draw."""
    buffer = io.BytesIO()
    image.save(buffer, format="JPEG", quality=quality, optimize=True)
    encoded = base64.b64encode(buffer.getvalue()).decode("ascii")

    # Draw in positive space and lift a full em since the SVG y axis points down
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" '
        'xmlns:xlink="http://www.w3.org/1999/xlink" '
        'width="%d" height="%d" id="glyph%d">'
        '<g transform="translate(0 -%d)">'
        '<image x="0" y="0" width="%d" height="%d" '
        'xlink:href="data:image/jpeg;base64,%s"/>'
        '</g></svg>'
    ) % (UNITS_PER_EM, UNITS_PER_EM, glyph_id, UNITS_PER_EM,
         UNITS_PER_EM, UNITS_PER_EM, encoded)


def blank_glyph():
    return TTGlyphPen(None).glyph()


def square_glyph():
    pen = TTGlyphPen(None)
    pen.moveTo((0, 0))
    pen.lineTo((UNITS_PER_EM, 0))
    pen.lineTo((UNITS_PER_EM, UNITS_PER_EM))
    pen.lineTo((0, UNITS_PER_EM))
    pen.closePath()
    return pen.glyph()


def ligature_feature(target_for_pair):
    """Builds the `liga` feature that folds two digits into one picture glyph."""
    rules = []

    # Stop the leading digit at five since a timer only shows 00 through 59
    for tens in range(6):
        for ones in range(10):
            rules.append("    sub %s %s by %s;" % (
                DIGIT_NAMES[tens], DIGIT_NAMES[ones],
                target_for_pair(tens * 10 + ones)))
    return "feature liga {\n%s\n} liga;\n" % "\n".join(rules)


def build_font(family, extra_glyphs, glyph_outlines, feature_text, svg_docs, path):
    glyph_order = BASE_GLYPHS + extra_glyphs

    builder = FontBuilder(UNITS_PER_EM, isTTF=True)
    builder.setupGlyphOrder(glyph_order)
    builder.setupCharacterMap({
        0x20: "space", 0xA0: "space", 0x3A: "colon",
        **{0x30 + value: name for value, name in enumerate(DIGIT_NAMES)},
    })
    builder.setupGlyf({name: glyph_outlines.get(name, blank_glyph())
                       for name in glyph_order})
    builder.setupHorizontalMetrics({name: (UNITS_PER_EM, 0)
                                    for name in glyph_order})
    builder.setupHorizontalHeader(ascent=UNITS_PER_EM, descent=0, lineGap=100)
    builder.setupNameTable({
        "familyName": family,
        "styleName": "Regular",
        "psName": "%s-Regular" % family,
        "fullName": "%s Regular" % family,
        "version": "1.0",
    })
    builder.setupOS2(sTypoAscender=UNITS_PER_EM, sTypoDescender=0,
                     sTypoLineGap=100, usWinAscent=UNITS_PER_EM, usWinDescent=0)
    builder.setupPost(isFixedPitch=1)

    addOpenTypeFeaturesFromString(builder.font, feature_text)

    if svg_docs:
        table = table_S_V_G_()
        table.docList = []
        for name, document in svg_docs:
            glyph_id = builder.font.getGlyphID(name)
            table.docList.append((document, glyph_id, glyph_id))
        builder.font["SVG "] = table

    builder.save(path)
    return os.path.getsize(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("gif", help="the animated GIF to bake into the fonts")
    parser.add_argument("--output", default="Widgets/Fonts",
                        help="where to write the fonts (default: Widgets/Fonts)")
    parser.add_argument("--prefix", default="AnimFont",
                        help="family name prefix for the frame fonts")
    parser.add_argument("--pixels", type=int, default=420,
                        help="pixel size of each baked frame (default: 420)")
    parser.add_argument("--quality", type=int, default=68,
                        help="JPEG quality for each frame (default: 68)")
    arguments = parser.parse_args()

    os.makedirs(arguments.output, exist_ok=True)

    frames = read_gif_frames(arguments.gif)
    print("read %d frame(s) from %s" % (len(frames), arguments.gif))
    sampled = sample_animation(frames, arguments.pixels)
    print("resampled to %d frames (%.0f FPS over %.0fs)"
          % (len(sampled), FRAMES_PER_SECOND, LOOP_SECONDS))

    lane_names = [lane_glyph_name(lane) for lane in range(LANES_PER_FONT)]
    lane_feature = ligature_feature(
        lambda seconds: lane_glyph_name((seconds // 2) % LANES_PER_FONT))

    total_bytes = 0
    for font_index in range(FONT_COUNT):
        documents = []
        for lane in range(LANES_PER_FONT):
            name = lane_glyph_name(lane)

            # Give each font every sixteenth frame starting from its own index
            frame = sampled[font_index + FONT_COUNT * lane]

            # Advertise the glyph ID the document draws counting on from the base glyphs
            documents.append((name, svg_document(frame, len(BASE_GLYPHS) + lane,
                                                 arguments.quality)))

        family = "%s%d" % (arguments.prefix, font_index)
        path = os.path.join(arguments.output, "%s-Regular.ttf" % family)
        total_bytes += build_font(family, lane_names, {}, lane_feature,
                                  documents, path)
        print("wrote %s" % path)

    # Build the shutter font that reveals one stacked timer at a time
    blink_feature = ligature_feature(
        lambda seconds: "ligaturefull" if seconds % 2 == 0 else "ligatureempty")
    blink_path = os.path.join(arguments.output, "AnimBlink-Regular.ttf")
    total_bytes += build_font("AnimBlink", ["ligatureempty", "ligaturefull"],
                              {"ligaturefull": square_glyph()},
                              blink_feature, [], blink_path)
    print("wrote %s" % blink_path)

    print("%d fonts, %.1f MB total" % (FONT_COUNT + 1, total_bytes / 1024.0 / 1024.0))


if __name__ == "__main__":
    main()
