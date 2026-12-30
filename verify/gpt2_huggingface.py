"""Compare GPT-2 import with Hugging Face's own tokenizer and model.

Needs the published files, transformers and PyTorch, so no required check
depends on it. Start it with verify/published.ps1.

    gpt2_huggingface.py inputs  MODEL_DIR WORK_DIR SHARDS
    gpt2_huggingface.py tokens  MODEL_DIR WORK_DIR SHARDS
    gpt2_huggingface.py logits  MODEL_DIR WORK_DIR SHARDS
"""
import json
import os
import random
import struct
import sys
import unicodedata

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"
if os.environ.get("GLYPHRAFT_HF"):
    sys.path.insert(0, os.environ["GLYPHRAFT_HF"])

import numpy as np  # noqa: E402

LENGTHS = (1, 2, 17, 64, 127, 128)
GROUP = 64
RANDOM_TEXTS = 100_000

PROMPTS = (
    "The history of the printing press begins in",
    "def fibonacci(n):\n    ",
    "In 2019, the caf\u00e9 on 5th Avenue sold 1,234 cups; it\u2019s now",
    "\u041c\u043e\u0441\u043a\u0432\u0430 \u2014 \u0441\u0442\u043e\u043b\u0438\u0446\u0430",
)
PASSAGE = (
    "A small library stood at the edge of the town. Every morning the keeper opened the shutters, "
    "counted the returned books and wrote the number in a ledger. On the first day of March the count "
    "was 214, which was more than she had ever seen. She checked it twice, then sat down and read the "
    "titles aloud. Most of them were about the sea. \"That can't be right,\" she said, but the ledger "
    "agreed, and so did the empty shelves by the window. By noon she had found the reason: a ship had "
    "come into the harbour the night before, and its crew had finished everything they had borrowed. "
    "They wanted more, and they had brought a list that was longer than the ledger itself.\n"
)
EDGES = [
    "", " ", "  ", "\n", " \n ", "\t\tx", "x  ", "x \n\n y", "\u00a0x\u00a0\u00a0y", "\u3000\u3000a",
    "'s't're've'm'll'd", "'S'T'RE", "it's we're I'll they'd", "x's1's!'s '", "''s", " 's", "'\u017f",
    "a1b2 c3", "a\u00b2b\u00aa", "x\u00b2 \u0663\u0664 \u2160\u2161", "e\u0301 \u0915\u094d\u0937", "\U0001f468\u200d\U0001f469\u200d\U0001f467 ok",
    "\r\n\r\n", "\x00\x01\x1f\x7f\x85", "a\u200bb\ufeffc", "$1,000.00!!", "http://x.y/z?a=1&b=2", "a" * 300, " " * 300, "1" * 300,
]


def texts():
    out = [("edge", t) for t in EDGES]
    scalars = [c for c in range(0x110000) if not 0xD800 <= c < 0xE000]
    for i in range(0, len(scalars), GROUP):
        out.append(("scalar", "".join(
            f"a{c}b 1{c}2 {c}{c} !{c}?\n" for c in map(chr, scalars[i:i + GROUP]))))
    rng = random.Random(98)
    pool = (list("abcXYZ019 .,!?'\"-_()\n\t") + ["'s", "'re", "'ll", "  ", "\r\n", " the", " and", "ing", "2024"]
            + [chr(c) for c in (0xA0, 0xAA, 0xB2, 0xBD, 0xE9, 0xDF, 0x301, 0x345, 0x3B1, 0x416, 0x5D0, 0x5B0, 0x627, 0x64B, 0x663,
                                0x915, 0x93F, 0x94D, 0x967, 0xE01, 0xE31, 0x2003, 0x2028, 0x200B, 0x200D, 0x2019, 0x2160, 0x24B6,
                                0x3000, 0x3007, 0x3042, 0x4E2D, 0xAC00, 0xFEFF, 0xFF11, 0x10107, 0x1D7D8, 0x1F600, 0x1F3FD, 0x20000)])
    for _ in range(RANDOM_TEXTS):
        out.append(("random", "".join(rng.choices(pool, k=rng.randint(1, 40)))))
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    for folder, dirs, files in os.walk(root):
        dirs[:] = sorted(d for d in dirs if d not in (".git", ".tools", "runs", "fixtures"))
        for name in sorted(files):
            if name.endswith((".md", ".blood", ".py", ".ps1")):
                with open(os.path.join(folder, name), encoding="utf-8", newline="") as f:
                    out.append(("file", f.read()))
    return out


def tokenizer(model_dir):
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(model_dir).backend_tokenizer
    # GlyphRaft reads "<|endoftext|>" in a document as plain text.
    tok.encode_special_tokens = True
    return tok


def encode(tok, items):
    return [e.ids for e in tok.encode_batch(items, add_special_tokens=False)]


def model(model_dir, dtype):
    from transformers import GPT2LMHeadModel
    return GPT2LMHeadModel.from_pretrained(model_dir, dtype=dtype, attn_implementation="eager").eval()


def inputs(model_dir, work, shards):
    import torch
    items = [t for _, t in texts()]
    for k in range(shards):
        with open(f"{work}/texts-{k}.bin", "wb") as f:
            for t in items[k::shards]:
                b = t.encode("utf-8")
                f.write(struct.pack("<I", len(b)) + b)
    tok = tokenizer(model_dir)
    passage = encode(tok, [PASSAGE * 2])[0]
    rows = [passage[:n] for n in LENGTHS]
    rng = random.Random(7)
    rows.append([rng.randrange(50257) for _ in range(128)])
    m = model(model_dir, torch.float32)
    greedy = []
    for ids in encode(tok, list(PROMPTS)):
        start = len(ids)
        with torch.no_grad():
            while len(ids) < 128:
                ids.append(int(m(torch.tensor([ids])).logits[0, -1].argmax()))
        greedy.append([start, ids])
    json.dump({"rows": rows, "greedy": greedy}, open(f"{work}/ids.json", "w"))
    with open(f"{work}/ids.bin", "wb") as f:
        for ids in rows + [g for _, g in greedy]:
            f.write(struct.pack(f"<I{len(ids)}I", len(ids), *ids))
    print(f"{len(items)} texts, {len(rows) + len(greedy)} sequences")


def records(path):
    data = np.fromfile(path, dtype="<u4")
    at = 0
    while at < len(data):
        n = int(data[at])
        yield data[at + 1:at + 1 + n].tolist()
        at += 1 + n


def compare_tokens(model_dir, work, shards):
    import tokenizers
    import transformers
    print(f"transformers {transformers.__version__}, tokenizers {tokenizers.__version__}, "
          f"Python Unicode {unicodedata.unidata_version}")
    items = texts()
    want = encode(tokenizer(model_dir), [t for _, t in items])
    bad = {"glyphraft": [], "bloodtorch": []}
    seen = 0
    for k in range(shards):
        got = records(f"{work}/tokens-{k}.bin")
        for i in range(k, len(items), shards):
            for name in bad:
                if next(got) != want[i]:
                    bad[name].append(i)
            seen += 1
        if next(got, None) is not None:
            raise SystemExit("Extra records")
    if seen != len(items):
        raise SystemExit("Missing records")
    kinds = {k: sum(1 for x, _ in items if x == k) for k in ("edge", "scalar", "random", "file")}
    print(f"tokens: {sum(map(len, want))} in {len(items)} texts {kinds}")
    for name, rows in bad.items():
        print(f"  {name}: {len(rows)} texts differ", [(items[i][0], i) for i in rows[:10]])
    return bad


def compare_logits(model_dir, work):
    import torch
    spec = json.load(open(f"{work}/ids.json"))
    rows = spec["rows"] + [g for _, g in spec["greedy"]]
    data = np.fromfile(f"{work}/logits.bin", dtype="<f4")
    if data.size != 50257 * sum(map(len, rows)):
        raise SystemExit("Wrong logits size")
    single = model(model_dir, torch.float32)
    double = model(model_dir, torch.float64)
    at, ok = 0, True
    for i, ids in enumerate(rows):
        n = len(ids)
        ours = data[at:at + 50257 * n].reshape(n, 50257).astype(np.float64)
        at += 50257 * n
        with torch.no_grad():
            s = single(torch.tensor([ids])).logits[0].double().numpy()
            d = double(torch.tensor([ids])).logits[0].numpy()
        top = (ours.argmax(1) == d.argmax(1)).sum()
        print(f"  length {n:3}: largest logit {np.abs(d).max():6.1f}, distance to HF f32 {np.abs(ours - s).max():.2e}, "
              f"to HF f64 {np.abs(ours - d).max():.2e} (HF f32 itself {np.abs(s - d).max():.2e}), same best token {top}/{n}")
        if i >= len(spec["rows"]):
            start = spec["greedy"][i - len(spec["rows"])][0]
            same = ours[start - 1:n - 1].argmax(1).tolist() == ids[start:]
            print(f"    greedy continuation of {n - start} tokens: {'same' if same else 'DIFFERENT'}")
            ok &= same
        ok &= top == n and bool(np.abs(ours - d).max() < 1e-2)
    return ok


if __name__ == "__main__":
    command, model_dir, work, shards = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
    if command == "inputs":
        inputs(model_dir, work, shards)
    elif command == "tokens":
        sys.exit(1 if any(compare_tokens(model_dir, work, shards).values()) else 0)
    elif command == "logits":
        sys.exit(0 if compare_logits(model_dir, work) else 1)
    else:
        raise SystemExit(__doc__)
