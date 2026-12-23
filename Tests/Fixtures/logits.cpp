// llama.cpp で、与えた単語の番号の列を計算し、どの位置の logits（float32）も標準出力に書く。
//   logits model.gguf 番号 番号 …
// make_tiny_lfm3.py と make_tiny_bonsai.py が使う。llama.cpp をビルドして、libllama と ggml につないでビルドする。
#include "llama.h"
#include <cstdio>
#include <cstdlib>
#include <vector>

int main(int argc, char ** argv) {
    llama_log_set([](ggml_log_level level, const char * text, void *) {
        if (level >= GGML_LOG_LEVEL_ERROR) { fputs(text, stderr); }
    }, nullptr);
    llama_backend_init();
    auto model_params = llama_model_default_params();
    model_params.n_gpu_layers = 0;
    auto * model = llama_model_load_from_file(argv[1], model_params);
    if (!model) { return 1; }
    const int vocab = llama_vocab_n_tokens(llama_model_get_vocab(model));
    std::vector<llama_token> tokens;
    for (int i = 2; i < argc; i++) { tokens.push_back(atoi(argv[i])); }

    // 途中で半精度に丸めない設定にする（flash attention は、値を半精度で足し合わせる）
    auto params = llama_context_default_params();
    params.n_ctx = 512;
    // とても小さなモデルなので、分けないほうが速い
    params.n_threads = 1;
    params.n_threads_batch = 1;
    params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED;
    params.type_k = GGML_TYPE_F32;
    params.type_v = GGML_TYPE_F32;
    auto * context = llama_init_from_model(model, params);
    if (!context) { return 1; }
    auto * batch = llama_batch_ext_init(context);
    llama_pos position = 0;
    for (llama_token token : tokens) {
        llama_batch_ext_clear(batch);
        const int index = llama_batch_ext_add_token(batch, 0, token);
        llama_batch_ext_set_pos(batch, index, &position);
        llama_batch_ext_set_output_logits(batch, index, true);
        position++;
        if (llama_process(context, LLAMA_PROCESS_TYPE_DECODE, batch)) { return 1; }
        fwrite(llama_get_logits_ith(context, -1), sizeof(float), vocab, stdout);
    }
    return 0;
}
