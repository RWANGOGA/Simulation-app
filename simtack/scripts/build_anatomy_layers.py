"""Build the per-layer, meshopt-compressed packs for the embedded 3D body.

Why this exists
---------------
The full atlas ships as 15-16 chunks (~33 MB male, ~48 MB female, gzipped)
that mix every body system together. Muscles, veins and arteries only appear
after *all* of them have downloaded, so tapping a layer button could mean
waiting for the whole atlas. This script re-packs the same geometry so that
each layer is its own small download:

    muscles   <- system "muscular"
    veins     <- system "venous"
    arteries  <- system "arterial"
    deep      <- everything else the viewer shows (skeleton, nerves, organs ...)

The skin is *not* repacked: the viewer already ships it as the lite atlas
(`build_anatomy_lite.py`) and uses that mesh for the Skin layer and for the
faded skin in the "All" cut-away.

Two detail levels
-----------------
Even compressed, the muscles are ~6 MB. So every layer is also written at a
coarse level ("lo", about a fifth of the triangles, produced with
meshoptimizer's quadric simplifier) that arrives in a fraction of the time. The
viewer shows "lo" the moment it is ready and swaps in "hi" quietly when that
finishes. Parts too small to simplify (under LOD_MIN_TRIANGLES) are stored once
in "lo" and marked `full`, so nothing is downloaded twice.

Compression
-----------
Each part is stored as

* vertices: 16 bytes each = uint16 x/y/z quantised to POSITION_BITS inside
  the part's own bounding box (+1 pad), then int16 normals with NORMAL_SHIFT
  low bits dropped (+1 pad);
* indices: uint16 when the part has <= 65535 vertices, else uint32;
* both streams compressed with the meshoptimizer vertex/index codecs after
  the usual vertex-cache and vertex-fetch reordering.

Quantisation error is bounds/(2**POSITION_BITS - 1) per axis (0.1 mm on a
0.5 m muscle, far less on anything smaller), and no triangle is added, removed or moved to a
different place, so the layers look the same as before. The codec is lossless.
The viewer decodes with the vendored three.js `meshopt_decoder`.

Run from the repo root:

    pip install meshoptimizer numpy
    python3 simtack/scripts/build_anatomy_layers.py

Inputs  (source atlas, never modified):
    simtack/assets/anatomy3d/models/atlas.json + body-*.bin.gz
    simtack/assets/anatomy3d/models/atlas-female.json + female-*.bin.gz

Outputs (written to BOTH assets/ and web/, which a test keeps identical):
    models/layers/<sex>-<layer>.bin.gz
    models/atlas-layers-<sex>.json
"""

from __future__ import annotations

import gzip
import json
import re
import sys
from pathlib import Path

import numpy as np

try:
    import meshoptimizer as mo
except ImportError:  # pragma: no cover - build-time dependency only
    sys.exit("pip install meshoptimizer numpy   (build-time only)")

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "anatomy3d" / "models"
TARGETS = (ROOT / "assets" / "anatomy3d" / "models", ROOT / "web" / "anatomy3d" / "models")

SEXES = (
    ("male", "atlas.json"),
    ("female", "atlas-female.json"),
)

# Must match viewer.js. Kept here so a rebuild cannot reintroduce geometry the
# viewer deliberately never shows.
EXCLUDED_SYSTEMS = {"reproductive", "pregnancy"}
EXCLUDED_NAME = re.compile(
    r"\b(penis|scrotum|testis|testicle|epididymis|vas deferens|spermatic|"
    r"prepuce|glans|seminal vesicle)\b",
    re.IGNORECASE,
)

LAYER_OF_SYSTEM = {"muscular": "muscles", "venous": "veins", "arterial": "arteries"}
LAYER_ORDER = ("veins", "arteries", "muscles", "deep")

VERTEX_STRIDE = 16  # 4 x uint16 position (w pad) + 4 x int16 normal (w pad)

# Positions are stored in the low POSITION_BITS of each uint16 (value / max =
# fraction of the part's bounding box); normals drop their NORMAL_SHIFT low
# bits. Fewer noise bits is what lets the meshopt codec shrink the stream; the
# values below are far finer than a pixel at any zoom the viewer allows.
POSITION_BITS = 14
NORMAL_SHIFT = 5

# Coarse level: keep roughly this share of triangles for any part with at least
# LOD_MIN_TRIANGLES triangles; smaller parts are stored once at full detail.
LOD_RATIO = 0.2
LOD_MIN_TRIANGLES = 300
LOD_TARGET_ERROR = 0.3
LEVELS = ("lo", "hi")


def layer_for(part: dict) -> str | None:
    """Layer a part belongs to, or None when the viewer never shows it.

    Skin (`integumentary`) is served by the lite atlas, so it is not repacked.
    """
    system = part.get("system", "")
    if system in EXCLUDED_SYSTEMS or system == "integumentary":
        return None
    if EXCLUDED_NAME.search(part.get("name", "")):
        return None
    return LAYER_OF_SYSTEM.get(system, "deep")


def load_source_chunks(atlas: dict) -> list[bytes]:
    out = []
    for chunk in atlas["chunks"]:
        raw = (SOURCE / chunk["gzip"].removeprefix("models/")).read_bytes()
        out.append(gzip.decompress(raw))
    return out


def _encode(positions, normals, indices, quantised, lo, span):
    """Reorder and compress one mesh. Returns (vbytes, ibytes, vertex_count)."""
    vc = len(positions)
    ic = len(indices)
    vertices = np.zeros((vc, 8), dtype="<u2")
    vertices[:, 0:3] = quantised
    # Arithmetic shift keeps the sign; the viewer shifts back left.
    vertices[:, 4:7] = (normals.astype("<i2") >> NORMAL_SHIFT).astype("<i2").view("<u2")
    vertices = np.ascontiguousarray(vertices)

    # Vertex-cache then vertex-fetch order: better GPU use and a much smaller
    # stream, with identical triangles.
    optimised = np.zeros_like(indices)
    mo.optimize_vertex_cache(optimised, indices, ic, vc)
    reordered = np.zeros_like(vertices)
    # Returns how many vertices the triangles really use; unreferenced ones are
    # dropped, so everything after this point works on that count.
    vc = int(mo.optimize_vertex_fetch(reordered, optimised, vertices, ic, vc, VERTEX_STRIDE))
    reordered = np.ascontiguousarray(reordered[:vc])

    vbytes = mo.encode_vertex_buffer(reordered, vc, VERTEX_STRIDE)
    index_dtype = np.uint16 if vc <= 65535 else np.uint32
    ibytes = mo.encode_index_buffer(optimised.astype(index_dtype), ic, vc)
    return vbytes, ibytes, vc


def encode_part(part: dict, buffer: bytes):
    """Both detail levels of one part.

    Returns (bounds, {"lo": (vbytes, ibytes, vc, ic), "hi": ... | None}).
    """
    vc = part["vertexCount"]
    ic = part["indexCount"]
    positions = np.frombuffer(buffer, dtype="<f4", count=vc * 3, offset=part["positions"]).reshape(vc, 3)
    normals = np.frombuffer(buffer, dtype="<i2", count=vc * 3, offset=part["normals"]).reshape(vc, 3)
    indices = np.frombuffer(buffer, dtype="<u4", count=ic, offset=part["indices"]).astype(np.uint32)

    lo = positions.min(axis=0).astype(np.float64)
    hi = positions.max(axis=0).astype(np.float64)
    span = np.where(hi - lo > 0, hi - lo, 1.0)
    top = float((1 << POSITION_BITS) - 1)
    quantised = np.rint((positions.astype(np.float64) - lo) / span * top).clip(0, top).astype("<u2")
    bounds = [lo.tolist(), hi.tolist()]

    full_v, full_i, full_vc = _encode(positions, normals, indices, quantised, lo, span)
    full = (full_v, full_i, full_vc, ic)

    if ic // 3 < LOD_MIN_TRIANGLES:
        return bounds, {"lo": full, "hi": None}

    # Weld vertices that share a position. The source repeats a vertex wherever
    # a normal changes, and the simplifier cannot collapse across those seams,
    # so unwelded thin muscles (the intercostals) stalled at ~80% of their
    # triangles. Normals of welded vertices are averaged and renormalised.
    unique, inverse = np.unique(positions, axis=0, return_inverse=True)
    inverse = inverse.reshape(-1)
    welded_indices = inverse[indices].astype(np.uint32)
    wanted = np.zeros((len(unique), 3), dtype=np.float64)
    np.add.at(wanted, inverse, normals.astype(np.float64))
    length = np.linalg.norm(wanted, axis=1, keepdims=True)
    wanted = np.where(length > 0, wanted / np.where(length > 0, length, 1.0), 0.0)
    welded_normals = np.rint(wanted * 32767.0).astype("<i2")
    welded_quantised = np.rint((unique.astype(np.float64) - lo) / span * top).clip(0, top).astype("<u2")

    target = max(int(ic * LOD_RATIO) // 3 * 3, 3 * 60)
    coarse = np.zeros(ic, dtype=np.uint32)
    made = int(
        mo.simplify(
            coarse,
            welded_indices,
            np.ascontiguousarray(unique, dtype="<f4"),
            ic,
            len(unique),
            12,
            target,
            LOD_TARGET_ERROR,
            mo.SIMPLIFY_PRUNE,
        )
    )
    if made < 3 or made >= ic * 0.9:
        # The simplifier could not (or need not) reduce this part.
        return bounds, {"lo": full, "hi": None}
    coarse = np.ascontiguousarray(coarse[:made])
    c_v, c_i, c_vc = _encode(unique, welded_normals, coarse, welded_quantised, lo, span)
    return bounds, {"lo": (c_v, c_i, c_vc, made), "hi": full}


def _append(pack: bytearray, blob: bytes) -> int:
    # 4-byte alignment keeps every slice usable as a typed array.
    while len(pack) % 4:
        pack.append(0)
    offset = len(pack)
    pack += blob
    return offset


def _record(pack: bytearray, vbytes: bytes, ibytes: bytes, vc: int, ic: int) -> dict:
    v_off = _append(pack, vbytes)
    i_off = _append(pack, ibytes)
    return {
        "vertexCount": vc,
        "indexCount": ic,
        "indexSize": 2 if vc <= 65535 else 4,
        "vertexOffset": v_off,
        "vertexBytes": len(vbytes),
        "indexOffset": i_off,
        "indexBytes": len(ibytes),
    }


def build(sex: str, manifest_name: str) -> None:
    atlas = json.loads((SOURCE / manifest_name).read_text())
    buffers = load_source_chunks(atlas)

    packs = {(layer, level): bytearray() for layer in LAYER_ORDER for level in LEVELS}
    parts_out: list[dict] = []

    for part in atlas["parts"]:
        layer = layer_for(part)
        if layer is None:
            continue
        bounds, levels = encode_part(part, buffers[part["chunk"]])
        entry = {
            "id": part["id"],
            "name": part["name"],
            "conceptId": part.get("conceptId"),
            "system": part["system"],
            "layer": layer,
            "bounds": bounds,
        }
        v, i, vc, ic = levels["lo"]
        entry["lo"] = _record(packs[(layer, "lo")], v, i, vc, ic)
        if levels["hi"] is None:
            entry["lo"]["full"] = True
        else:
            v, i, vc, ic = levels["hi"]
            entry["hi"] = _record(packs[(layer, "hi")], v, i, vc, ic)
        parts_out.append(entry)

    chunks = []
    for layer in LAYER_ORDER:
        for level in LEVELS:
            raw = bytes(packs[(layer, level)])
            gz = gzip.compress(raw, compresslevel=9, mtime=0)
            name = f"layers/{sex}-{layer}-{level}.bin.gz"
            chunks.append(
                {
                    "layer": layer,
                    "level": level,
                    "gzip": f"models/{name}",
                    "bytes": len(raw),
                    "gzipBytes": len(gz),
                }
            )
            for target in TARGETS:
                (target / "layers").mkdir(parents=True, exist_ok=True)
                (target / name).write_bytes(gz)

    manifest = {
        "version": atlas.get("version"),
        "sex": sex,
        "source": atlas.get("source"),
        "scope": atlas.get("scope"),
        "format": "meshopt-v2",
        "vertexStride": VERTEX_STRIDE,
        "positionBits": POSITION_BITS,
        "normalShift": NORMAL_SHIFT,
        "layers": list(LAYER_ORDER),
        "parts": parts_out,
        "chunks": chunks,
    }
    text = json.dumps(manifest, separators=(",", ":"))
    for target in TARGETS:
        (target / f"atlas-layers-{sex}.json").write_text(text)

    total = sum(c["gzipBytes"] for c in chunks)
    old = sum(c["gzipBytes"] for c in atlas["chunks"])
    print(f"{sex}: {len(parts_out)} parts, {total / 1e6:.1f} MB gz total (was {old / 1e6:.1f} MB)")
    for c in chunks:
        print(f"  {c['layer']:9s} {c['level']}  {c['gzipBytes'] / 1e6:6.2f} MB gz")


if __name__ == "__main__":
    mo.encode_vertex_version(0)
    mo.encode_index_version(0)
    for sex, name in SEXES:
        build(sex, name)
