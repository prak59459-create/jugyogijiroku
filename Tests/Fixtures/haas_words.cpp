// 用語の扱いの正解を作るための、小さなプログラム（make_haas_words.py から使う）。
// 公式の Haas-ASR（https://github.com/third-intelligence/Haas-ASR、Apache License 2.0）の ondevice/gguf とリンクする。
//
//   haas_words MODEL.gguf < 入力 > 出力
//
// 1 行に 1 つの仕事。タブで区切る。
//   vocabulary  用語=読み,読み …      → 強さと、選びやすくする書き方
//   format      文                     → 決まった書き方に直した文
//   merge       ふつうの文  選びやすくした文  → 採り入れた文
//   forms       言葉                   → 番号の並び（; で区切る）
//   walk        番号,番号,…  見る番号,…  → 進むたびの、見る番号の点（; で区切る）
#include <iostream>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

#include "boosting.h"
#include "model.h"

static std::vector<std::string> split(const std::string &text, char mark) {
    std::vector<std::string> parts;
    std::stringstream stream(text);
    for (std::string part; std::getline(stream, part, mark);) parts.push_back(part);
    return parts;
}

int main(int argc, char **argv) {
    if (argc < 2) return 1;
    Model model;
    load_model(model, argv[1], "cpu", 1);
    const TextEncoder encoder(model);
    Vocabulary vocabulary;
    std::unique_ptr<BoostingTree> tree;
    for (std::string line; std::getline(std::cin, line);) {
        auto parts = split(line, '\t');
        const std::string job = parts[0];
        parts.erase(parts.begin());
        if (job == "vocabulary") {
            vocabulary = Vocabulary::parse(parts);
            tree = std::make_unique<BoostingTree>(vocabulary, encoder);
            std::cout << vocabulary.alpha();
            for (const auto &spelling : vocabulary.spellings()) std::cout << '\t' << spelling;
        } else if (job == "format") {
            std::cout << vocabulary.format(parts[0]);
        } else if (job == "merge") {
            std::cout << guarded_text(parts[0], parts[1], vocabulary);
        } else if (job == "forms") {
            const auto forms = encoder.word_forms(parts[0]);
            for (size_t i = 0; i < forms.size(); ++i) {
                std::cout << (i ? ";" : "");
                for (size_t j = 0; j < forms[i].size(); ++j) std::cout << (j ? "," : "") << forms[i][j];
            }
        } else if (job == "walk") {
            int state = BoostingTree::kRoot;
            const auto shown = split(parts[1], ',');
            for (const auto &token : split(parts[0], ',')) {
                state = tree->advance(state).next[std::stoi(token)];
                for (size_t i = 0; i < shown.size(); ++i) std::cout << (i ? "," : "") << tree->advance(state).scores[std::stoi(shown[i])];
                std::cout << ';';
            }
        }
        std::cout << '\n';
    }
}
