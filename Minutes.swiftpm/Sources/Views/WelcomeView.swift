import MinutesCore
import MinutesLook
import MinutesModel
import SwiftUI

/// 初めて開いた時の案内。時間割、録音、議事録を書く AI の 3 画面。
struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    private static let last = 2

    var body: some View {
        VStack(spacing: 16) {
            TabView(selection: $page) {
                WelcomePage(
                    picture: "poster", icon: "calendar", title: "時間割を入れる",
                    text: "時間割を入れると、今の授業をボタン 1 つで録音できます。録音した授業の科目と時限も、自動で付きます。\n配られた時間割の紙を、写真に撮って読み取ることもできます。",
                    action: "時間割を入れる", run: { leave { model.show(.timetable) } }
                ) {
                    Button("前に使っていたデータを戻す") { leave { model.take(.folder) } }.buttonStyle(.look)
                }
                .tag(0)
                WelcomePage(
                    picture: "logo", icon: "mic.fill", title: "授業を録音する",
                    text: "「今日」で録音を押し、iPad は机の中か横に置きます。授業が終わると自動で止まります。\n画面を消して録る時は、ボイスメモで録り、授業の後に「今日」から取り込みます。",
                    action: "置き場所を試す", run: { leave { model.show(.placement) } }
                ) {
                    EmptyView()
                }
                .tag(1)
                WelcomePage(
                    picture: "writing", icon: "sparkles", title: "議事録を書く AI を入れる",
                    text: "モデルを一度入れると、圏外でも、お金をかけずに文字起こしと議事録を作れます。2 つで約 3GB あるので、Wi-Fi のある所で入れてください。\nOpenAI、Groq、Gemini の API キーを入れて使うこともできます。",
                    action: "モデルを見る", run: { leave { model.show(.models) } }
                ) {
                    EmptyView()
                }
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            HStack(spacing: 20) {
                if page > 0 { Button("戻る") { withAnimation { page -= 1 } }.buttonStyle(.look) }
                Button(page < WelcomeView.last ? "次へ" : "はじめる") {
                    if page < WelcomeView.last { withAnimation { page += 1 } } else { dismiss() }
                }
                .buttonStyle(.lookMain)
            }
            .controlSize(.large)
        }
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onBackdrop()
    }

    /// 案内を閉じてから、その設定を開く
    private func leave(_ open: () -> Void) {
        dismiss()
        open()
    }
}

private struct WelcomePage<Extra: View>: View {
    /// デザインの絵の名前
    var picture: String
    var icon: String
    var title: String
    var text: String
    var action: String
    var run: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Group {
                    if picture == "writing" { LookWriting().frame(maxWidth: 420, maxHeight: 200) } else { LookPicture(picture, systemImage: icon) }
                }
                .padding(.top, 30)
                LookTitle(title, .page).multilineTextAlignment(.center)
                Text(text).font(.look(.title3)).lineSpacing(6)
                VStack(spacing: 12) {
                    Button(action, action: run).buttonStyle(.lookMain)
                    extra
                }
                .controlSize(.large)
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 32)
            // ページの点に重ならないようにする
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Paper.ink)
    }
}
