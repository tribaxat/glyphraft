"""Independent reference for GPT-2 import tests (Python standard library only).

Usage, from the repository root:
    python -I verify/gpt2_reference.py write      # create fixtures/gpt2-tiny/*
    python -I verify/gpt2_reference.py check      # regenerate in memory and compare
    python -I verify/gpt2_reference.py selftest   # sanity checks of this script

Definition followed (public sources, nothing is shared with the Blood importer):
  * https://github.com/openai/gpt-2/blob/master/src/encoder.py
    bytes_to_unicode, the pre-tokenisation regex and the bpe merge loop.
  * https://github.com/huggingface/transformers/blob/main/src/transformers/models/gpt2/modeling_gpt2.py
    GPT2LMHeadModel layout; Conv1D stores its weight as [in, out], y = x @ W + b.
  * .../gpt2/configuration_gpt2.py for the config keys.
  * https://github.com/huggingface/safetensors (format: u64 LE header size,
    JSON header, raw little-endian data).

All weights come from an integer PRNG plus IEEE + - * so the bytes are the same
on every platform. The golden logits use libm (tanh, exp, sqrt) and are
compared with a 1e-6 tolerance.
"""
import json
import math
import operator
import os
import struct
import sys
import unicodedata
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(os.path.dirname(HERE), "fixtures", "gpt2-tiny")

N_LAYER, N_EMBD, N_HEAD, N_POS = 2, 16, 2, 160
N_MERGES = 60
MODEL_SEED = 5
SEQ_LEN = 128
SHORT_STEPS, LONG_PROMPT, LONG_STEPS = 24, 120, 9
MIN_MARGIN = 0.01
LOGIT_TOL = 1e-6

# ---------------------------------------------------------------- tokenizer


def bytes_to_unicode():
    """OpenAI encoder.py: dict order defines the token IDs 0..255."""
    bs = (list(range(ord("!"), ord("~") + 1)) + list(range(0xA1, 0xAC + 1))
          + list(range(0xAE, 0xFF + 1)))
    cs = bs[:]
    n = 0
    for b in range(256):
        if b not in bs:
            bs.append(b)
            cs.append(256 + n)
            n += 1
    return dict(zip(bs, map(chr, cs)))


BYTE_ENC = bytes_to_unicode()
BYTE_DEC = {c: b for b, c in BYTE_ENC.items()}

# Unicode White_Space property, written out.
WHITE_SPACE = set(
    [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0x85, 0xA0, 0x1680]
    + list(range(0x2000, 0x200A + 1))
    + [0x2028, 0x2029, 0x202F, 0x205F, 0x3000])


def is_ws(c):
    return ord(c) in WHITE_SPACE


def is_l(c):
    return unicodedata.category(c)[0] == "L"


def is_n(c):
    return unicodedata.category(c)[0] == "N"


def is_other(c):
    return not (is_ws(c) or is_l(c) or is_n(c))


def run(text, i, pred):
    while i < len(text) and pred(text[i]):
        i += 1
    return i


def split_text(text):
    """Emulates 's|'t|'re|'ve|'m|'ll|'d| ?\\p{L}+| ?\\p{N}+| ?[^\\s\\p{L}\\p{N}]+|\\s+(?!\\S)|\\s+"""
    out, i, n = [], 0, len(text)
    while i < n:
        if text[i] == "'":
            suf = next((s for s in ("s", "t", "re", "ve", "m", "ll", "d")
                        if text.startswith(s, i + 1)), None)
            if suf:
                out.append(text[i:i + 1 + len(suf)])
                i += 1 + len(suf)
                continue
        s = i + 1 if text[i] == " " else i  # optional single space
        for pred in (is_l, is_n, is_other):
            if s < n and pred(text[s]):
                j = run(text, s, pred)
                break
        else:
            j = run(text, i, is_ws)
            # \s+(?!\S) gives back one char when a non-space follows
            if j < n and j - i >= 2:
                j -= 1
        out.append(text[i:j])
        i = j
    return out


def to_symbols(piece):
    return tuple(BYTE_ENC[b] for b in piece.encode("utf-8"))


def merge_pair(word, pair):
    """Merge every left-to-right occurrence of pair (encoder.py bpe loop)."""
    first, second = pair
    new, i = [], 0
    while i < len(word):
        if i < len(word) - 1 and word[i] == first and word[i + 1] == second:
            new.append(first + second)
            i += 2
        else:
            new.append(word[i])
            i += 1
    return tuple(new)


def bpe(word, ranks):
    while len(word) > 1:
        pairs = set(zip(word, word[1:]))
        best = min(pairs, key=lambda p: ranks.get(p, float("inf")))
        if best not in ranks:
            break
        word = merge_pair(word, best)
    return word


def encode(text, merges, vocab):
    ranks = {tuple(m): r for r, m in enumerate(merges)}
    ids = []
    for piece in split_text(text):
        ids.extend(vocab[t] for t in bpe(to_symbols(piece), ranks))
    return ids


# ------------------------------------------------------------ BPE training

# Original text, public domain by construction. Repetition drives the merges.
TRAIN_SENTENCES = [
    ("The fox and the hen went to the market in the morning.", 6),
    ("They're sure we'll win, and she'll say that you're wrong; I'm not sure.", 5),
    ("He'd say it's the best caf\u00e9 in the town, and they've said so too.", 6),
    ("The na\u00efve student ate a caf\u00e9 pastry at the caf\u00e9 in 2024.", 5),
    ("In 2024 and 2025 and 2026 the number 2024 was 1000.", 5),
    ("The \u00e9lite had \u00e9lan in the \u00e9t\u00e9, and the r\u00e9sum\u00e9 was \u00e9tonnant.", 6),
    ("The hen said the fox was there, and the fox said the hen was not.", 5),
    ("There are three things that the town has: the market, the hall, the mill.", 4),
]
TRAIN_TEXT = " ".join(s for s, k in TRAIN_SENTENCES for _ in range(k))


def train_merges(text, count):
    words = Counter(to_symbols(p) for p in split_text(text))
    merges = []
    for _ in range(count):
        pairs = Counter()
        for w, c in words.items():
            for p in zip(w, w[1:]):
                pairs[p] += c
        best = min(pairs, key=lambda p: (-pairs[p], p))  # ties: smallest pair
        merges.append(best)
        words = _merged(words, best)
    return merges


def _merged(words, best):
    out = Counter()
    for w, c in words.items():
        out[merge_pair(w, best)] += c
    return out


def build_vocab(merges):
    vocab = {c: i for i, c in enumerate(BYTE_ENC.values())}
    for a, b in merges:
        vocab[a + b] = len(vocab)
    vocab["<|endoftext|>"] = len(vocab)
    return vocab


def token_bytes(tok):
    return bytes(BYTE_DEC[c] for c in tok)


def validate_merges(merges, vocab):
    toks = [a + b for a, b in merges]
    assert len(set(toks)) == len(toks), "duplicate merge products"
    assert any(t.startswith("\u0120") and len(t) > 1 for t in toks), "no space merge"
    assert any(t.startswith("'") and len(t) > 1 for t in toks), "no contraction merge"
    assert any(all(c.isdigit() for c in t.lstrip("\u0120")) for t in toks), "no digit merge"
    nonascii = False
    for t in toks:
        try:
            s = token_bytes(t).decode("utf-8")
        except UnicodeDecodeError:
            continue
        nonascii |= len(s) == 1 and ord(s) > 127 and is_l(s)
    assert nonascii, "no merge joining a non-ASCII letter"
    assert any(a in vocab and len(a) > 1 for a, b in merges) or any(
        len(b) > 1 for a, b in merges), "no merge built from merges"


# --------------------------------------------------------------- test cases

LONG_WORD = "".join(chr(97 + (i * 7 + i // 26) % 26) for i in range(320))


def coverage_text(merges):
    """Every merge product that is valid UTF-8 as its own line; a letter that
    ends a byte-level merge ("af" + first byte of e-acute) needs a different
    continuation byte, hence the e-grave words."""
    lines = []
    for a, b in merges:
        try:
            lines.append(token_bytes(a + b).decode("utf-8"))
        except UnicodeDecodeError:
            pass
    return "\n".join(lines + ["caf\u00e8 af\u00e8"])


def class_edges():
    """The first and last code point of each run of one class. The Unicode 3.2
    database in the standard library picks them, so every Python agrees."""
    old = unicodedata.ucd_3_2_0

    def kind(category, c):
        if category in ("Cn", "Cs", "Co"):
            return None
        return "S" if is_ws(chr(c)) else category[0] if category[0] in "LN" else "O"

    kinds = [kind(old.category(chr(c)), c) for c in range(0x110000)] + [None]
    return "".join(
        chr(c) for c in range(0x110000)
        if kinds[c] and (kinds[c] != kinds[c - 1] or kinds[c] != kinds[c + 1])
        and kinds[c] == kind(unicodedata.category(chr(c)), c))


def token_cases(merges, vocab):
    texts = [
        "", "hello", "Hello, world!",
        "The quick brown fox jumps over the lazy dog.",
        "I'm", "don't", "they're", "we've", "she'll", "he'd", "it's", "'s and 't",
        "I'm sure they're fine; we've seen it's what he'd say and you'll see.",
        "DON'T", "I'M", "THEY'RE", "WE'VE", "SHE'LL", "HE'D", "IT'S",
        "'llama", "'really", "'sa", "'dog", "'vet", "don''t", "o'clock",
        "rock 'n' roll", "the dog 's", "x 'll",
        " hello", "  hello", "      hello", "hello ", "hello  ", "hello      ",
        "a  b", "a     b", " ", "  ", "          ",
        "\thello", "hello\tworld", "a\r\nb", "a\r\n\r\nb", "a\n\nb",
        " \t hello", "\n hello", "x\n  y", "end\n", "end \n", "end\r\n",
        "a \t \n b", "a\x0b\x0cb",
        "a\u00a0b", "\u00a0\u00a0x", "a\u0085b", "a\u2003\u2003b",
        "\u3000\u65e5\u672c\u8a9e\u3000", "a\u00a0 b",
        "a\u200bb", "\ufeffhello", "hello\u200b world",
        "\x00", "a\x00b", "\x1c\x1d\x1e\x1f", "a\x1fb", "\x7f", "x\x7fy", "\x1c a",
        "e\u0301", "caf\u00e9", "cafe\u0301 au lait",
        "\u0939\u093f\u0928\u094d\u0926\u0940",
        "\u0928\u092e\u0938\u094d\u0924\u0947 \u0926\u0941\u0928\u093f\u092f\u093e",
        "abc\u0663\u0664\u0665def", "12\u0663\u0664", " \u0663\u0664\u0665 x",
        "x2", "2024", "in 2024 and 2025", "3.14159", "1,000,000",
        "x\u00b2", "\u00bd cup", "\u2167 and \u2160", "\u24b6", "\u24b6\u24b7 b",
        "\u65e5\u672c\u8a9e\u306e\u30c6\u30ad\u30b9\u30c8\u3067\u3059",
        "\u4f60\u597d\u4e16\u754c", "\ud55c\uad6d\uc5b4",
        "family \U0001F468\u200d\U0001F469\u200d\U0001F467 ok",
        "thumbs \U0001F44D\U0001F3FD!", "\U0001F600",
        "Wait... what?!", "a-b_c", "((x))", "$%&*+=", "<|endoftext|>",
        " <|endoftext|> ", "hello<|endoftext|>world",
        LONG_WORD, " " + LONG_WORD,
        TRAIN_TEXT, class_edges(), coverage_text(merges),
    ]
    for t in texts:  # Unicode 15 or earlier, assigned
        for c in t:
            assert unicodedata.category(c) != "Cn", hex(ord(c))
    cases = [{"text": t, "pieces": [len(p.encode("utf-8")) for p in split_text(t)],
              "ids": encode(t, merges, vocab)} for t in texts]
    used = set(cases[-1]["ids"])
    missing = [t for t, i in vocab.items() if 256 <= i < len(vocab) - 1 and i not in used]
    assert not missing, "merges not used by the coverage case: %r" % missing
    return cases


# -------------------------------------------------------------------- model


class Rng:
    """splitmix64; uniform in [0,1) from 24 bits, exact in binary floating point."""

    def __init__(self, seed):
        self.s = seed & (2**64 - 1)

    def next(self):
        m = 2**64 - 1
        self.s = (self.s + 0x9E3779B97F4A7C15) & m
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & m
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & m
        return z ^ (z >> 31)

    def normal(self):  # Irwin-Hall: sum of 12 uniforms minus 6, std 1
        return sum((self.next() >> 40) * 2.0**-24 for _ in range(12)) - 6.0


def f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def tensor_specs(vocab_size):
    E, F = N_EMBD, 4 * N_EMBD
    # name: (shape, mean, std)
    s = {"transformer.wte.weight": ([vocab_size, E], 0, 0.5),
         "transformer.wpe.weight": ([N_POS, E], 0, 0.3),
         "transformer.ln_f.weight": ([E], 1, 0.15),
         "transformer.ln_f.bias": ([E], 0, 0.1)}
    for n in range(N_LAYER):
        p = "transformer.h.%d." % n
        s.update({
            p + "ln_1.weight": ([E], 1, 0.15), p + "ln_1.bias": ([E], 0, 0.1),
            p + "attn.c_attn.weight": ([E, 3 * E], 0, 0.3),
            p + "attn.c_attn.bias": ([3 * E], 0, 0.2),
            p + "attn.c_proj.weight": ([E, E], 0, 0.3),
            p + "attn.c_proj.bias": ([E], 0, 0.2),
            p + "ln_2.weight": ([E], 1, 0.15), p + "ln_2.bias": ([E], 0, 0.1),
            p + "mlp.c_fc.weight": ([E, F], 0, 0.6),
            p + "mlp.c_fc.bias": ([F], 0, 0.3),
            p + "mlp.c_proj.weight": ([F, E], 0, 0.4),
            p + "mlp.c_proj.bias": ([E], 0, 0.2)})
    return s


def make_weights(vocab_size):
    """name -> flat list of F32-rounded floats (as stored in the file)."""
    rng = Rng(MODEL_SEED)
    w = {}
    for name, (shape, mean, std) in sorted(tensor_specs(vocab_size).items()):
        count = math.prod(shape)
        w[name] = [f32(mean + std * rng.normal()) for _ in range(count)]
    return w


def rows(flat, ncols):
    return [flat[i:i + ncols] for i in range(0, len(flat), ncols)]


def dot(a, b):
    return sum(map(operator.mul, a, b))


def linear(x, W, b, transpose=False, use_bias=True):
    """Conv1D: y = x @ W + b, W is [in, out]. transpose=True is the wrong reading."""
    cols = W if transpose else list(zip(*W))
    return [[dot(r, c) + (bb if use_bias else 0.0) for c, bb in zip(cols, b)] for r in x]


def layer_norm(x, w, b, off=False):
    if off:
        return [r[:] for r in x]
    out = []
    for r in x:
        m = sum(r) / len(r)
        v = sum((t - m) ** 2 for t in r) / len(r)
        inv = 1.0 / math.sqrt(v + 1e-5)
        out.append([(t - m) * inv * g + bb for t, g, bb in zip(r, w, b)])
    return out


def gelu_new(x):
    return 0.5 * x * (1.0 + math.tanh(math.sqrt(2.0 / math.pi) * (x + 0.044715 * x ** 3)))


def gelu_exact(x):
    return 0.5 * x * (1.0 + math.erf(x / math.sqrt(2.0)))


def softmax(v):
    m = max(v)
    e = [math.exp(t - m) for t in v]
    s = sum(e)
    return [t / s for t in e]


def forward(W, ids, last_only=False, **flaw):
    """float64 GPT2LMHeadModel forward. `flaw` switches off one detail (selftest)."""
    E, H = N_EMBD, N_HEAD
    hd = E // H
    wte = rows(W["transformer.wte.weight"], E)
    wpe = rows(W["transformer.wpe.weight"], E)
    x = [[a + b for a, b in zip(wte[t], wpe[0 if flaw.get("no_pos") else i])]
         for i, t in enumerate(ids)]
    T = len(ids)
    scale = 1.0 if flaw.get("no_scale") else 1.0 / math.sqrt(hd)
    gelu = gelu_exact if flaw.get("exact_gelu") else gelu_new
    ub = not flaw.get("no_bias")
    for n in range(N_LAYER):
        p = "transformer.h.%d." % n
        g = lambda k: W[p + k]
        h = layer_norm(x, g("ln_1.weight"), g("ln_1.bias"), flaw.get("no_ln"))
        qkv = linear(h, rows(g("attn.c_attn.weight"), 3 * E), g("attn.c_attn.bias"), use_bias=ub)
        merged = [[0.0] * E for _ in range(T)]
        for hh in range(H):
            o = hh * hd
            for i in range(T):
                q = qkv[i][o:o + hd]
                sc = [dot(q, qkv[j][E + o:E + o + hd]) * scale for j in range(i + 1)]
                pr = softmax(sc)
                for d in range(hd):
                    merged[i][o + d] = sum(pr[j] * qkv[j][2 * E + o + d] for j in range(i + 1))
        a = linear(merged, rows(g("attn.c_proj.weight"), E), g("attn.c_proj.bias"),
                   transpose=flaw.get("untransposed_proj", False), use_bias=ub)
        x = [[u + v for u, v in zip(r, s)] for r, s in zip(x, a)]
        h = layer_norm(x, g("ln_2.weight"), g("ln_2.bias"), flaw.get("no_ln"))
        f = linear(h, rows(g("mlp.c_fc.weight"), 4 * E), g("mlp.c_fc.bias"), use_bias=ub)
        f = [[gelu(t) for t in r] for r in f]
        m = linear(f, rows(g("mlp.c_proj.weight"), E), g("mlp.c_proj.bias"), use_bias=ub)
        x = [[u + v for u, v in zip(r, s)] for r, s in zip(x, m)]
    x = layer_norm(x, W["transformer.ln_f.weight"], W["transformer.ln_f.bias"], flaw.get("no_ln"))
    if last_only:
        x = x[-1:]
    return [[dot(r, e) for e in wte] for r in x]


def greedy(W, prompt, steps):
    seq, margins = list(prompt), []
    for _ in range(steps):
        row = forward(W, seq, last_only=True)[0]
        order = sorted(range(len(row)), key=lambda i: -row[i])
        margins.append(row[order[0]] - row[order[1]])
        seq.append(order[0])
    return seq[len(prompt):], min(margins)


# --------------------------------------------------------------- safetensors


def st_pack(items, metadata=None):
    """items: list of (name, dtype, shape, data bytes), written in the given order."""
    header, off = {}, 0
    if metadata:
        header["__metadata__"] = metadata
    for name, dt, shape, data in items:
        header[name] = {"dtype": dt, "shape": shape, "data_offsets": [off, off + len(data)]}
        off += len(data)
    h = json.dumps(header, separators=(",", ":"), ensure_ascii=True).encode("ascii")
    h += b" " * (-len(h) % 8)
    return struct.pack("<Q", len(h)) + h + b"".join(i[3] for i in items)


def st_unpack(blob):
    (n,) = struct.unpack("<Q", blob[:8])
    header = json.loads(blob[8:8 + n])
    body = blob[8 + n:]
    header.pop("__metadata__", None)
    return blob[:8 + n], {k: (v["dtype"], v["shape"], body[v["data_offsets"][0]:v["data_offsets"][1]])
                          for k, v in header.items()}


def f32_bytes(vals):
    return struct.pack("<%df" % len(vals), *vals)


def i64_bytes(vals):
    return struct.pack("<%dq" % len(vals), *vals)


# ------------------------------------------------------------------- build


def js(obj, **kw):
    return (json.dumps(obj, ensure_ascii=True, **kw) + "\n").encode("ascii")


def build_config(vocab_size):
    eot = vocab_size - 1
    cfg = {
        "activation_function": "gelu_new", "architectures": ["GPT2LMHeadModel"],
        "attn_pdrop": 0.1, "bos_token_id": eot, "embd_pdrop": 0.1, "eos_token_id": eot,
        "initializer_range": 0.02, "layer_norm_epsilon": 1e-05, "model_type": "gpt2",
        "n_ctx": N_POS, "n_embd": N_EMBD, "n_head": N_HEAD, "n_inner": None,
        "n_layer": N_LAYER, "n_positions": N_POS, "reorder_and_upcast_attn": False,
        "resid_pdrop": 0.1, "scale_attn_by_inverse_layer_idx": False,
        "scale_attn_weights": True, "summary_activation": None,
        "summary_first_dropout": 0.1, "summary_proj_to_labels": True,
        "summary_type": "cls_index", "summary_use_proj": True,
        "task_specific_params": {"text-generation": {"do_sample": True, "max_length": 50}},
        "tie_word_embeddings": True, "transformers_version": "4.40.0",
        "use_cache": True, "vocab_size": vocab_size}
    return js(cfg, indent=2, sort_keys=True)


def build_model(W, vocab_size):
    items = []
    for name, (shape, _, _) in tensor_specs(vocab_size).items():
        items.append((name, "F32", shape, f32_bytes(W[name])))
    mask = b"".join(b"\x01" * (i + 1) + b"\x00" * (N_POS - i - 1) for i in range(N_POS))
    for n in range(N_LAYER):
        items.append(("transformer.h.%d.attn.bias" % n, "BOOL", [1, 1, N_POS, N_POS], mask))
    items.sort(key=lambda t: t[0])
    return st_pack(items, {"format": "pt"})


def golden_inputs(merges, vocab):
    eot = vocab["<|endoftext|>"]
    a = encode("The fox and the hen went to the caf\u00e9 in 2024, and they'll say it's fine.",
               merges, vocab)
    b = encode(" Na\u00efve students 2025 ate 1000 pastries; we've seen the town hall.", merges, vocab)
    c = encode(" The market is not there, he'd say, and the mill is. " * 6, merges, vocab)
    ids = (a + [eot] + b + c)[:SEQ_LEN]
    assert len(ids) == SEQ_LEN and eot in ids
    assert any(i < 256 for i in ids) and any(256 <= i < eot for i in ids)
    return ids


def build_golden(W, merges, vocab):
    eot = vocab["<|endoftext|>"]
    ids = golden_inputs(merges, vocab)
    logits = forward(W, ids)
    short, m1 = greedy(W, [eot], SHORT_STEPS)
    prompt_long = ids[:LONG_PROMPT]
    long_, m2 = greedy(W, prompt_long, LONG_STEPS)
    assert min(m1, m2) >= MIN_MARGIN, "greedy margin %g too small; change MODEL_SEED" % min(m1, m2)
    assert len(set(short)) > 3 and len(set(long_)) > 3, "degenerate greedy continuation"
    flat = [f32(v) for r in logits for v in r]
    items = [("greedy.long", "I64", [LONG_STEPS], i64_bytes(long_)),
             ("greedy.short", "I64", [SHORT_STEPS], i64_bytes(short)),
             ("ids", "I64", [SEQ_LEN], i64_bytes(ids)),
             ("logits", "F32", [SEQ_LEN, len(vocab)], f32_bytes(flat)),
             ("prompt.long", "I64", [LONG_PROMPT], i64_bytes(prompt_long)),
             ("prompt.short", "I64", [1], i64_bytes([eot]))]
    return st_pack(items), min(m1, m2), max(abs(v) for v in flat)


def build_all():
    merges = train_merges(TRAIN_TEXT, N_MERGES)
    vocab = build_vocab(merges)
    validate_merges(merges, vocab)
    vs = len(vocab)
    assert vs == 256 + N_MERGES + 1
    W = make_weights(vs)
    assert all(math.isfinite(v) for t in W.values() for v in t)
    golden, margin, maxlogit = build_golden(W, merges, vocab)
    files = {
        "config.json": build_config(vs),
        "vocab.json": js(vocab, separators=(",", ":")),
        "merges.txt": ("#version: 0.2\n" + "".join("%s %s\n" % m for m in merges)).encode("utf-8"),
        "model.safetensors": build_model(W, vs),
        "golden.safetensors": golden,
        "tokens.json": ("[\n" + ",\n".join(
            json.dumps(c, ensure_ascii=True) for c in token_cases(merges, vocab)) + "\n]\n").encode("ascii"),
    }
    return files, margin, maxlogit


# ----------------------------------------------------------------- commands


def cmd_write(out=OUT_DIR):
    files, margin, maxlogit = build_all()
    os.makedirs(out, exist_ok=True)
    for name, data in files.items():
        with open(os.path.join(out, name), "wb") as f:
            f.write(data)
        print("wrote %-20s %8d bytes" % (name, len(data)))
    print("min greedy margin %.4f, max |logit| %.3f" % (margin, maxlogit))


def compare_golden(old, new):
    ho, to = st_unpack(old)
    hn, tn = st_unpack(new)
    errs = []
    if ho != hn:
        errs.append("golden.safetensors: header differs")
    for k in tn:
        if k not in to:
            errs.append("golden.safetensors: missing tensor " + k)
        elif k == "logits":
            a = struct.unpack("<%df" % (len(to[k][2]) // 4), to[k][2])
            b = struct.unpack("<%df" % (len(tn[k][2]) // 4), tn[k][2])
            worst = max(abs(x - y) for x, y in zip(a, b)) if len(a) == len(b) else math.inf
            if not worst <= LOGIT_TOL:  # also catches NaN
                errs.append("golden logits differ by %g (tolerance %g)" % (worst, LOGIT_TOL))
        elif to[k] != tn[k]:
            errs.append("golden tensor %s differs" % k)
    return errs


def cmd_check(out=OUT_DIR):
    files, _, _ = build_all()
    errs = []
    for name, data in files.items():
        try:
            with open(os.path.join(out, name), "rb") as f:
                old = f.read()
        except OSError as e:
            errs.append("%s: cannot read (%s)" % (name, e))
            continue
        if name == "golden.safetensors":
            try:
                errs += compare_golden(old, data)
            except Exception as e:  # malformed file
                errs.append("golden.safetensors: unreadable (%s)" % e)
        elif old != data:
            errs.append("%s differs from the regenerated bytes (%d vs %d bytes)" % (name, len(old), len(data)))
    if errs:
        print("FAIL: fixtures differ from verify/gpt2_reference.py:\n  " + "\n  ".join(errs))
        return 1
    print("ok: %d files match" % len(files))
    return 0


def cmd_selftest():
    import tempfile
    merges = train_merges(TRAIN_TEXT, N_MERGES)
    vocab = build_vocab(merges)
    # hand-computed: '!' is ID 0, so h=104-33, e=101-33, l=108-33, o=111-33
    assert encode("hello", [], vocab) == [71, 68, 75, 75, 78]
    assert encode(" to", [("\u0120", "t")], build_vocab([("\u0120", "t")])) == [256, 78]
    assert vocab["\u0120"] == 220 and vocab["\u010a"] == 198  # known GPT-2 IDs
    assert split_text("a  b") == ["a", " ", " b"]
    assert split_text("don't DON'T") == ["don", "'t", " DON", "'", "T"]
    assert split_text("'llama 'really") == ["'ll", "ama", " '", "really"]
    assert split_text("e\u0301") == ["e", "\u0301"]
    assert split_text("hi \n") == ["hi", " \n"] and split_text("a\n\nb") == ["a", "\n", "\n", "b"]
    W = make_weights(len(vocab))
    ids = golden_inputs(merges, vocab)
    base = forward(W, ids)
    alt = forward(W, ids[:-1] + [(ids[-1] + 5) % len(vocab)])
    assert base[:-1] == alt[:-1] and base[-1] != alt[-1], "not causal"
    print("causality ok, hand cases ok")
    for flaw in ("untransposed_proj", "no_bias", "no_pos", "no_ln", "exact_gelu", "no_scale"):
        d = max(abs(a - b) for r, s in zip(base, forward(W, ids, **{flaw: True})) for a, b in zip(r, s))
        print("  max |dlogit| with %-18s %.4f" % (flaw, d))
        assert d > (0.01 if flaw == "untransposed_proj" else 1e-3), flaw
    with tempfile.TemporaryDirectory() as d:
        cmd_write(d)
        assert cmd_check(d) == 0
        p = os.path.join(d, "model.safetensors")
        blob = bytearray(open(p, "rb").read())
        blob[-1] ^= 1
        open(p, "wb").write(blob)
        assert cmd_check(d) == 1
    print("selftest ok")


def main(argv):
    cmds = {"write": cmd_write, "check": cmd_check, "selftest": cmd_selftest}
    if len(argv) != 2 or argv[1] not in cmds:
        print(__doc__)
        return 2
    return cmds[argv[1]]() or 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
