# /// script
# dependencies = ["fonttools==4.59.0", "skia-pathops==0.8.0.post2"]
# ///
"""Makes `apps/mac/icons.ttf`, the Mac app's icons, from `icons/line` and `apps/mac/icons`.

Run `uv run scripts/icon-font.py` after changing one. It prints the code point of each,
which `look.blood` names.
"""

import re
import xml.etree.ElementTree as ET
from pathlib import Path

import pathops
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.svgLib.path import parse_path
from fontTools.svgLib.path.shapes import PathBuilder

EM = 1000
FIRST = 0xF100

root = Path(__file__).resolve().parent.parent


def shapes(node, stroke, fill, width=1.0, dx=0.0, dy=0.0):
    """Every shape in the file as path data, with how wide it is stroked, or 0, whether it is filled, and how far it is moved."""
    stroke, fill = node.get("stroke", stroke), node.get("fill", fill)
    width = float(node.get("stroke-width", width))
    if moved := re.fullmatch(r"translate\(([\d.-]+) ([\d.-]+)\)", node.get("transform", "")):
        dx, dy = dx + float(moved[1]), dy + float(moved[2])
    tag = node.tag.split("}")[-1]
    if tag in ("svg", "g"):
        for child in node:
            yield from shapes(child, stroke, fill, width, dx, dy)
        return
    builder = PathBuilder()
    builder.add_path_from_element(node)
    for data in builder.paths:
        yield data, 0 if stroke in (None, "none") else width, fill not in (None, "none"), dx, dy


def outline(file):
    svg = ET.parse(file).getroot()
    x, y, w, _ = map(float, svg.get("viewBox").split())
    assert x == y == 0, f"{file}: the viewBox has to start at 0 0"
    whole = pathops.Path()
    for data, stroke, is_filled, dx, dy in shapes(svg, None, None):
        path = pathops.Path()
        parse_path(data, TransformPen(path.getPen(), (1, 0, 0, 1, dx, dy)))
        if stroke:
            line = pathops.Path(path)
            line.stroke(stroke, pathops.LineCap.ROUND_CAP, pathops.LineJoin.ROUND_JOIN, 4)
            line.convertConicsToQuads(0.01)
            line.simplify(fix_winding=True)
            whole = pathops.op(whole, line, pathops.PathOp.UNION)
        if is_filled:
            path.simplify(fix_winding=True)
            whole = pathops.op(whole, path, pathops.PathOp.UNION)
    whole.simplify(fix_winding=True, keep_starting_points=False)
    pen = TTGlyphPen(None)
    scale = EM / w
    whole.draw(TransformPen(Cu2QuPen(pen, 1, reverse_direction=False), (scale, 0, 0, -scale, 0, EM)))
    return pen.glyph()


files = {f.stem: f for folder in ("icons/line", "apps/mac/icons") for f in (root / folder).glob("*.svg")}
names = [*sorted(f.stem for f in (root / "icons/line").glob("*.svg")), *sorted(f.stem for f in (root / "apps/mac/icons").glob("*.svg"))]
empty = TTGlyphPen(None).glyph()
font = FontBuilder(EM, isTTF=True)
font.setupGlyphOrder([".notdef", *names])
font.setupCharacterMap({FIRST + i: n for i, n in enumerate(names)})
font.setupGlyf({".notdef": empty, **{n: outline(files[n]) for n in names}})
font.setupHorizontalMetrics({n: (EM, font.font["glyf"][n].xMin if n != ".notdef" else 0) for n in [".notdef", *names]})
font.setupHorizontalHeader(ascent=EM, descent=0)
font.setupNameTable({"familyName": "Inkan Icons", "styleName": "Regular"})
font.setupOS2(sTypoAscender=EM, sTypoDescender=0, usWinAscent=EM, usWinDescent=0)
font.setupPost()
font.font["head"].created = font.font["head"].modified = 0
font.font.recalcTimestamp = False
font.save(root / "apps/mac/icons.ttf")
for i, n in enumerate(names):
    print(f"{hex(FIRST + i)} {n}")
