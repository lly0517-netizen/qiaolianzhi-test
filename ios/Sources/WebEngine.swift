import SwiftUI
import WebKit

/// 單一共用 WKWebView：背景擷取目錄、播放、遊戲、登入都用同一顆，
/// 登入 Cookie 只存一份（persistent DataStore，照 POC 既有設定）。
final class WebEngine: NSObject, ObservableObject {
    let webView: WKWebView
    @Published var diagLog: [String] = []
    @Published var playerTime = 0.0
    @Published var playerDuration = 0.0
    @Published var playerPaused = true
    // 計數器當訊號：播放結束/錯誤時 PlayerView 據此自動顯示控制列（且不自動隱藏）
    @Published var playerEndedSignal = 0
    @Published var playerErrorSignal = 0
    private var pollTask: Task<Void, Never>?
    private var pollSawEnded = false
    private var pollSawError = false
    var onVideoEnded: (@MainActor () -> Void)?
    var onVideoPlaying: (@MainActor () -> Void)?

    private var catalogScript: String = ""
    private var pending: (token: String, box: ContinuationBox)?
    private var watchdog: DispatchWorkItem?
    private var lastEndedAt = Date.distantPast
    private var reloginCount = 0
    var terminationReloads = 0

    override init() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()                       // 登入持久
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []       // autoplay 放寬（tap-to-play）
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        let bridge = WKUserScript(source: Self.bridgeJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        cfg.userContentController.addUserScript(bridge)

        webView = WKWebView(frame: .zero, configuration: cfg)
        super.init()
        cfg.userContentController.add(WeakHandler(self), name: "chiaohu")
        webView.allowsBackForwardNavigationGestures = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.bounces = false
        if let url = Bundle.main.url(forResource: "catalog", withExtension: "js"),
           let body = try? String(contentsOf: url, encoding: .utf8) {
            // 盒子 APK 真素材 monthly-covers.json（335 筆 edition-YYYYMM → S3 封面）
            let covers = Bundle.main.url(forResource: "monthly-covers", withExtension: "json")
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "{}"
            catalogScript = "(function(monthlyCovers){\n" + body + "\n})(" + covers + ");"
        } else {
            log("catalog.js 不在 bundle，目錄擷取會失敗")
        }
    }

    func log(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        DispatchQueue.main.async { self.diagLog.append(f.string(from: Date()) + " " + s); if self.diagLog.count > 200 { self.diagLog.removeFirst(self.diagLog.count - 200) } }
    }

    @MainActor func load(path: String) {
        guard let url = URL(string: kOrigin + path) else { return }
        webView.load(URLRequest(url: url))
    }

    // MARK: - 目錄擷取（Gemini 規格：observer 防抖、穩定兩次、只回一次、JS 15s / Swift 20s）
    // 必須 MainActor：WKWebView 只能主執行緒碰；非隔離 async 會在背景執行緒跑，
    // 與 script message handler（主執行緒）競態 pending → 目錄完成時崩（2026-12-24 錄影）
    @MainActor func fetchCatalog(kind: String, path: String, year: String?) async -> (CatalogStatus, [Item]) {
        // 同頁已載入就直接讀，否則先導航；JS 端 observer 等 AJAX 穩定
        if webView.url?.path != path { load(path: path) }
        try? await Task.sleep(nanoseconds: 600_000_000)
        _ = try? await webView.evaluateJavaScript(catalogScript)
        let token = UUID().uuidString
        return await withCheckedContinuation { cont in
            let box = ContinuationBox(cont)
            if let old = pending {   // 前一個請求未回就被新請求取代：先結束它
                pending = nil; watchdog?.cancel()
                old.box.resume((.timeout, []))
            }
            pending = (token, box)
            let wd = DispatchWorkItem { [weak self] in
                guard let self, self.pending?.token == token else { return }
                self.pending = nil
                self.log("目錄逾時 kind=\(kind) path=\(path)")
                box.resume((.timeout, []))   // box 鎖保證只 resume 一次
            }
            watchdog = wd
            DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: wd)
            let yearJS = year.map { "'\($0)'" } ?? "null"
            webView.evaluateJavaScript("window.__iosFetch && window.__iosFetch('\(kind)', \(yearJS), '\(token)')") { [weak self] _, err in
                if err != nil { self?.log("注入 fetch 失敗 kind=\(kind)") }
            }
        }
    }

    @MainActor private func resolveCatalog(token: String, status: CatalogStatus, items: [Item]) {
        guard let p = pending, p.token == token else { return }   // 只回報一次，遲到丟棄
        pending = nil
        watchdog?.cancel()
        log("目錄 \(status.rawValue) \(items.count) 筆")
        p.box.resume((status, Array(items.prefix(240))))
    }

    // MARK: - 播放準備（盒子版 compactPlayer + startFilm，tap-to-play 無中間畫面）
    @MainActor func preparePlayer(attempt: Int = 0) {
        let js = catalogScript + "\n(() => { if (!window.__ctvCatalog?.compactPlayer()) return '';"
            + "return document.querySelector('.ctv-film') ? 'film' : 'audio'; })()"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self else { return }
            let kind = result as? String ?? ""
            if kind == "film" || kind == "audio" {
                self.webView.evaluateJavaScript("window.__ctvCatalog.startFilm()")
            } else if attempt < 25 {
                Task { @MainActor in try? await Task.sleep(nanoseconds: 250_000_000); self.preparePlayer(attempt: attempt + 1) }
            } else {
                self.log("播放器準備失敗（compactPlayer 找不到播放器）")
                self.playerErrorSignal += 1   // 錯誤時自動顯示控制列，讓家長能返回/換集
            }
        }
    }

    // MARK: - 原生播放控制（盒子版 media/timeline 移植：暫停、±10秒、進度）
    // 影片可能在主頁 .ctv-film video 或同源 iframe 內，逐一找第一個有 duration 的
    private static let videoJS = """
    (() => { const find = d => { try { const vs=[...d.querySelectorAll('video')];
      const v = vs.find(x => x.duration > 0) || vs[0]; if (v) return v;
      for (const f of d.querySelectorAll('iframe')) { const r = f.contentDocument && find(f.contentDocument); if (r) return r; }
      } catch (_) {} return null; }; return find(document); })()
    """
    @MainActor func togglePlay() {
        webView.evaluateJavaScript("(() => { const v = \(Self.videoJS); if (!v) return ''; v.paused ? v.play() : v.pause(); return v.paused ? 'paused' : 'playing'; })()")
    }
    @MainActor func seekBy(_ delta: Double) {
        webView.evaluateJavaScript("(() => { const v = \(Self.videoJS); if (v && isFinite(v.duration)) v.currentTime = Math.min(v.duration, Math.max(0, v.currentTime + (\(delta)))); })()")
    }
    @MainActor func seek(to time: Double) {
        webView.evaluateJavaScript("(() => { const v = \(Self.videoJS); if (v && isFinite(v.duration)) v.currentTime = Math.min(v.duration, Math.max(0, \(time))); })()")
    }
    @MainActor func startPlayerPolling() {
        stopPlayerPolling()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                let js = "(() => { const v = \(Self.videoJS); return v ? [v.currentTime||0, isFinite(v.duration)?v.duration:0, v.paused?1:0, v.ended?1:0, v.error?1:0].join(':') : ''; })()"
                if let r = try? await webView.evaluateJavaScript(js), let str = r as? String {
                    let parts = str.split(separator: ":").compactMap { Double($0) }
                    if parts.count == 5 {
                        playerTime = parts[0]; playerDuration = parts[1]; playerPaused = parts[2] > 0
                        // ended 事件漏接（iframe 等）時輪詢補判，只觸發一次
                        if parts[3] > 0 && !pollSawEnded { pollSawEnded = true; playerEndedSignal += 1 }
                        if parts[3] == 0 { pollSawEnded = false }
                        if parts[4] > 0 && !pollSawError { pollSawError = true; playerErrorSignal += 1 }
                        if parts[4] == 0 { pollSawError = false }
                    }
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
    }
    @MainActor func pausePlayer() { webView.evaluateJavaScript("(() => { const v = \(Self.videoJS); if (v) v.pause(); })()") }
    @MainActor func stopPlayerPolling() { pollTask?.cancel(); pollTask = nil }

    @MainActor func openLogin() {
        webView.evaluateJavaScript(catalogScript + "\nwindow.__ctvCatalog?.openLogin()")
    }

    /// 重登閉環上限 2 次（Gemini 規格），超過就停在登入頁讓家長處理
    func noteRelogin() -> Bool {
        reloginCount += 1
        return reloginCount <= 2
    }
    func resetRelogin() { reloginCount = 0 }

    // MARK: - 遊戲：全螢幕 + 遊戲區鎖捲動（Grok 規格）
    @MainActor func prepareGame() {
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.evaluateJavaScript(Self.gameJS)
    }
    @MainActor func releaseGameLock() {
        webView.scrollView.isScrollEnabled = true
        webView.scrollView.pinchGestureRecognizer?.isEnabled = true
    }

    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var engine: WebEngine?
        init(_ e: WebEngine) { engine = e }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            engine?.handle(m.body)
        }
    }

    @MainActor private func handle(_ body: Any) {
        guard let d = body as? [String: Any], let type = d["type"] as? String else { return }
        switch type {
        case "catalog":
            let token = d["token"] as? String ?? ""
            let status = CatalogStatus(rawValue: d["status"] as? String ?? "") ?? .parseFailed
            var items: [Item] = []
            if let raw = d["items"] as? [Any] {
                // 逐筆安全解析：單筆異常丟該筆，不整批失敗；上限 240
                for entry in raw.prefix(240) {
                    guard JSONSerialization.isValidJSONObject(entry),
                          let data = try? JSONSerialization.data(withJSONObject: entry),
                          let item = try? JSONDecoder().decode(Item.self, from: data),
                          !item.name.isEmpty, !item.action.isEmpty else { continue }
                    items.append(item)
                }
            }
            resolveCatalog(token: token, status: status, items: items)
        case "ended":
            let now = Date()
            guard now.timeIntervalSince(lastEndedAt) > 2 else { return }
            lastEndedAt = now
            log("影片 ended")
            playerEndedSignal += 1   // 先顯示控制列，再自動下一集/回列表
            onVideoEnded?()
        case "error":
            log("影片 error")
            playerErrorSignal += 1
        case "playing":
            onVideoPlaying?()
        default: break
        }
    }

    // 注入橋：目錄穩定偵測 + ended/playing 回報。冪等保護。
    private static let bridgeJS = """
    (() => {
      if (window.__iosBridge) return; window.__iosBridge = '1.0';
      const post = m => { try { window.webkit.messageHandlers.chiaohu.postMessage(m); } catch (_) {} };
      document.addEventListener('ended', e => { if (e.target instanceof HTMLVideoElement) post({type:'ended'}); }, true);
      document.addEventListener('playing', e => { if (e.target instanceof HTMLVideoElement) post({type:'playing'}); }, true);
      document.addEventListener('error', e => { if (e.target instanceof HTMLVideoElement) post({type:'error'}); }, true);
      window.__iosFetch = (kind, year, token) => {
        if (window.top !== window) return;
        let done = false, stable = 0, last = '', timer = 0;
        const finish = (status, items) => { if (done) return; done = true;
          obs.disconnect(); clearInterval(poll); clearTimeout(deadline);
          post({type:'catalog', token, status, items}); };
        const read = () => {
          try {
            if (!window.__ctvCatalog) return null;
            if (year) window.__ctvCatalog.changeYear(year);
            return window.__ctvCatalog.read(kind);
          } catch (_) { return 'ERR'; }
        };
        const check = () => {
          const items = read();
          if (items === null) return;
          if (items === 'ERR') { finish('PARSE_FAILED', []); return; }
          const key = JSON.stringify(items.map(i => i.name + '|' + i.action + '|' + (i.value || '')));
          if (key === last && items.length) { if (++stable >= 2) {
            const logins = items.filter(i => i.action === 'login').length;
            const plays = items.filter(i => i.action === 'play' || i.action === 'children').length;
            finish(logins && !plays ? 'NOT_LOGGED_IN' : (logins ? 'PARTIAL_FAILURE' : 'SUCCESS'), items);
          } } else { stable = 0; last = key; }
        };
        const obs = new MutationObserver(() => { stable = 0;
          clearTimeout(timer); timer = setTimeout(check, 300); });
        obs.observe(document.documentElement, {childList: true, subtree: true});
        const poll = setInterval(check, 500);
        const deadline = setTimeout(() => {
          const items = read();
          if (Array.isArray(items) && items.length) finish('SUCCESS', items);
          else if (document.querySelector('[data-bs-target="#loginModal"],[data-target="#loginModal"]'))
            finish('NOT_LOGGED_IN', Array.isArray(items) ? items : []);
          else finish(Array.isArray(items) ? 'EMPTY_VALID' : 'TIMEOUT', []);
        }, 15000);
        check();
      };
    })();
    """

    // 遊戲頁：只留 iframe 全螢幕 + 鎖捲動/選取/長按（game.js 的遙控焦點部分不移植，觸控直接點）
    private static let gameJS = """
    (() => {
      if (window.__iosGame) return; window.__iosGame = 1;
      const css = document.createElement('style');
      css.textContent = 'html,body{overflow:hidden!important;position:fixed!important;width:100%!important;height:100%!important;'
        + '-webkit-user-select:none!important;user-select:none!important;-webkit-touch-callout:none!important;touch-action:none!important}'
        + 'body>*{visibility:hidden}.projectWrapper,.projectWrapper *,.modal.show,.modal.show *{visibility:visible}'
        + '.projectWrapper{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;margin:0!important;z-index:9999;background:#fff8dd}'
        + '.projectWrapper> :not(iframe){display:none!important}'
        + '.projectWrapper iframe{width:100%!important;height:100%!important;display:block;border:0}';
      document.head.appendChild(css);
      document.addEventListener('touchmove', e => { if (!e.target.closest('iframe')) e.preventDefault(); }, {passive:false});
      document.addEventListener('gesturestart', e => e.preventDefault());
    })();
    """
}

extension WebEngine: WKNavigationDelegate, WKUIDelegate {
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        terminationReloads += 1
        log("WebContent 程序終止（第 \(terminationReloads) 次）")
        UserDefaults.standard.set("webContentTerminated #\(terminationReloads)", forKey: "lastAction")
        if terminationReloads <= 3 { webView.reload() }   // 上限防無限重載迴圈
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        log("導航失敗 \(error.localizedDescription)")
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        log("導航失敗(暫定) \(error.localizedDescription)")
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url { webView.load(URLRequest(url: u)) }
        return nil
    }
}

struct EngineWebView: UIViewRepresentable {
    let engine: WebEngine
    func makeUIView(context: Context) -> WKWebView { engine.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// CheckedContinuation 只 resume 一次（鎖+旗標）：逾時/完成/取代競態也不重入崩潰
final class ContinuationBox {
    private let lock = NSLock()
    private var cont: CheckedContinuation<(CatalogStatus, [Item]), Never>?
    init(_ c: CheckedContinuation<(CatalogStatus, [Item]), Never>) { cont = c }
    func resume(_ v: (CatalogStatus, [Item])) {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(returning: v)
    }
}
