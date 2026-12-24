import SwiftUI
import ImageIO

// 深色模式下 .primary 會變白字、底色寫死淺色 → 全域改固定深色字
let kInk = Color(red: 0.23, green: 0.16, blue: 0.10)
let kInkSoft = Color(red: 0.42, green: 0.32, blue: 0.22)
let kBg = Color(red: 1.0, green: 0.957, blue: 0.835)

// 幼兒觸控目標 60–80pt：卡片/按鈕最小高度 76，返回/控制鈕 72。
struct HomeView: View {
    @ObservedObject var model: AppModel
    @Environment(\.horizontalSizeClass) var sizeClass
    var columns: [GridItem] {
        // iPhone 直式 2 欄；iPad mini（regular）3 欄
        Array(repeating: GridItem(.flexible(), spacing: 16), count: sizeClass == .regular ? 3 : 2)
    }
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("巧連智").font(.system(size: 40, weight: .heavy)).foregroundColor(kInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(kCategories) { cat in
                        Button { model.openCategory(cat) } label: {
                            // 盒子原版：橫式膠囊卡，圖示左、名稱白字在彩色膠囊內、副標深色字在下方
                            VStack(spacing: 10) {
                                HStack(spacing: -14) {
                                    Image(cat.icon).resizable().scaledToFit()
                                        .frame(width: sizeClass == .regular ? 104 : 68,
                                               height: sizeClass == .regular ? 104 : 68)
                                        .zIndex(1)
                                    Text(cat.title)
                                        .font(.system(size: sizeClass == .regular ? 28 : 19, weight: .heavy))
                                        .foregroundColor(.white)
                                        .lineLimit(1).minimumScaleFactor(0.6)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: sizeClass == .regular ? 72 : 52)
                                        .padding(.leading, 16)
                                        .background(cat.pill)
                                        .clipShape(Capsule())
                                }
                                Text(cat.detail)
                                    .font(sizeClass == .regular ? .title3 : .subheadline)
                                    .foregroundColor(kInk)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: sizeClass == .regular ? 196 : 148)
                            .padding(12)
                            .background(cat.color)
                            .cornerRadius(24)
                        }
                    }
                }
                HStack {
                    Button { model.openLoginHome() } label: {
                        Text("巧連智官網／會員登入").font(.title3).foregroundColor(kInk)
                            .padding(.horizontal, 24).frame(minHeight: 64)
                            .background(Color.white.opacity(0.6))
                            .overlay(Capsule().stroke(kInkSoft.opacity(0.5), lineWidth: 1))
                            .clipShape(Capsule())
                    }
                    Spacer()
                }
            }
            .padding(16).padding(.bottom, 56)
        }
        .background(kBg)
    }
}

struct CatalogView: View {
    @ObservedObject var model: AppModel
    @Environment(\.horizontalSizeClass) var sizeClass
    var page: Page? { model.pages.last }
    var isPoster: Bool {
        guard let page else { return false }
        if case .editions = page.kind { return true }
        if case .remote(let kind, _, _) = page.kind { return kind == "learn-months" || kind == "audio-issues" }
        return false
    }
    var columns: [GridItem] {
        let n = sizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 14), count: n)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { model.back() } label: {
                    Text("‹ 返回").font(.title3.bold()).foregroundColor(kInk)
                        .frame(minWidth: 104, minHeight: 72)
                        .background(Color.white).cornerRadius(18)
                }
                Text(page?.title ?? "").font(.title2.bold()).foregroundColor(kInk).lineLimit(2)
                Spacer()
            }
            .padding(12)
            if let page {
                if let items = page.items {
                    if items.isEmpty {
                        Spacer()
                        Text(page.status?.userMessage ?? "目前沒有內容").font(.title3).foregroundColor(kInk)
                        if page.status == .notLoggedIn {
                            Button("前往登入") { model.openLoginHome() }
                                .font(.title3.bold()).frame(minWidth: 180, minHeight: 72)
                                .background(Color.orange).foregroundColor(.white).cornerRadius(18)
                        }
                        Button("重新載入") { model.loadTop() }
                            .font(.title3.bold()).foregroundColor(kInk).frame(minWidth: 180, minHeight: 72)
                            .background(Color.white).cornerRadius(18)
                        Spacer()
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVGrid(columns: columns, spacing: 14) {
                                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                        Button { model.choose(item, index: idx) } label: {
                                            itemCard(item)
                                        }
                                        .id(item.id)
                                    }
                                }
                                .padding(14)
                            }
                            .onAppear {
                                if let focus = page.focusID { proxy.scrollTo(focus, anchor: .center) }
                            }
                        }
                    }
                } else {
                    Spacer()
                    ProgressView().scaleEffect(1.6)
                    Text("正在讀取巧連智內容…").font(.title3).foregroundColor(kInk).padding(.top, 12)
                    Spacer()
                }
            }
        }
        .background(kBg)
    }

    @ViewBuilder func itemCard(_ item: Item) -> some View {
        VStack(spacing: 8) {
            if item.action == "year" || item.action == "issues" {
                // 年度卡純文字大字，不放大圖（寶寶臉裁切問題）
                Text(item.name).font(.system(size: 34, weight: .heavy)).foregroundColor(kInk)
                    .lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity, minHeight: 110)
            } else if let img = item.image, let url = URL(string: img),
                      url.scheme == "https", url.host != nil {
                SafeRemoteImage(url: url, height: isPoster ? 150 : 110)
            } else {
                Image(kCategories.indices.contains(page?.category ?? 0) ? kCategories[page?.category ?? 0].icon : "cat_learn")
                    .resizable().scaledToFit().frame(height: isPoster ? 84 : 52)
            }
            if item.action != "year" && item.action != "issues" {
                Text(item.name).font(.title2.bold()).foregroundColor(kInk)
                    .lineLimit(2).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            }
            if item.action == "login" {
                Text("需登入").font(.caption.bold()).foregroundColor(.orange)
            } else if item.action == "blocked" {
                Text("需會員方案").font(.caption.bold()).foregroundColor(.red)
            }
        }
        .frame(maxWidth: .infinity, minHeight: isPoster ? 216 : 150)
        .padding(10)
        .background(Color.white)
        .cornerRadius(20)
    }
}

struct PlayerView: View {
    @ObservedObject var model: AppModel
    @State private var showControls = true
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            EngineWebView(engine: model.engine).ignoresSafeArea()
            if model.playerCover {
                VStack(spacing: 14) {
                    Text(model.playerTitle).font(.title.bold()).foregroundColor(.white)
                        .multilineTextAlignment(.center)
                    ProgressView().tint(.white).scaleEffect(1.5)
                    Text("正在準備播放…").foregroundColor(.white.opacity(0.8))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0.02, green: 0.043, blue: 0.031))
                .ignoresSafeArea()
            }
            if showControls {
                VStack {
                    HStack {
                        Button { model.exitPlayer() } label: {
                            Text("‹ 回清單").font(.headline.bold())
                                .frame(minWidth: 112, minHeight: 72)
                                .background(Color.black.opacity(0.55)).foregroundColor(.white)
                                .cornerRadius(18)
                        }
                        Spacer()
                        Text(model.playerTitle).font(.headline).foregroundColor(.white)
                            .lineLimit(1).padding(.horizontal, 10)
                            .background(Color.black.opacity(0.4)).cornerRadius(12)
                        Spacer()
                        Button { model.playNext(auto: false) } label: {
                            Text("下一集 ›").font(.headline.bold())
                                .frame(minWidth: 112, minHeight: 72)
                                .background(Color.black.opacity(0.55)).foregroundColor(.white)
                                .cornerRadius(18)
                        }
                        .opacity(model.playIndex + 1 < model.playlist.count ? 1 : 0.35)
                    }
                    Spacer()
                }
                .padding(14)
            }
        }
        .onTapGesture { withAnimation { showControls.toggle() } }
        .statusBarHidden(true)
    }
}

struct GameView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ZStack(alignment: .topLeading) {
            EngineWebView(engine: model.engine).ignoresSafeArea()
            // 離開遊戲需長按（家長門）：幼兒誤觸不會跳出
            Text("長按離開")
                .font(.caption.bold())
                .frame(minWidth: 88, minHeight: 64)
                .background(Color.black.opacity(0.45)).foregroundColor(.white)
                .cornerRadius(16).padding(12)
                .onLongPressGesture(minimumDuration: 1.2) { model.exitGame() }
        }
        .statusBarHidden(true)
    }
}

struct LoginView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("會員登入").font(.title2.bold()).foregroundColor(kInk)
                Spacer()
                Button("登入完成") { model.finishLogin() }
                    .font(.headline.bold()).frame(minWidth: 128, minHeight: 64)
                    .background(Color.orange).foregroundColor(.white).cornerRadius(16)
                Button("取消") { model.finishLogin() }
                    .font(.headline).foregroundColor(kInk).frame(minWidth: 88, minHeight: 64)
                    .background(Color.white).cornerRadius(16)
            }
            .padding(12)
            EngineWebView(engine: model.engine)
        }
        .background(kBg)
    }
}

/// 家長門：簡單算術，擋幼兒進診斷/設定
struct ParentGateView: View {
    var onPass: () -> Void
    @Environment(\.dismiss) var dismiss
    @State private var a = Int.random(in: 6...19)
    @State private var b = Int.random(in: 3...9)
    @State private var input = ""
    @State private var wrong = false
    var body: some View {
        VStack(spacing: 18) {
            Text("家長確認").font(.title.bold()).foregroundColor(kInk)
            Text("\(a) + \(b) = ?").font(.largeTitle.bold()).foregroundColor(kInk)
            TextField("答案", text: $input)
                .keyboardType(.numberPad).font(.title)
                .multilineTextAlignment(.center)
                .frame(width: 180, height: 64)
                .background(Color.white).cornerRadius(14)
            if wrong { Text("不對，再試一次").foregroundColor(.red) }
            Button("確定") {
                if Int(input) == a + b { dismiss(); onPass() }
                else { wrong = true; input = ""; a = Int.random(in: 6...19); b = Int.random(in: 3...9) }
            }
            .font(.title3.bold()).frame(minWidth: 180, minHeight: 64)
            .background(Color.orange).foregroundColor(.white).cornerRadius(16)
            Button("取消") { dismiss() }.foregroundColor(kInk).frame(minHeight: 56)
        }
        .padding(24)
        .background(kBg)
    }
}

/// 降採樣遠端圖：AsyncImage 全尺寸解碼多卡同時載入會記憶體爆（奇酷載出後閃退推測）
/// 改 ImageIO 縮圖（最長邊 600px）+ 快取 + 失敗 placeholder，永不崩
struct SafeRemoteImage: View {
    let url: URL
    let height: CGFloat
    @State private var image: UIImage?
    @State private var failed = false
    private static let cache = NSCache<NSURL, UIImage>()
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if failed {
                Color(red: 0.96, green: 0.92, blue: 0.82)
                    .overlay(Image(systemName: "photo").font(.largeTitle).foregroundColor(kInkSoft))
            } else {
                Color.white.overlay(ProgressView())
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .clipped().cornerRadius(14)
        .task(id: url) {
            if let hit = Self.cache.object(forKey: url as NSURL) { image = hit; return }
            let loaded = await Self.load(url)
            if Task.isCancelled { return }
            if let loaded { Self.cache.setObject(loaded, forKey: url as NSURL); image = loaded }
            else { failed = true }
        }
    }
    private static func load(_ url: URL) async -> UIImage? {
        await Task.detached(priority: .utility) {
            guard let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000,
                  let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: 600,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }.value
    }
}
