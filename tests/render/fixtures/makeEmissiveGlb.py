"""Writes emissive.glb from void's texturedScene.glb by editing its JSON chunk only.

Material 0 "texel" becomes a full metal with an emissive texture of strength 0.6 and an occlusion
texture, which only the PBR import accepts, as the UnderRealm board's material 0; material 4 "doubleTexel" gets an emissive texture
of strength 0.3 and stays a dielectric.

Run: python3 tests/render/fixtures/makeEmissiveGlb.py
"""

import json
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
SOURCE = os.path.join(HERE, "../../../../void/tests/fixtures/gltf/texturedScene.glb")

data = open(SOURCE, "rb").read()
length = struct.unpack("<I", data[12:16])[0]
doc = json.loads(data[20:20 + length])
rest = data[20 + length:]
strength = "KHR_materials_emissive_strength"
texel = doc["materials"][0]
texel["pbrMetallicRoughness"]["metallicFactor"] = 1.0
texel["emissiveTexture"] = {"index": 0}
texel["emissiveFactor"] = [1.0, 1.0, 1.0]
texel["occlusionTexture"] = {"index": 0}
texel["extensions"] = {strength: {"emissiveStrength": 0.6}}
factor = doc["materials"][4]
factor["emissiveTexture"] = {"index": 0}
factor["emissiveFactor"] = [1.0, 1.0, 1.0]
factor["extensions"] = {strength: {"emissiveStrength": 0.3}}
doc["extensionsUsed"] = [strength]
body = json.dumps(doc, separators=(",", ":")).encode()
body += b" " * (-len(body) % 4)
chunk = struct.pack("<I", len(body)) + b"JSON" + body
total = 12 + len(chunk) + len(rest)
out = b"glTF" + struct.pack("<II", 2, total) + chunk + rest
open(os.path.join(HERE, "emissive.glb"), "wb").write(out)
