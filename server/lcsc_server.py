"""Serve LCSC parts (symbol, footprint, STEP model) for the Altium import scripts.

The browser extension adds parts to a queue (POST /queue/<id>); the Altium
dialog polls GET /queue/next while it is open.

/info/<id> values are integers (um, millidegrees) so Altium doesn't have to
parse locale-dependent decimals. Positions are relative to the EasyEDA
footprint origin, Y up, rotation CCW.
"""

import argparse
import logging
import math
import re
import subprocess
import threading
import time
from collections import OrderedDict
from io import BytesIO

from flask import Flask, Response, abort, request, send_file
from easyeda2kicad.easyeda.easyeda_api import EasyedaApi
from easyeda2kicad.easyeda.easyeda_importer import EasyedaFootprintImporter

from convert import part_records

log = logging.getLogger("lcsc3d")
LCSC_RE = re.compile(r"^C\d{1,10}$")
CACHE_SIZE = 32

_cache = OrderedDict()  # lcsc_id -> (cad, info, step)
_cache_lock = threading.Lock()

_queue = []             # LCSC ids clicked in the browser, oldest first
_queue_lock = threading.Lock()
_last_poll = 0.0        # last time the Altium dialog asked for the queue
ALTIUM_CMD = None       # set by --altium/--script: starts the dialog when it isn't open


def obj_vertices(raw_obj):
    return [tuple(map(float, line.split()[1:4]))
            for line in raw_obj.splitlines() if line.startswith("v ")]


def rotate(v, rx, ry, rz):
    """Rotate about X, then Y, then Z. Degrees, CCW."""
    x, y, z = v
    a = math.radians(rx)
    y, z = y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a)
    a = math.radians(ry)
    x, z = x * math.cos(a) + z * math.sin(a), -x * math.sin(a) + z * math.cos(a)
    a = math.radians(rz)
    x, y = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)
    return x, y, z


def um(mm):
    return int(round(mm * 1000))


def placement(fp, raw_obj, origin):
    m = fp.model_3d
    rx, ry, rz = float(m.rotation.x), float(m.rotation.y), float(m.rotation.z)

    # The STEP file is in the same frame as the OBJ mesh, so use the OBJ for extents.
    verts = [rotate(v, rx, ry, rz) for v in obj_vertices(raw_obj)]
    if not verts:
        raise ValueError("3D model has no vertices")
    zmin = min(v[2] for v in verts)
    zmax = max(v[2] for v in verts)

    # EasyEDA puts the model's XY bbox centre at translation.x/y and its bottom at translation.z.
    ox, oy = origin
    xs = [p.center_x - ox for p in fp.pads]
    ys = [oy - p.center_y for p in fp.pads]
    if xs:
        pad_cx, pad_cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
        pad_w, pad_h = max(xs) - min(xs), max(ys) - min(ys)
    else:
        pad_cx = pad_cy = pad_w = pad_h = 0.0

    return {
        "center_x_um": um(m.translation.x),
        "center_y_um": um(m.translation.y),
        "pad_cx_um": um(pad_cx),
        "pad_cy_um": um(pad_cy),
        "pad_w_um": um(pad_w),
        "pad_h_um": um(pad_h),
        "pad_count": len(fp.pads),
        "rot_x_mdeg": um(rx),
        "rot_y_mdeg": um(ry),
        "rot_z_mdeg": um(rz),
        "dz_um": um(m.translation.z - zmin),
        "bottom_um": um(m.translation.z),
        "height_um": um(zmax - zmin),
    }


def safe_filename(name):
    return re.sub(r'[<>:"/\\|?*\s]+', "_", name).strip("._") or "model"


def fetch(lcsc_id):
    """Returns (cad, info, step). info/step are None if the part has no 3D model."""
    with _cache_lock:
        if lcsc_id in _cache:
            _cache.move_to_end(lcsc_id)
            return _cache[lcsc_id]

    api = EasyedaApi()
    cad = api.get_cad_data_of_component(lcsc_id=lcsc_id)
    # easyeda2kicad returns {} both for unknown parts and HTTP errors (EasyEDA rate-limits with 403).
    if not cad or "packageDetail" not in cad:
        raise LookupError(f"{lcsc_id}: not found on EasyEDA, or EasyEDA refused the request")

    info = step = None
    fp = EasyedaFootprintImporter(cad).get_footprint()
    m = fp.model_3d
    if m is not None:
        canvas = cad["packageDetail"]["dataStr"].get("canvas", "").split("~")
        if len(canvas) > 17:
            origin = (float(canvas[16]) * 0.254, float(canvas[17]) * 0.254)
        else:
            origin = (fp.bbox.x, fp.bbox.y)
        raw_obj = api.get_raw_3d_model_obj(uuid=m.uuid)
        step = api.get_step_3d_model(uuid=m.uuid)
        if raw_obj and step:
            info = {
                "lcsc": lcsc_id,
                "name": m.name,
                "package": fp.info.name,
                "type": fp.info.fp_type,
                "filename": safe_filename(m.name) + ".step",
                **placement(fp, raw_obj, origin),
            }
        else:
            log.warning("%s: 3D model download failed", lcsc_id)
            step = None

    result = (cad, info, step)
    with _cache_lock:
        _cache[lcsc_id] = result
        while len(_cache) > CACHE_SIZE:
            _cache.popitem(last=False)
    return result


def error(msg, code):
    abort(Response(f"error={msg}\n", code, mimetype="text/plain"))


def normalize_id(raw):
    lcsc_id = (raw or "").strip().upper()
    if lcsc_id.isdigit():
        lcsc_id = "C" + lcsc_id
    if not LCSC_RE.match(lcsc_id):
        error(f"invalid LCSC id '{raw}'", 400)
    return lcsc_id


def get(raw_id, need_model=True):
    lcsc_id = normalize_id(raw_id)
    try:
        cad, info, step = fetch(lcsc_id)
        if need_model and info is None:
            raise LookupError(f"{lcsc_id}: no 3D model")
        return lcsc_id, cad, info, step
    except LookupError as e:
        log.warning("%s", e)
        error(e, 404)
    except Exception as e:
        log.exception("fetching %s failed", lcsc_id)
        error(f"{lcsc_id}: {type(e).__name__}: {e}", 502)


app = Flask(__name__)


@app.get("/info/<lcsc_id>")
def info(lcsc_id):
    _, _, info, _ = get(lcsc_id)
    return Response("".join(f"{k}={v}\n" for k, v in info.items()), mimetype="text/plain")


@app.get("/part/<lcsc_id>")
def part(lcsc_id):
    lcsc_id, cad, info, _ = get(lcsc_id, need_model=False)
    try:
        body = part_records(cad, lcsc_id, info)
    except Exception as e:
        log.exception("converting %s failed", lcsc_id)
        error(f"{lcsc_id}: conversion failed: {type(e).__name__}: {e}", 502)
    return Response(body, mimetype="text/plain; charset=utf-8")


@app.get("/step/<lcsc_id>")
@app.get("/get_model/<lcsc_id>")
@app.get("/get_model")
def step(lcsc_id=None):
    _, _, info, step = get(lcsc_id or request.args.get("lcsc_id"))
    return send_file(BytesIO(step), as_attachment=True,
                     download_name=info["filename"], mimetype="application/step")


# --- browser queue ---------------------------------------------------------------

def require_extension_header():
    # Plain web pages can't send custom headers to us without a CORS preflight,
    # which we never answer, so this keeps random sites from filling the queue.
    if request.headers.get("X-Lcsc-Import") != "1":
        error("missing X-Lcsc-Import header", 403)


def prefetch(lcsc_id):
    try:
        fetch(lcsc_id)
    except Exception as e:
        log.warning("prefetch %s failed: %s", lcsc_id, e)


def launch_altium():
    if not ALTIUM_CMD or time.time() - _last_poll < 5:
        return False  # not configured, or the dialog is already open and polling
    log.info("starting Altium import dialog")
    try:
        subprocess.Popen(ALTIUM_CMD)
        return True
    except OSError as e:
        log.warning("could not start Altium: %s", e)
        return False


def queue_text():
    with _queue_lock:
        return "".join(i + "\n" for i in _queue)


@app.get("/health")
def health():
    return Response("ok\n", mimetype="text/plain")


@app.post("/queue/<lcsc_id>")
def queue_add(lcsc_id):
    require_extension_header()
    lcsc_id = normalize_id(lcsc_id)
    with _queue_lock:
        if lcsc_id not in _queue:
            _queue.append(lcsc_id)
    threading.Thread(target=prefetch, args=(lcsc_id,), daemon=True).start()
    launched = launch_altium()
    log.info("queued %s", lcsc_id)
    return {"queued": list(_queue), "altium_open": time.time() - _last_poll < 5,
            "launched": launched}


@app.delete("/queue/<lcsc_id>")
def queue_remove(lcsc_id):
    require_extension_header()
    lcsc_id = normalize_id(lcsc_id)
    with _queue_lock:
        if lcsc_id in _queue:
            _queue.remove(lcsc_id)
    return {"queued": list(_queue)}


@app.get("/queue")
def queue_list():
    return {"queued": list(_queue), "altium_open": time.time() - _last_poll < 5}


@app.get("/queue/next")
def queue_next():
    """For the Altium dialog: pops the oldest id. Empty body if the queue is empty.
    With ?peek=1 it only returns how many are waiting."""
    global _last_poll
    _last_poll = time.time()
    with _queue_lock:
        if request.args.get("peek"):
            return Response(f"{len(_queue)}\n", mimetype="text/plain")
        lcsc_id = _queue.pop(0) if _queue else ""
    return Response(lcsc_id + "\n" if lcsc_id else "", mimetype="text/plain")


@app.get("/")
def index():
    return ('<title>LCSC STEP downloader</title><h2>LCSC STEP downloader</h2>'
            '<form action="/get_model">LCSC ID: <input name="lcsc_id"> '
            '<input type="submit" value="Download"></form>')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=5000)
    ap.add_argument("--altium", help="path to X2.EXE; with --script, opens the import "
                    "dialog when a part is queued and the dialog isn't open (experimental)")
    ap.add_argument("--script", help="path to LcscImport.PrjScr")
    args = ap.parse_args()
    global ALTIUM_CMD
    if args.altium and args.script:
        ALTIUM_CMD = [args.altium, "-RScriptingSystem:RunScript(ProjectName=" + args.script +
                      "|ProcName=LcscImport.pas>ImportLcsc)"]
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    logging.getLogger("easyeda2kicad").setLevel(logging.ERROR)
    app.run(host=args.host, port=args.port, threaded=True)


if __name__ == "__main__":
    main()
