import SwiftUI

let kOrigin = "https://challenge.benesse.com.tw"

struct Category: Identifiable {
    let id: Int
    let title: String
    let detail: String
    let route: String
    let icon: String
    let color: Color
    let pill: Color
}

// 順序/名稱/路由/顏色照盒子版 MainActivity.java TITLES/DETAILS/ROUTES/CATEGORY_COLORS
let kCategories: [Category] = [
    .init(id: 0, title: "月刊學習影音", detail: "看影片和唱歌", route: "/monthly_learn", icon: "cat_learn", color: Color(red: 1.0, green: 0.914, blue: 0.686), pill: Color(red: 0.96, green: 0.62, blue: 0.72)),
    .init(id: 1, title: "月刊有聲書", detail: "聽月刊故事", route: "/monthly_audiobook", icon: "cat_audio", color: Color(red: 1.0, green: 0.878, blue: 0.812), pill: Color(red: 0.98, green: 0.66, blue: 0.25)),
    .init(id: 2, title: "本週主題", detail: "找本週的活動", route: "/weekly_theme", icon: "cat_weekly", color: Color(red: 0.871, green: 0.937, blue: 0.827), pill: Color(red: 0.45, green: 0.62, blue: 0.92)),
    .init(id: 3, title: "巧連智PLUS", detail: "探索學習專區", route: "/benesse_plus", icon: "cat_plus", color: Color(red: 0.929, green: 0.894, blue: 0.980), pill: Color(red: 0.35, green: 0.65, blue: 0.88)),
    .init(id: 4, title: "遊戲樂園", detail: "開啟互動遊戲", route: "/game/map", icon: "cat_game", color: Color(red: 1.0, green: 0.875, blue: 0.875), pill: Color(red: 0.42, green: 0.78, blue: 0.58)),
    .init(id: 5, title: "奇酷網影音", detail: "看奇酷網影片", route: "/kidscool_video", icon: "cat_kids", color: Color(red: 0.863, green: 0.933, blue: 0.976), pill: Color(red: 0.72, green: 0.55, blue: 0.85)),
]

// TvLibrary.VERSIONS
let kEditions = ["寶寶版", "幼幼版", "快樂版", "成長版", "學習版"]

struct Item: Codable, Identifiable, Hashable {
    var name: String
    var action: String
    var value: String?
    var image: String?
    var children: [Item]?
    var id: String { action + "|" + (value ?? "") + "|" + name }
    enum CodingKeys: String, CodingKey { case name, action, value, image, children }
    init(name: String, action: String, value: String?, image: String?, children: [Item]?) {
        self.name = name; self.action = action; self.value = value
        self.image = (image?.isEmpty == false) ? image : nil
        self.children = children.map { Array($0.prefix(120)) }
    }
    // 容錯解碼：缺欄位/型別異常給預設，不整批失敗
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil ?? ""
        action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? nil ?? ""
        value = (try? c.decodeIfPresent(String.self, forKey: .value)) ?? nil
        let img = (try? c.decodeIfPresent(String.self, forKey: .image)) ?? nil
        image = (img?.isEmpty == false) ? img : nil
        children = ((try? c.decodeIfPresent([Item].self, forKey: .children)) ?? nil).map { Array($0.prefix(120)) }
    }
}

enum CatalogStatus: String {
    case success = "SUCCESS"
    case emptyValid = "EMPTY_VALID"
    case notLoggedIn = "NOT_LOGGED_IN"
    case subscriptionExpired = "SUBSCRIPTION_EXPIRED"
    case parseFailed = "PARSE_FAILED"
    case networkError = "NETWORK_ERROR"
    case timeout = "TIMEOUT"
    case partialFailure = "PARTIAL_FAILURE"

    var userMessage: String {
        switch self {
        case .success, .emptyValid: return "目前沒有內容"
        case .notLoggedIn: return "需要先登入會員"
        case .subscriptionExpired: return "此內容需要符合官網的會員方案"
        case .parseFailed: return "讀不到這個清單，可重試或返回"
        case .networkError: return "網路連不上，可重試或返回"
        case .timeout: return "讀取太久，可重試或返回"
        case .partialFailure: return "部分內容需要登入或會員方案"
        }
    }
}

enum PageKind {
    case editions(category: Int)                 // 版別選擇（本地資料）
    case remote(kind: String, path: String, year: String?)
    case children(items: [Item])                 // 有聲書期數→故事（本地資料）
}

struct Page: Identifiable {
    let id = UUID()
    var title: String
    var kind: PageKind
    var category: Int
    var items: [Item]? = nil                     // nil = 載入中
    var status: CatalogStatus? = nil
    var focusID: String? = nil                   // 返回時捲回的位置
}
