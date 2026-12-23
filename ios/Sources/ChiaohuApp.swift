import SwiftUI
import WebKit
import AVFoundation
@main struct ChiaohuApp: App {
    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
    }
    var body: some Scene { WindowGroup { ContentView() } }
}
struct ContentView: View {
    @State private var showDiag = false
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WebView(url: URL(string: "https://challenge.benesse.com.tw/")!).ignoresSafeArea()
            Button("診斷") { showDiag.toggle() }.frame(minWidth: 64, minHeight: 64).background(.black.opacity(0.6)).foregroundColor(.white).clipShape(Circle()).padding()
        }
        .sheet(isPresented: $showDiag) { VStack(alignment: .leading, spacing: 12) { Text("診斷").font(.title.bold()); Text("版本 POC 0.0.1"); Spacer() }.padding() }
    }
}
struct WebView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.allowsBackForwardNavigationGestures = false
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.load(URLRequest(url: url))
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = navigationAction.request.url { webView.load(URLRequest(url: u)) }
            return nil
        }
    }
}
