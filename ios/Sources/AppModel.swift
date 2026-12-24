import SwiftUI

enum Screen: Equatable {
    case home
    case catalog
    case player
    case game
    case login(returnPath: String)
}

final class AppModel: ObservableObject {
    let engine = WebEngine()
    @Published var screen: Screen = .home
    @Published var pages: [Page] = []
    @Published var alertText: String?
    @Published var playlist: [Item] = []
    @Published var playIndex = 0
    @Published var playerTitle = ""
    @Published var playerCover = true          // 播放準備中遮罩（非中間畫面，首幀到就消失）

    private var lastChooseAt = Date.distantPast
    private var loadGeneration = 0

    // 閃退麵包屑：每個動作先寫 UserDefaults，診斷頁看最後停在哪
    func breadcrumb(_ action: String) {
        UserDefaults.standard.set(action, forKey: "lastAction")
        engine.log(action)
    }

    init() {
        UserDefaults.standard.set(false, forKey: "cleanExit")
        engine.onVideoEnded = { [weak self] in self?.playNext(auto: true) }
        engine.onVideoPlaying = { [weak self] in self?.playerCover = false }
    }

    // MARK: - 首頁分類（照 TvLibrary.open）
    @MainActor func openCategory(_ cat: Category) {
        breadcrumb("openCategory \(cat.title)")
        if cat.id == 4 {
            screen = .game
            engine.load(path: cat.route)
            Task { @MainActor in try? await Task.sleep(nanoseconds: 1_200_000_000); self.engine.prepareGame() }
            return
        }
        pages = []
        if cat.id == 0 || cat.id == 1 {
            let groups = kEditions.enumerated().map { n, name in
                Item(name: "\(name)　\(n + 1)–\(n + 2) 歲",
                     action: cat.id == 0 ? "learn-group" : "audio-group",
                     value: (cat.id == 0 ? "/monthly_learn/month/" : "/monthly_audiobook/") + "\(n + 1)",
                     image: nil, children: nil)
            }
            pages.append(Page(title: "\(cat.title)　›　版本", kind: .editions(category: cat.id),
                              category: cat.id, items: groups))
        } else {
            let kind = cat.id == 2 ? "weekly" : cat.id == 3 ? "plus" : "kids"
            pages.append(Page(title: cat.title, kind: .remote(kind: kind, path: cat.route, year: nil), category: cat.id))
            loadTop()
        }
        screen = .catalog
    }

    @MainActor func openLoginHome() {
        screen = .login(returnPath: "/")
        engine.load(path: "/")
        Task { @MainActor in try? await Task.sleep(nanoseconds: 1_000_000_000); self.engine.openLogin() }
    }

    // MARK: - 目錄選擇（照 TvLibrary.choose）
    @MainActor func choose(_ item: Item, index: Int) {
        // 連點防護：0.6 秒內重複點擊忽略，避免狀態機重入
        guard Date().timeIntervalSince(lastChooseAt) > 0.6 else { return }
        lastChooseAt = Date()
        breadcrumb("choose \(item.action) \(item.name) value=\(item.value ?? "nil")")
        guard var page = pages.last else { return }
        page.focusID = item.id
        pages[pages.count - 1] = page
        let cat = page.category
        func push(_ title: String, _ kind: String, _ path: String, _ year: String? = nil) {
            pages.append(Page(title: title, kind: .remote(kind: kind, path: path, year: year), category: cat))
            loadTop()
        }
        switch item.action {
        case "learn-group": push("\(item.name)　›　年度", "learn-years", item.value ?? "")
        case "audio-group": push("\(item.name)　›　年度", "audio-years", item.value ?? "")
        case "year":
            if case .remote(_, let path, _) = page.kind {
                push("\(item.name)　›　月份", "learn-months", path, item.value)
            }
        case "month": push("\(item.name)　›　節目", "learn-items", item.value ?? "")
        case "issues": push("\(item.name)　›　期數", "audio-issues", item.value ?? "")
        case "plus", "kids": push(item.name, item.action, item.value ?? "")
        case "children":
            var seen = Set<String>()
            let kids = (item.children ?? []).filter { seen.insert($0.id).inserted }
            pages.append(Page(title: "\(item.name)　›　故事", kind: .children(items: kids),
                              category: cat, items: kids))
        case "play":
            let plays = (page.items ?? []).filter { $0.action == "play" }
            playlist = plays.isEmpty ? [item] : plays
            playIndex = playlist.firstIndex(of: item) ?? 0
            startPlayback()
        case "login":
            if case .remote(_, let path, _) = page.kind {
                screen = .login(returnPath: path)
                engine.load(path: path)
                Task { @MainActor in try? await Task.sleep(nanoseconds: 1_000_000_000); self.engine.openLogin() }
            }
        case "blocked":
            alertText = "此內容需要符合官網的會員方案"
        default: break
        }
    }

    @MainActor func back() {
        breadcrumb("back pages=\(pages.count)")
        if pages.count <= 1 { screen = .home; pages = [] }
        else { pages.removeLast() }
    }

    @MainActor func goHome() { screen = .home; pages = [] }

    // MARK: - 目錄載入 + 本機快取
    @MainActor func loadTop() {
        guard let page = pages.last, case .remote(let kind, let path, let year) = page.kind else { return }
        let pageID = page.id
        loadGeneration += 1
        let generation = loadGeneration
        breadcrumb("loadTop \(kind) \(path) year=\(year ?? "-")")
        if let cached = Self.cacheRead(kind: kind, path: path, year: year), !cached.isEmpty {
            setItems(pageID, cached, .success)     // 先顯示快取，再背景更新
        }
        Task { @MainActor in
            let (status, items) = await engine.fetchCatalog(kind: kind, path: path, year: year)
            guard generation == loadGeneration else { return }   // 過期結果丟棄
            if status == .success || status == .partialFailure {
                Self.cacheWrite(kind: kind, path: path, year: year, items: items)
                engine.resetRelogin()
            }
            setItems(pageID, items, status)
        }
    }

    @MainActor private func setItems(_ pageID: UUID, _ rawItems: [Item], _ status: CatalogStatus) {
        // 去重：重複 id 會讓 LazyVGrid 行為異常（閃退推測之一）
        var seen = Set<String>(); let items = rawItems.filter { seen.insert($0.id).inserted }
        guard let i = pages.firstIndex(where: { $0.id == pageID }) else { return }
        if items.isEmpty, let old = pages[i].items, !old.isEmpty, status != .emptyValid {
            pages[i].status = status               // 更新失敗保留快取畫面
            return
        }
        pages[i].items = items
        pages[i].status = status
    }

    private static func cacheKey(_ kind: String, _ path: String, _ year: String?) -> String {
        "catalog|\(kind)|\(path)|\(year ?? "")"
    }
    private static func cacheRead(kind: String, path: String, year: String?) -> [Item]? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(kind, path, year)) else { return nil }
        return try? JSONDecoder().decode([Item].self, from: data)
    }
    private static func cacheWrite(kind: String, path: String, year: String?, items: [Item]) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: cacheKey(kind, path, year))
        }
    }

    // MARK: - 播放 / 連播（原生管理：ended 切下一集）
    @MainActor func startPlayback() {
        breadcrumb("startPlayback index=\(playIndex)")
        guard playlist.indices.contains(playIndex), let path = playlist[playIndex].value else { return }
        playerTitle = playlist[playIndex].name
        playerCover = true
        screen = .player
        engine.load(path: path)
        Task { @MainActor in try? await Task.sleep(nanoseconds: 800_000_000); self.engine.preparePlayer() }
        // 遮罩保險：8 秒還沒收到 playing 也揭開，避免卡死
        Task { @MainActor in try? await Task.sleep(nanoseconds: 8_000_000_000); self.playerCover = false }
    }

    @MainActor func playNext(auto: Bool) {
        guard screen == .player else { return }
        if playIndex + 1 < playlist.count {
            playIndex += 1
            startPlayback()
        } else if auto {
            exitPlayer()                            // 播完回原列表
        }
    }

    @MainActor func playPrevious() {
        guard playIndex > 0 else { return }
        playIndex -= 1
        startPlayback()
    }

    @MainActor func exitPlayer() {
        screen = pages.isEmpty ? .home : .catalog   // 回原列表，focusID 捲回原位置
    }

    @MainActor func exitGame() {
        engine.releaseGameLock()
        screen = .home
    }

    @MainActor func finishLogin() {
        if case .login(_) = screen {
            screen = pages.isEmpty ? .home : .catalog
            if !pages.isEmpty { loadTop() }         // 登入後重讀目錄
        }
    }
}
