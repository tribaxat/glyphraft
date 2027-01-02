# Interchange identity fixtures

The four `interchange identity` tests in [interchange_tests.blood](../interchange_tests.blood)
generate two CPU models in memory. Both have two layers, width 64, two heads,
260 tokens and a context of 128. They require no model download, Python or
PyTorch. Use `identity_parameters()` with either of these inputs.

- `identity_source(p,false)` builds the [GPT-2](gpt2.md) configuration, vocabulary,
  merges and 28 [safetensors](safetensors.md) entries. `parse_source` in
  [gpt2_tests.blood](../gpt2_tests.blood) imports them through `Gpt2.parse`.
  BloodTorch reads the resulting BTP1 model. A separate JSON and byte reader checks every exported
  name, F32 shape, span and payload against the generated entries.
- `identity_checkpoint(p)` builds a rotary BloodTorch checkpoint using the same
  parameters up to the position table. The independent reader in
  [gguf_tests.blood](../gguf_tests.blood) checks all 28 [GGUF](gguf.md#layout)
  tensors, including the second copy of the tied table and the query and key
  row permutation. `check_gguf_merged_tokens` checks the token texts, types,
  ranked merges, boundary IDs and BloodTorch pre-split metadata.

## Expected fingerprints

CRC32 covers little-endian 32-bit words. The tokenizer fingerprint identifies
the native byte alphabet's extension. The tests check file numbering and
segmentation separately. The weight fingerprints use native F32 bits before
any file permutation. All IDs, shapes, parameter bits and greedy choices must
match exactly. Nonfinite logits fail a continuation probe.

| Input | Words in order | Expected CRC32 |
| --- | --- | --- |
| Tokenizer | Vocabulary size, boundary ID, then left and right IDs in merge order, `260 256 97 98 257 99 32 258` | `aeec6f05` |
| Shared weights | 116,736 parameters through the final norm | `fb7fad42` |
| GPT-2 weights | Shared weights followed by 128 rows of 64 learned positions | `5faa6784` |

The byte IDs are 0 through 255. The control token is 256. Merges give
`ab`, `abc` and ` abc` IDs 257, 258 and 259. In the GPT-2 files the control
token is 259 and the three merges are 256 through 258. The text cases include
empty input, composed and combining accents, an emoji, repeated spaces, a tab,
CRLF, trailing space and literal `<|endoftext|>`. The literal yields 13 ordinary
IDs. For [GGUF with merges](gguf.md#bpe-merges), pass native IDs. The tests
run inference on the two native states and inspect the GGUF bytes independently.
They make no claim about llama.cpp tokenizing typed text.

## Positions and continuations

Parameter `i` starts with bits `0x30000000 + i`. Four distinct values make
the next token predictable. In channel zero the embeddings of 97 and 259
are −1 and +1, the final norm gain is −2 and learned position 127 adds +2.
Start with the indicated number of copies of ID 259, then append each greedy
choice before predicting the next.

| Prompt length | Zero-based prediction rows | Rotary IDs | Learned-position IDs |
| --- | --- | --- | --- |
| 1 | 0, 1 | 97, 259 | 97, 259 |
| 127 | 126, 127 | 97, 259 | 97, 97 |
| 128 | 127 | 97 | 97 |

The full prompt ends with 259 at row 127. The two-step probe reaches that
row with 97 instead, exposing the effect of the learned position.

The controls require `Unmapped` for two norm tensors reading the same range,
`TokenId` for a repeated file ID and `Checkpoint` for a one-byte truncation.
Skipping a square transpose must change the weight fingerprint and move a
known element. Replacing the third merge must change the tokenizer fingerprint
and the IDs for ` abc`. Empty prompts, 129-token prompts, zero steps and
continuations that would read past row 127 must stop before inference.

## CPU verification

To reproduce the checks, run these from the checkout root after the
[Blood session setup](../AGENTS.md#commands). The first runs every test of the
package, the second lists the tests, and the third runs the four identity tests.

```powershell
pwsh -NoProfile -File build.ps1
.tools\bin\blood.exe test --list
.tools\bin\blood.exe test -k "interchange identity"
```

**Recorded run, 2 January 2027.** GlyphRaft
`a47ade3e690fad3f836951630b5bfcb73f135cd9`, BloodTorch v0.6.2, CPU only. Two
runs of the coordinator covered identity tests, and neither had a failed test.
Only the first is a command of the block above:

- `pwsh -NoProfile -File build.ps1`, exit 0:
  `ok listed=0 picked=125 executed=125 passed=125 failed=0 skipped=0 refused=0`.
  It runs every test of the package, so the four tests above and their
  fingerprints, IDs and controls are part of this count.
- The coordinator's own script `focused-tests.ps1`, not in this repository,
  for the tests that the work on
  [#24](https://github.com/tribaxat/glyphraft/issues/24) added or changed, exit 0:
  `ok listed=0 picked=34 executed=34 passed=34 failed=0 skipped=0 refused=0`.
  Its selection holds one identity test, `interchange identity covers the rotary
  checkpoint and GGUF token and tensor tables`. The other three ran only in
  `build.ps1`.

The counts above come from these two runs. To run only the four identity
tests, use the command with `-k "interchange identity"`.

Every identity check is exact, so no tolerance applies. The
[GGUF guide](gguf.md#consent) has the full record of this revision with the
system, the other fixtures and the comparison with llama.cpp.
