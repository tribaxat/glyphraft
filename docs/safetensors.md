# Safetensors files

`safetensors.blood` reads and writes [safetensors](https://huggingface.co/docs/safetensors/index) files with fixed limits. A file is untrusted data: it is parsed, never executed or evaluated, and every size and offset is checked before memory is allocated for it.

The format rules below were checked against the official [format section](https://github.com/huggingface/safetensors#format) of the safetensors README and the header validation in the reference reader, [`tensor.rs`](https://github.com/huggingface/safetensors/blob/main/safetensors/src/tensor.rs), on 2026-12-28. Where this package is stricter, the table says so.

## Layout

| Bytes | Content |
| --- | --- |
| 0 to 7 | `N`, the header length, an unsigned 64-bit integer |
| 8 to 8+N-1 | The header: one UTF-8 JSON object, starting with `{` and optionally padded with whitespace |
| 8+N to end | The data buffer |

All integers are **little-endian**. Tensor payloads are little-endian and row-major (C order). Each header key is a tensor name and maps to `{"dtype": D, "shape": [..], "data_offsets": [BEGIN, END]}`. Offsets count bytes from the start of the data buffer and `END` is one past the last byte. The key `__metadata__` is reserved for an object of string keys and string values.

The data buffer must be covered exactly by the tensors, in offset order, with no gap, no overlap and no byte left over. A tensor with a zero axis owns zero bytes and may share an offset. A scalar has shape `[]`.

## Supported dtypes

| Name | Bytes | Name | Bytes |
| --- | ---: | --- | ---: |
| `BOOL`, `U8`, `I8` | 1 | `I32`, `U32`, `F32` | 4 |
| `I16`, `U16`, `F16`, `BF16` | 2 | `I64`, `U64`, `F64` | 8 |

Any other name, including the FP8, FP6 and FP4 formats and lower-case spellings, fails with `UnsupportedDType`. The package copies payload bytes without interpreting them, so a file keeps NaN and infinity values. `Entry.tensor` converts only `F32`.

## Limits

| Limit | Value | Error |
| --- | --- | --- |
| Header length `N` | 16,777,216 bytes (the reference reader allows 100,000,000) | `HeaderLength` |
| Tensor count | 65,536 | `Limit { bound: Tensors }` |
| Tensor name length | 1 to 1,024 UTF-8 bytes after decoding escapes | `Limit { bound: Name }` |
| `__metadata__` key, tensor field and dtype string | At most 1,024 UTF-8 bytes after decoding escapes | `Limit { bound: Name }` |
| Rank | 8 | `Limit { bound: Rank }` |
| One dimension | 4,294,967,296 | `Limit { bound: Dimension }` |
| Data buffer, and so any one tensor | 4,294,967,296 bytes | `Limit { bound: Data }` |
| Metadata entries | 65,536 | `Limit { bound: Tensors }` |

The size of a tensor is the product of its non-zero dimensions times the dtype size. The product is computed by dividing the limit by the running count, so it cannot wrap, and non-zero dimensions are bounded even when another axis is zero. `load` reads at most 8 + 16,777,216 + 4,294,967,296 bytes, so a larger file is refused before it is held in memory.

## Header grammar

The parser accepts only this grammar, which has a fixed nesting depth. Anything else fails at the first misplaced byte, so a header of 100,000 open brackets costs the same as one.

- The header is validated as UTF-8 and must start with `{`. Whitespace (space, tab, line feed, carriage return) is allowed between tokens and after the closing brace.
- Strings support the JSON escapes. `\u` escapes must form valid scalar values, so a lone surrogate is refused. Raw control characters inside strings are refused.
- A number is a non-negative decimal integer with no sign, fraction, exponent or leading zero. A value above 2^64-1 fails with `Number`.
- A tensor object has exactly the keys `dtype`, `shape` and `data_offsets`, once each, in any order. An unknown key is a `Syntax` error and a missing key is `Missing`.
- A repeated tensor name, tensor field, `__metadata__` key or `__metadata__` section fails with `Duplicate`. Names that become equal after unescaping count as repeats.
- Metadata values must be strings.

Stricter than the reference reader: the lower header limit, the name, metadata key and count limits, the dtype set, and the refusal of unknown tensor keys.

## Validation order

`decode` checks, in this order, and allocates payload memory only after the last step.

1. At least 8 bytes (`TooShort`), `N` within the limit (`HeaderLength`), header inside the file (`HeaderTruncated`).
2. UTF-8 (`NotUtf8`), grammar, number range, rank, dimension, name length and tensor count while parsing.
3. Unique, allowed names.
4. For each tensor: `END >= BEGIN` (`Offsets`), `END` within 4 GiB, and `END - BEGIN` equal to the byte size implied by dtype and shape (`ByteLength`).
5. Tensors sorted by `(BEGIN, END)` must start at 0 and each begin where the previous ended (`Overlap` below, `Gap` above).
6. The last end must equal the data buffer length (`Truncated` if the file is shorter, `Trailing` if longer).

The offset arithmetic uses comparisons and one subtraction that is guarded by the previous step, so no addition can overflow.

## Writing

`encode` writes entries in the given order with consecutive offsets and no padding between tensors, because gaps are forbidden. Payloads are therefore not aligned to their element size (a tensor after an odd-sized one can start at any byte); the format does not require it, but a zero-copy reader such as mmap into numpy may copy or warn. It also refuses a summed payload above 4 GiB (`Limit` `Data`) before it allocates, so it never writes a file the reader refuses. Duplicate metadata and tensor names are found by sorting, so the cost stays n log n at the 65,536 entry cap. An empty metadata key is legal in both directions. The header is padded with spaces so the data buffer starts at a multiple of 8 bytes. The writer applies the same name, shape, byte length and size rules as the reader and returns the same error type. `__metadata__` is written first when present.

`save` encodes the whole file in memory and calls `Fs.write_durable` with a stable flush. The standard library writes the bytes to an exclusive sibling file, flushes it, closes it, renames it over the target and flushes the directory. A failure before the rename removes the staged file and leaves the previous file unchanged. If only the last step, the directory flush, fails, `save` returns an `IoError` although the new file is already in place. A process killed outright can leave its staged sibling behind (named like `.m.safetensors.blood-tmp-<pid>-<seed>`, as large as the whole file), but never a partly written target. Nothing removes such files; delete them by hand, since repeated crashes fill the disk.

## API

```text
decode(bytes) -> Safetensors fails SafetensorsError
encode(Safetensors) -> Vec<u8> fails SafetensorsError
load(path) -> Safetensors needs Fs fails SafetensorsError, IoError
save(path, Safetensors) needs Fs fails SafetensorsError, IoError
Entry.tensor(entry) -> bloodtorch.Tensor        F32 only
Entry.from_tensor(name, tensor) -> Entry
```

`Safetensors` holds `entries` in data order and `metadata` in header order. `Entry` holds `name`, `dtype`, `shape` and the raw little-endian `data`.

`package.blood` depends on [BloodTorch](https://github.com/tribaxat/blood-torch) at a pinned commit for `Tensor`. BloodTorch itself needs the `Scheduler` capability, so this package grants it. The format code does not use it.

## Verification

```powershell
pwsh -NoProfile -File bootstrap.ps1      # once, installs the pinned toolchain into .tools
pwsh -NoProfile -File build.ps1          # check and all tests, no Python
pwsh -NoProfile -File verify/reference.ps1   # optional, needs Python 3 standard library
```

- `safetensors_tests.blood` embeds a multi-tensor file produced by `verify/reference.py`, which shares no code with the package. The tests decode it and compare names, dtypes, shapes and payload bytes to a formula, then check that `encode` reproduces it byte for byte.
- The same file holds the negative cases: overlap, gap, truncation, trailing data, duplicate names and keys, unsupported dtypes, shape and length mismatch, header length attacks, invalid UTF-8, deep nesting, huge numbers and limits.
- `safetensors_files_tests.blood` saves to a real temporary directory through a filesystem layer that forwards to the real disk and stops the save at one point: after half of the staged bytes are written, or just before the rename. The previous file must be byte-identical and no staged file may remain.
