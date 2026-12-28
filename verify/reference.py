"""Independent safetensors reference, standard library only.

Shares no code with safetensors.blood. Format source:
https://github.com/huggingface/safetensors#format

  python verify/reference.py hex           print the fixture as hex (pasted into safetensors_tests.blood)
  python verify/reference.py write FILE    write the fixture
  python verify/reference.py check FILE    parse FILE strictly and print name, dtype, shape, payload SHA-256

The fixture payload of tensor k, byte j is (53*k + 29*j + 7) mod 256.
"""
import hashlib, json, struct, sys

SIZE = {"BOOL": 1, "U8": 1, "I8": 1, "I16": 2, "U16": 2, "F16": 2, "BF16": 2,
        "I32": 4, "U32": 4, "F32": 4, "I64": 8, "U64": 8, "F64": 8}

FIXTURE = [
    ("wte.weight", "F32", [3, 2]),
    ("ln.bias", "F16", [5]),
    ("mask", "BOOL", [2, 2]),
    ("ids", "I64", [1, 3]),
    ("scalar", "F64", []),
    ("empty", "F32", [0, 4]),
    ('q"\\ \u00e9\U0001F600', "BF16", [2]),
]
METADATA = {"format": "pt", "note": "\u00e9"}


def count(shape):
    n = 1
    for d in shape:
        n *= d
    return n


def payload(k, n):
    return bytes((53 * k + 29 * j + 7) % 256 for j in range(n))


def build():
    header, data = {"__metadata__": METADATA}, b""
    for k, (name, dtype, shape) in enumerate(FIXTURE):
        body = payload(k, count(shape) * SIZE[dtype])
        header[name] = {"dtype": dtype, "shape": shape, "data_offsets": [len(data), len(data) + len(body)]}
        data += body
    text = json.dumps(header, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    text += b" " * (-len(text) % 8)
    return struct.pack("<Q", len(text)) + text + data


def no_duplicates(pairs):
    out = {}
    for k, v in pairs:
        if k in out:
            raise ValueError("duplicate key " + repr(k))
        out[k] = v
    return out


def parse(blob):
    (n,) = struct.unpack_from("<Q", blob, 0)
    assert 8 + n <= len(blob), "header truncated"
    raw = blob[8:8 + n]
    assert raw[:1] == b"{", "header must start with {"
    header = json.loads(raw.decode("utf-8"), object_pairs_hook=no_duplicates)
    header.pop("__metadata__", None)
    data, pos, out = blob[8 + n:], 0, []
    for name, t in sorted(header.items(), key=lambda kv: tuple(kv[1]["data_offsets"])):
        begin, end = t["data_offsets"]
        assert begin == pos, "gap or overlap at " + name
        assert end - begin == count(t["shape"]) * SIZE[t["dtype"]], "length mismatch at " + name
        out.append((name, t["dtype"], t["shape"], data[begin:end]))
        pos = end
    assert pos == len(data), "payload not fully indexed"
    return out


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "hex":
        print(build().hex())
    elif cmd == "write":
        open(sys.argv[2], "wb").write(build())
    elif cmd == "check":
        for name, dtype, shape, body in parse(open(sys.argv[2], "rb").read()):
            print(json.dumps(name, ensure_ascii=True), dtype, shape, hashlib.sha256(body).hexdigest())
    else:
        sys.exit(__doc__)
