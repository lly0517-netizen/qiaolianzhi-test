import SwiftUI
import AVFoundation

@main struct ChiaohuApp: App {
    init() {
        // 照 POC 既有殼設定（實機已驗證登入+播放）
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
    }
    var body: some Scene { WindowGroup { ContentView() } }
}

struct ContentView: View {
    @StateObject private var model = AppModel()
    @State private var showGate = false
    @State private var showDiag = false

    private var diagSummary: String {
        let last = UserDefaults.standard.string(forKey: "lastAction") ?? "無"
        let clean = UserDefaults.standard.bool(forKey: "cleanExit") ? "是" : "否（可能閃退）"
        return "版本 0.1.1\n上次最後動作：" + last + "\n上次是否正常結束：" + clean
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            switch model.screen {
            case .home: HomeView(model: model)
            case .catalog: CatalogView(model: model)
            case .player: PlayerView(model: model)
            case .game: GameView(model: model)
            case .login(_): LoginView(model: model)
            }
            if model.screen == .home || model.screen == .catalog {
                // 診斷鈕保留（POC 既有），家長門擋幼兒
                Button("診斷") { showGate = true }
                    .frame(minWidth: 44, minHeight: 44).font(.caption.bold())
                    .background(.black.opacity(0.35)).foregroundColor(.white)
                    .clipShape(Circle()).padding(10).opacity(0.55)
            }
        }
        .preferredColorScheme(.light)
        .alert("提示", isPresented: Binding(
            get: { model.alertText != nil },
            set: { if !$0 { model.alertText = nil } }
        )) {
            Button("好") { model.alertText = nil }
        } message: {
            Text(model.alertText ?? "")
        }
        .sheet(isPresented: $showGate) {
            ParentGateView { showDiag = true }
        }
        .sheet(isPresented: $showDiag) {
            VStack(alignment: .leading, spacing: 12) {
                Text("診斷").font(.title.bold())
                Text(verbatim: diagSummary)
                ScrollView {
                    Text(model.engine.diagLog.suffix(60).joined(separator: "\n"))
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("回首頁") { model.goHome(); showDiag = false }
                    .frame(minHeight: 56)
                Spacer()
            }.padding()
        }
    }
}
