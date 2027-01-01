// Comparison program for verify/gguf.ps1. It links llama.cpp and is not part of GlyphRaft.
//
//   llama_logits MODEL IDS LOGITS LAST PROMPT STEPS GREEDY [KV [FLASH [DEVICE [UBATCH]]]]
//
// Reads token IDs, one per line, from IDS and processes them in one batch, split into micro-batches of
// UBATCH tokens when given (default: one), to show whether the micro-batch size moves the logits. Writes the
// logits of every position to LOGITS as little-endian float32, position by position.
// For each of the lengths 1, 2, 127, 128 and all IDs that fits and is longer than the
// one before, processes that many IDs in a new context and writes the logits of its
// last position to LAST, in that order.
// Then processes the first PROMPT IDs again in a new context, continues them greedily
// for STEPS tokens, the lowest ID winning a tie, and writes the chosen IDs to GREEDY.
// Without the optional arguments flash attention is off, so attention takes the plain softmax
// path, and the K and V caches hold FP32. llama.cpp's default F16 caches round keys, queries and
// values. The optional arguments change that:
//   KV      f32, f16, or default (leave llama.cpp's own choice)
//   FLASH   off, on, auto, or default (leave llama.cpp's own choice)
//   DEVICE  default (no device is chosen), cpu (no GPU, no offload), or a part of a GPU device name such as Vulkan0, CUDA0 or MTL0:
//           every layer runs on the first device that matches, and the program fails if none does.
// UBATCH is the micro-batch size of the batch of all positions.
// With DEVICE it prints device NAME | DESCRIPTION for the device that runs the model.
#include "llama.h"

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <vector>

static int fail(const char * message) {
    std::fprintf(stderr, "llama_logits: %s\n", message);
    return 1;
}

static std::string kv = "f32";
static std::string flash = "off";

static llama_context * make_context(llama_model * model, int n, int ubatch = 0) {
    llama_context_params p = llama_context_default_params();
    p.n_ctx = n;
    p.n_batch = n;
    p.n_ubatch = ubatch > 0 && ubatch < n ? ubatch : n;
    p.n_threads = 4;
    p.n_threads_batch = 4;
    if (flash != "default") {
        p.flash_attn_type = flash == "on" ? LLAMA_FLASH_ATTN_TYPE_ENABLED : flash == "auto" ? LLAMA_FLASH_ATTN_TYPE_AUTO : LLAMA_FLASH_ATTN_TYPE_DISABLED;
    }
    if (kv != "default") {
        p.type_k = kv == "f16" ? GGML_TYPE_F16 : GGML_TYPE_F32;
        p.type_v = p.type_k;
    }
    p.no_perf = true;
    return llama_init_from_model(model, p);
}

// Processes ids[from..to) at positions from..to, with logits for each. Returns the
// batch index of every token, or an empty vector on failure.
static std::vector<int32_t> process(llama_context * ctx, const std::vector<llama_token> & ids, size_t from, size_t to) {
    std::vector<int32_t> at;
    llama_batch_ext * batch = llama_batch_ext_init(ctx);
    for (size_t i = from; i < to; i++) {
        const int32_t k = llama_batch_ext_add_token(batch, 0, ids[i]);
        const llama_pos pos = (llama_pos) i;
        if (k < 0 || !llama_batch_ext_set_pos(batch, k, &pos) || !llama_batch_ext_set_output_logits(batch, k, true)) {
            llama_batch_ext_free(batch);
            return {};
        }
        at.push_back(k);
    }
    const int32_t status = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch);
    llama_batch_ext_free(batch);
    if (status != 0) { return {}; }
    return at;
}

int main(int argc, char ** argv) {
    if (argc < 8 || argc > 12) { return fail("usage: llama_logits MODEL IDS LOGITS LAST PROMPT STEPS GREEDY [KV [FLASH [DEVICE [UBATCH]]]]"); }
    if (argc > 8) { kv = argv[8]; }
    if (argc > 9) { flash = argv[9]; }
    const std::string where = argc > 10 && std::string(argv[10]) != "default" ? argv[10] : "";
    const int ubatch = argc > 11 ? (int) std::strtol(argv[11], nullptr, 10) : 0;
    if ((kv != "f32" && kv != "f16" && kv != "default") || (flash != "off" && flash != "on" && flash != "auto" && flash != "default")) { return fail("bad KV or FLASH"); }
    std::vector<llama_token> ids;
    {
        std::ifstream in(argv[2]);
        long long id;
        while (in >> id) { ids.push_back((llama_token) id); }
    }
    const long prompt = std::strtol(argv[5], nullptr, 10);
    const long steps = std::strtol(argv[6], nullptr, 10);
    if (ids.empty() || prompt < 1 || prompt > (long) ids.size() || steps < 1) { return fail("bad IDS, PROMPT or STEPS"); }

    llama_backend_init();
    llama_model_params mp = llama_model_default_params();
    ggml_backend_dev_t chosen[2] = {nullptr, nullptr};
    if (!where.empty()) {
        for (size_t i = 0; i < ggml_backend_dev_count(); i++) {
            ggml_backend_dev_t d = ggml_backend_dev_get(i);
            const bool gpu = ggml_backend_dev_type(d) == GGML_BACKEND_DEVICE_TYPE_GPU || ggml_backend_dev_type(d) == GGML_BACKEND_DEVICE_TYPE_IGPU;
            const bool cpu = ggml_backend_dev_type(d) == GGML_BACKEND_DEVICE_TYPE_CPU;
            if (where == "cpu" ? cpu : (gpu && std::string(ggml_backend_dev_name(d)).find(where) != std::string::npos)) { chosen[0] = d; break; }
        }
        if (!chosen[0]) { return fail("no device matches DEVICE"); }
        mp.devices = chosen;
        mp.n_gpu_layers = where == "cpu" ? 0 : 999;
        mp.main_gpu = 0;
        std::printf("device %s | %s\n", ggml_backend_dev_name(chosen[0]), ggml_backend_dev_description(chosen[0]));
        std::fflush(stdout);
    }
    llama_model * model = llama_model_load_from_file(argv[1], mp);
    if (!model) { return fail("model refused"); }
    const int32_t vocab = llama_vocab_n_tokens(llama_model_get_vocab(model));

    llama_context * ctx = make_context(model, (int) ids.size(), ubatch);
    if (!ctx) { return fail("context refused"); }
    const std::vector<int32_t> at = process(ctx, ids, 0, ids.size());
    if (at.size() != ids.size()) { return fail("batch refused"); }
    std::FILE * out = std::fopen(argv[3], "wb");
    if (!out) { return fail("cannot write LOGITS"); }
    for (int32_t k : at) {
        const float * row = llama_get_logits_ith(ctx, k);
        if (!row || std::fwrite(row, sizeof(float), (size_t) vocab, out) != (size_t) vocab) { return fail("logits missing"); }
    }
    std::fclose(out);
    llama_free(ctx);

    std::FILE * ends = std::fopen(argv[4], "wb");
    if (!ends) { return fail("cannot write LAST"); }
    std::vector<size_t> lengths;
    for (size_t n : {(size_t) 1, (size_t) 2, (size_t) 127, (size_t) 128, ids.size()}) {
        if (n <= ids.size() && (lengths.empty() || n > lengths.back())) { lengths.push_back(n); }
    }
    for (size_t n : lengths) {
        llama_context * one = make_context(model, (int) n);
        if (!one) { return fail("context refused"); }
        const std::vector<int32_t> part = process(one, ids, 0, n);
        const float * row = part.size() == n ? llama_get_logits_ith(one, part.back()) : nullptr;
        if (!row || std::fwrite(row, sizeof(float), (size_t) vocab, ends) != (size_t) vocab) { return fail("logits missing"); }
        llama_free(one);
    }
    std::fclose(ends);

    std::vector<llama_token> text(ids.begin(), ids.begin() + prompt);
    llama_context * gen = make_context(model, (int) (prompt + steps));
    if (!gen) { return fail("context refused"); }
    std::vector<int32_t> last = process(gen, text, 0, text.size());
    std::ofstream greedy(argv[7]);
    for (long s = 0; s < steps; s++) {
        if (last.empty()) { return fail("batch refused"); }
        const float * row = llama_get_logits_ith(gen, last.back());
        if (!row) { return fail("logits missing"); }
        int32_t best = 0;
        for (int32_t i = 1; i < vocab; i++) { if (row[i] > row[best]) { best = i; } }
        greedy << best << "\n";
        text.push_back(best);
        last = process(gen, text, text.size() - 1, text.size());
    }
    llama_free(gen);
    llama_model_free(model);
    llama_backend_free();
    return 0;
}
