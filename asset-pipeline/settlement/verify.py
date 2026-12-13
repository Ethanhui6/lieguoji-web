"""Check full and partial object digests without network access."""
from pathlib import Path
from hashlib import sha256
import json

folder = Path(__file__).resolve().parent
catalog = json.loads((folder.parents[1]/"ios-native/Resources/Catalog/settlement-detail.json").read_text(encoding="utf-8"))
shapes = set()
for edition in catalog:
    data = bytearray()
    for i, key in enumerate(edition["pieces"]):
        blob = (folder/"v1"/(key+".bin")).read_bytes()
        assert sha256(blob).hexdigest() == key and 0 < len(blob) <= 32768
        assert i == len(edition["pieces"])-1 or len(blob) == 32768
        data.extend(blob)
    assert sha256(data).hexdigest() == edition["sha256"]
    assert len(data) == sum(p["quads"]*27 for p in edition["parts"])
    for p in edition["parts"]:
        assert p["shape"] not in shapes
        shapes.add(p["shape"])
    print(edition["id"], len(data), "verified bytes")
assert shapes == set(range(16)) | {60,61,62}
