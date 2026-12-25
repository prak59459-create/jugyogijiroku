import MinutesLook
import MinutesModel
import SwiftUI

/// 着せかえを選ぶ
struct LookPage: View {
    @Environment(AppModel.self) private var model
    /// 押すたびに、開いた時の動きを見せる
    @State private var openings = 0

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 22)], alignment: .leading, spacing: 26) {
                    ForEach(Design.allCases) { design in
                        Button { model.settings.design = design } label: {
                            DesignPoster(design: design, isNight: Look.shared.isNight, isSelected: design == model.settings.design)
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("昼と夜")
                        Spacer()
                        LookSegments(label: "昼と夜", choices: Tone.allCases.map { ($0, $0.label) }, selection: $model.settings.tone)
                    }
                    Toggle("本文も、デザインの字で書く", isOn: $model.settings.writesText)
                    Toggle("絵やページの切り替えを動かす", isOn: $model.settings.movesLook)
                    Toggle("開いた時に、ロゴを見せる", isOn: $model.settings.showsOpening)
                    Text("動きは、電池が少ない時、iPad が熱い時、録音中に画面を暗くした時と、iPad の設定で「視差効果を減らす」にしている時は、自動で止まります。")
                        .font(.look(.footnote)).lookFaint()
                    if LookOpening.isReady { Button("ロゴの動きを見る") { openings += 1 }.buttonStyle(.look) }
                }
                .font(.look(.body))
                .toggleStyle(LookToggleStyle())
                .padding(20)
                .lookCard(seed: 33)
            }
            .padding(24)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
        }
        .onBackdrop()
        .overlay { if openings > 0, LookOpening.isReady { LookOpening().id(openings) } }
        .navigationTitle("着せかえ")
    }
}
