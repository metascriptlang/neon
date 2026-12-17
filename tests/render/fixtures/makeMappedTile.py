"""Writes mappedTile.glb beside this script, and mappedTileUnlit.glb: the same file with KHR_materials_unlit on every
material, which Void's loader reads as the reference for an unlit edit.

Node "tile": one triangle whose material has a base texture, metalRough, a normal map, occlusion
on TEXCOORD_1, an emissive map and alphaMode MASK (cutoff 0.25).
Node "flag": one triangle with two morph targets whose material has no texture and a non-white
baseColorFactor, so an unlit edit gives it a white texel and its morph base must take uvs.
"""
import json
import os
import struct
import zlib


def png1x1(r, g, b, a=255):
    raw = b"\x00" + bytes([r, g, b, a])

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")


def floats(values):
    return b"".join(struct.pack("<f", v) for v in values)


parts = [
    floats([0, 0, 0, 1, 0, 0, 0, 1, 0]),
    floats([0, 0, 1] * 3),
    floats([0, 0, 1, 0, 0, 1]),
    floats([0, 0, 1, 0, 0, 1]),
    png1x1(200, 120, 40),
    floats([2, 0, 0, 3, 0, 0, 2, 1, 0]),
    floats([0, 0, 1] * 3),
    floats([1, 0, 0] * 3),
    floats([0, 1, 0] * 3),
]
views = []
blob = b""
for part in parts:
    while len(blob) % 4:
        blob += b"\0"
    views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(part)})
    blob += part
while len(blob) % 4:
    blob += b"\0"


def vec(view, kind, bounds=None):
    accessor = {"bufferView": view, "componentType": 5126, "count": 3, "type": kind}
    if bounds:
        accessor["min"], accessor["max"] = bounds
    return accessor


doc = {
    "asset": {"version": "2.0"},
    "scene": 0,
    "scenes": [{"nodes": [0, 1]}],
    "nodes": [{"name": "tile", "mesh": 0}, {"name": "flag", "mesh": 1, "weights": [0, 0]}],
    "meshes": [
        {"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2, "TEXCOORD_1": 3}, "material": 0}]},
        {"primitives": [{"attributes": {"POSITION": 4, "NORMAL": 5}, "material": 1,
                         "targets": [{"POSITION": 6}, {"POSITION": 7}]}]},
    ],
    "materials": [
        {"name": "tile", "alphaMode": "MASK", "alphaCutoff": 0.25,
         "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 0}},
         "normalTexture": {"index": 0}, "occlusionTexture": {"index": 0, "texCoord": 1},
         "emissiveTexture": {"index": 0}, "emissiveFactor": [1, 1, 1]},
        {"name": "flag", "pbrMetallicRoughness": {"baseColorFactor": [0.2, 0.4, 0.6, 1]}},
    ],
    "textures": [{"source": 0, "sampler": 0}],
    "samplers": [{}],
    "images": [{"bufferView": 4, "mimeType": "image/png"}],
    "buffers": [{"byteLength": len(blob)}],
    "bufferViews": views,
    "accessors": [
        vec(0, "VEC3", ([0, 0, 0], [1, 1, 0])), vec(1, "VEC3"), vec(2, "VEC2"), vec(3, "VEC2"),
        vec(5, "VEC3", ([2, 0, 0], [3, 1, 0])), vec(6, "VEC3"),
        vec(7, "VEC3", ([1, 0, 0], [1, 0, 0])), vec(8, "VEC3", ([0, 1, 0], [0, 1, 0])),
    ],
}



def write(name, document):
    text = json.dumps(document, separators=(",", ":")).encode()
    while len(text) % 4:
        text += b" "
    total = 12 + 8 + len(text) + 8 + len(blob)
    out = (struct.pack("<III", 0x46546C67, 2, total) + struct.pack("<II", len(text), 0x4E4F534A) + text
           + struct.pack("<II", len(blob), 0x004E4942) + blob)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), name), "wb") as f:
        f.write(out)


write("mappedTile.glb", doc)
unlit = json.loads(json.dumps(doc))
for material in unlit["materials"]:
    material["extensions"] = {"KHR_materials_unlit": {}}
unlit["extensionsUsed"] = ["KHR_materials_unlit"]
write("mappedTileUnlit.glb", unlit)
