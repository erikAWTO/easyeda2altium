"""Convert EasyEDA symbol/footprint data to a line format the Altium script can read.

One record per line, fields separated by '|'. All numbers are integers:
symbol coordinates in mils, footprint coordinates in um, angles in millidegrees.
Y is up, angles are CCW, origin is the EasyEDA symbol/footprint origin.

  INFO|key|value
  PIN|unit|number|name|x|y|length|orientation|type|dot|clock
      x/y is the body end of the pin, orientation (0/90/180/270) points
      from the body to the connection end, like Altium.
  RECT|unit|x1|y1|x2|y2
  POLY|unit|closed|filled|n|x1|y1|...
  ELLIPSE|unit|cx|cy|rx|ry|filled
  TEXT|unit|x|y|rotation|size|text
  PAD|name|shape|x|y|w|h|rotation|layer|hole|slot_len|slot_rot|plated|n|x1|y1|...
      shape R (rect), O (round/oval), P (polygon, points follow)
      layer T, B or M (multi). hole is the diameter, 0 for SMD.
  LINE|layer|width|x1|y1|x2|y2
  ARC|layer|width|cx|cy|r|start|end
  REGION|layer|n|x1|y1|...
  MODEL|cx|cy|rot_x|rot_y|rot_z|dz

Footprint layers are EasyEDA layer ids (1 top, 2 bottom, 3 top silk, ...).
"""

import math
import re

from easyeda2kicad.easyeda.easyeda_importer import (
    EasyedaFootprintImporter,
    EasyedaSymbolImporter,
)
from easyeda2kicad.easyeda.svg_path_parser import (
    SvgPathClosePath,
    SvgPathEllipticalArc,
    SvgPathLineTo,
    SvgPathMoveTo,
)

PX_MM = 0.254   # EasyEDA canvas unit
PX_MIL = 10.0

PIN_TYPES = {0: "passive", 1: "input", 2: "output", 3: "io", 4: "power"}
FP_LAYERS = {1, 2, 3, 4, 5, 6, 7, 8, 12, 13, 14, 15, 99}


def clean(s):
    return re.sub(r"[|\r\n]+", " ", str(s or "")).strip()


def clean_manufacturer(s):
    # "CJ(江苏长电/长晶)" -> "CJ"
    return clean(re.sub(r"\s*[(（][^)）]*[^\x00-\x7f][^)）]*[)）]", "", s or ""))


def rec(*fields):
    return "|".join(clean(f) if isinstance(f, str) else str(f) for f in fields)


def iround(v):
    return int(round(v))


def floats(s):
    return [float(v) for v in re.findall(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", s or "")]


# --- SVG path helpers (all in EasyEDA canvas coordinates, Y down) ---------------

def arc_center(x1, y1, rx, ry, phi, large, sweep, x2, y2):
    """SVG endpoint -> centre parameterisation. Returns cx, cy, rx, ry, theta1, dtheta (deg)."""
    rx, ry = abs(rx), abs(ry)
    if rx == 0 or ry == 0:
        return None
    p = math.radians(phi)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p = math.cos(p) * dx + math.sin(p) * dy
    y1p = -math.sin(p) * dx + math.cos(p) * dy
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num = rx ** 2 * ry ** 2 - rx ** 2 * y1p ** 2 - ry ** 2 * x1p ** 2
    den = rx ** 2 * y1p ** 2 + ry ** 2 * x1p ** 2
    co = math.sqrt(max(0.0, num / den)) if den else 0.0
    if large == sweep:
        co = -co
    cxp, cyp = co * rx * y1p / ry, -co * ry * x1p / rx
    cx = math.cos(p) * cxp - math.sin(p) * cyp + (x1 + x2) / 2
    cy = math.sin(p) * cxp + math.cos(p) * cyp + (y1 + y2) / 2

    def ang(ux, uy, vx, vy):
        a = math.degrees(math.atan2(ux * vy - uy * vx, ux * vx + uy * vy))
        return a

    t1 = ang(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    dt = ang((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if not sweep and dt > 0:
        dt -= 360
    elif sweep and dt < 0:
        dt += 360
    return cx, cy, rx, ry, t1, dt


def arc_points(x1, y1, rx, ry, phi, large, sweep, x2, y2):
    c = arc_center(x1, y1, rx, ry, phi, large, sweep, x2, y2)
    if c is None:
        return [(x2, y2)]
    cx, cy, rx, ry, t1, dt = c
    n = max(4, int(abs(dt) / 10))
    p = math.radians(phi)
    pts = []
    for i in range(1, n + 1):
        t = math.radians(t1 + dt * i / n)
        x, y = rx * math.cos(t), ry * math.sin(t)
        pts.append((cx + math.cos(p) * x - math.sin(p) * y, cy + math.sin(p) * x + math.cos(p) * y))
    return pts


def svg_polylines(d):
    """Flatten an SVG path string into [(points, closed)]."""
    tokens = re.findall(r"[MmLlHhVvAaCcQqZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", d or "")
    out, pts = [], []
    x = y = sx = sy = 0.0
    cmd, i = None, 0

    def flush(closed=False):
        nonlocal pts
        if len(pts) >= 2:
            out.append((pts, closed))
        pts = []

    def num():
        nonlocal i
        v = float(tokens[i])
        i += 1
        return v

    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            i += 1
            if cmd in "Zz":
                if pts:
                    pts.append(pts[0])
                flush(True)
                x, y = sx, sy
                continue
        if cmd is None:
            i += 1
            continue
        rel = cmd.islower()
        c = cmd.upper()
        try:
            if c == "M":
                flush()
                nx, ny = num(), num()
                x, y = (x + nx, y + ny) if rel else (nx, ny)
                sx, sy = x, y
                pts = [(x, y)]
                cmd = "l" if rel else "L"
            elif c == "L":
                nx, ny = num(), num()
                x, y = (x + nx, y + ny) if rel else (nx, ny)
                pts.append((x, y))
            elif c == "H":
                nx = num()
                x = x + nx if rel else nx
                pts.append((x, y))
            elif c == "V":
                ny = num()
                y = y + ny if rel else ny
                pts.append((x, y))
            elif c == "A":
                rx, ry, phi, large, sweep, nx, ny = (num() for _ in range(7))
                ex, ey = (x + nx, y + ny) if rel else (nx, ny)
                pts += arc_points(x, y, rx, ry, phi, bool(large), bool(sweep), ex, ey)
                x, y = ex, ey
            elif c in "CQ":
                k = 3 if c == "C" else 2
                v = [num() for _ in range(2 * k)]
                if rel:
                    v = [v[j] + (x if j % 2 == 0 else y) for j in range(len(v))]
                ctrl = [(x, y)] + [(v[j], v[j + 1]) for j in range(0, len(v), 2)]
                for s in range(1, 9):
                    t = s / 8
                    if k == 3:
                        b = [(1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t ** 2, t ** 3]
                    else:
                        b = [(1 - t) ** 2, 2 * (1 - t) * t, t ** 2]
                    pts.append((sum(b[j] * ctrl[j][0] for j in range(len(b))),
                                sum(b[j] * ctrl[j][1] for j in range(len(b)))))
                x, y = ctrl[-1]
            else:
                i += 1
        except (IndexError, ValueError):
            break
    flush()
    return out


def parsed_path_polylines(items):
    """Same as svg_polylines, for easyeda2kicad's pre-parsed symbol arc paths."""
    out, pts = [], []
    x = y = 0.0
    for it in items:
        if isinstance(it, SvgPathMoveTo):
            if len(pts) >= 2:
                out.append((pts, False))
            x, y = it.start_x, it.start_y
            pts = [(x, y)]
        elif isinstance(it, SvgPathLineTo):
            x, y = it.pos_x, it.pos_y
            pts.append((x, y))
        elif isinstance(it, SvgPathEllipticalArc):
            pts += arc_points(x, y, it.radius_x, it.radius_y, it.x_axis_rotation,
                              it.flag_large_arc, it.flag_sweep, it.end_x, it.end_y)
            x, y = it.end_x, it.end_y
        elif isinstance(it, SvgPathClosePath) and pts:
            pts.append(pts[0])
            out.append((pts, True))
            pts = []
    if len(pts) >= 2:
        out.append((pts, False))
    return out


# --- symbol ---------------------------------------------------------------------

def symbol_records(sym, unit):
    ox, oy = sym.bbox.x, sym.bbox.y
    # Shift so the first pin's connection end is on the 100 mil grid.
    sx = sy = 0
    if sym.pins:
        px = (sym.pins[0].settings.pos_x - ox) * PX_MIL
        py = -(sym.pins[0].settings.pos_y - oy) * PX_MIL
        sx, sy = iround(px / 100) * 100 - px, iround(py / 100) * 100 - py

    def mil(x, y):
        return iround((x - ox) * PX_MIL + sx), iround(-(y - oy) * PX_MIL + sy)

    out = []
    for p in sym.pins:
        s = p.settings
        lens = floats(p.pin_path.path.split("h")[-1]) if "h" in p.pin_path.path else floats(
            p.pin_path.path.split("v")[-1])
        length = abs(lens[0]) if lens else 10
        rot = int(s.rotation) % 360
        cx, cy = mil(s.pos_x, s.pos_y)
        L = iround(length * PX_MIL)
        # connection end is at (pos_x, pos_y); the body end is `length` back along the pin
        bx = cx - iround(L * math.cos(math.radians(rot)))
        by = cy - iround(L * math.sin(math.radians(rot)))
        number = clean(s.spice_pin_number).replace(" ", "")
        out.append(rec("PIN", unit, number, clean(p.name.text), bx, by, L, rot,
                       PIN_TYPES.get(s.type.value, "passive"),
                       int(bool(p.dot.is_displayed)), int(bool(p.clock.is_displayed))))

    for r in sym.rectangles:
        x1, y1 = mil(r.pos_x, r.pos_y + r.height)
        x2, y2 = mil(r.pos_x + r.width, r.pos_y)
        out.append(rec("RECT", unit, x1, y1, x2, y2))

    def poly(points, closed, filled):
        if len(points) < 2:
            return
        pts = [mil(px, py) for px, py in points]
        flat = [v for pt in pts for v in pt]
        out.append(rec("POLY", unit, int(closed), int(bool(filled)), len(pts), *flat))

    for pl in sym.polylines:
        v = floats(pl.points)
        poly(list(zip(v[0::2], v[1::2])), False, False)
    for pg in sym.polygons:
        v = floats(pg.points)
        pts = list(zip(v[0::2], v[1::2]))
        poly(pts + pts[:1], True, pg.fill_color)
    for pa in sym.paths:
        for pts, closed in svg_polylines(pa.paths):
            poly(pts, closed, pa.fill_color and closed)
    for a in sym.arcs:
        for pts, closed in parsed_path_polylines(a.path):
            poly(pts, closed, False)

    for c in sym.circles:
        cx, cy = mil(c.center_x, c.center_y)
        r = iround(c.radius * PX_MIL)
        out.append(rec("ELLIPSE", unit, cx, cy, r, r, int(bool(c.fill_color))))
    for e in sym.ellipses:
        cx, cy = mil(e.center_x, e.center_y)
        out.append(rec("ELLIPSE", unit, cx, cy, iround(e.radius_x * PX_MIL),
                       iround(e.radius_y * PX_MIL), int(bool(e.fill_color))))
    for t in sym.texts:
        x, y = mil(t.pos_x, t.pos_y)
        out.append(rec("TEXT", unit, x, y, iround(t.rotation) % 360,
                       iround(t.font_size / 0.0254), clean(t.text)))
    return out


# --- footprint ------------------------------------------------------------------

def footprint_records(fp, model_info=None):
    ox_px, oy_px = fp.bbox.x_px, fp.bbox.y_px
    ox, oy = fp.bbox.x, fp.bbox.y

    def um_px(x, y):  # raw canvas units
        return iround((x - ox_px) * PX_MM * 1000), iround(-(y - oy_px) * PX_MM * 1000)

    def um_mm(x, y):  # already converted to mm by easyeda2kicad
        return iround((x - ox) * 1000), iround(-(y - oy) * 1000)

    def um(v):
        return iround(v * 1000)

    out = []
    for p in fp.pads:
        name = p.number
        if "(" in name and ")" in name:
            name = name.split("(")[1].split(")")[0]
        x, y = um_mm(p.center_x, p.center_y)
        hole = p.hole_radius * 2
        layer = "M" if hole > 0 or p.layer_id == 11 else ("B" if p.layer_id == 2 else "T")
        slot_len, slot_rot = 0.0, 0
        if hole > 0 and p.hole_length:
            slot_len = max(hole, p.hole_length)
            slot_rot = 90 if p.height - slot_len > p.width - slot_len else 0
        pts = []
        if p.shape == "POLYGON":
            v = floats(p.points)
            pts = [c for pt in zip(v[0::2], v[1::2]) for c in um_px(*pt)]
            shape = "P" if len(pts) >= 6 else "R"
        else:
            shape = "R" if p.shape == "RECT" else "O"
        rot = 0 if shape == "P" else iround(float(p.rotation or 0) * 1000) % 360000
        out.append(rec("PAD", name, shape, x, y, um(max(p.width, 0.01)), um(max(p.height, 0.01)),
                       rot, layer, um(hole), um(slot_len), slot_rot * 1000,
                       int(bool(p.is_plated)), len(pts) // 2, *pts))

    for h in fp.holes:
        x, y = um_mm(h.center_x, h.center_y)
        d = um(h.radius * 2)
        out.append(rec("PAD", "", "O", x, y, d, d, 0, "M", d, 0, 0, 0, 0))

    def line(layer, width, a, b):
        if a != b:
            out.append(rec("LINE", layer, um(width), *a, *b))

    for t in fp.tracks:
        if t.layer_id not in FP_LAYERS:
            continue
        v = floats(t.points)
        pts = [um_px(*pt) for pt in zip(v[0::2], v[1::2])]
        for a, b in zip(pts, pts[1:]):
            line(t.layer_id, t.stroke_width, a, b)

    for r in fp.rectangles:
        if r.layer_id not in FP_LAYERS:
            continue
        x1, y1 = um_mm(r.x, r.y)
        x2, y2 = um_mm(r.x + r.width, r.y + r.height)
        c = [(x1, y1), (x2, y1), (x2, y2), (x1, y2), (x1, y1)]
        for a, b in zip(c, c[1:]):
            line(r.layer_id, r.stroke_width, a, b)

    for c in fp.circles:
        if c.layer_id not in FP_LAYERS:
            continue
        x, y = um_mm(c.cx, c.cy)
        out.append(rec("ARC", c.layer_id, um(c.stroke_width), x, y, um(c.radius), 0, 360000))

    for a in fp.arcs:
        if a.layer_id not in FP_LAYERS:
            continue
        v = floats(a.path)
        if len(v) < 9:
            continue
        sx, sy, rx, ry, phi, large, sweep, ex, ey = v[:9]
        c = arc_center(sx, sy, rx, ry, phi, bool(large), bool(sweep), ex, ey)
        if c is None:
            continue
        cx, cy, rx, ry, t1, dt = c
        # Y flip: canvas angle t becomes -t, and the sweep direction reverses
        s, e = -t1, -t1 - dt
        start, end = (e, s) if dt > 0 else (s, e)
        if abs(dt) >= 359.99:
            start, end = 0, 360
        x, y = um_px(cx, cy)
        out.append(rec("ARC", a.layer_id, um(a.stroke_width), x, y, iround(rx * PX_MM * 1000),
                       iround((start % 360) * 1000), iround((end % 360 or 360) * 1000)))

    for r in fp.solid_regions:
        if r.layer_id not in FP_LAYERS or r.region_type not in ("solid", "npth"):
            continue
        for pts, _ in svg_polylines(r.path):
            p = [um_px(*pt) for pt in pts]
            if len(p) < 3:
                continue
            if r.layer_id == 99:  # component outline: EasyEDA doesn't fill it
                for a, b in zip(p, p[1:] + p[:1]):
                    line(99, 0.05, a, b)
            else:
                out.append(rec("REGION", r.layer_id, len(p), *[c for pt in p for c in pt]))

    if model_info:
        out.append(rec("MODEL", model_info["center_x_um"], model_info["center_y_um"],
                       model_info["rot_x_mdeg"], model_info["rot_y_mdeg"],
                       model_info["rot_z_mdeg"], model_info["dz_um"]))
    return out


# --- part -----------------------------------------------------------------------

def part_records(cad, lcsc_id, model_info=None):
    sym = EasyedaSymbolImporter(cad).get_symbol()
    fp = EasyedaFootprintImporter(cad).get_footprint()
    c_para = cad.get("dataStr", {}).get("head", {}).get("c_para", {})

    units = sym.sub_symbols or [sym]
    info = {
        "lcsc": lcsc_id,
        "name": sym.info.name or lcsc_id,
        "prefix": (sym.info.prefix or "U?").rstrip("?") or "U",
        "footprint": fp.info.name,
        "description": cad.get("description") or sym.info.description,
        "manufacturer": clean_manufacturer(sym.info.manufacturer),
        "mpn": sym.info.mpn,
        "datasheet": sym.info.datasheet,
        "jlc_class": c_para.get("JLCPCB Part Class", ""),
        "units": len(units),
    }
    out = [rec("INFO", k, v) for k, v in info.items()]
    for i, u in enumerate(units, 1):
        out += symbol_records(u, i)

    if model_info:
        # model position from /info is relative to the canvas origin; footprint uses head
        canvas = cad["packageDetail"]["dataStr"].get("canvas", "").split("~")
        if len(canvas) > 17:
            dx = (float(canvas[16]) - fp.bbox.x_px) * PX_MM
            dy = -(float(canvas[17]) - fp.bbox.y_px) * PX_MM
            model_info = dict(model_info,
                              center_x_um=model_info["center_x_um"] + iround(dx * 1000),
                              center_y_um=model_info["center_y_um"] + iround(dy * 1000))
    out += footprint_records(fp, model_info)
    return "\n".join(out) + "\n"
