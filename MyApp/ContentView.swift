import SwiftUI
import AVKit

// MARK: - Models

struct FlexString: Decodable, Hashable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(Int(d)) }
        else { value = "" }
    }
}

struct Site: Identifiable, Decodable, Hashable {
    let key: String
    let name: String
    let type: Int
    let api: String
    var id: String { key + api }
    enum CodingKeys: String, CodingKey { case key, name, type, api }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = (try? c.decode(String.self, forKey: .key)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? key
        type = (try? c.decode(Int.self, forKey: .type)) ?? 0
        api = (try? c.decode(String.self, forKey: .api)) ?? ""
    }
}

struct TVBoxConfig: Decodable {
    let sites: [Site]
}

struct Category: Identifiable, Decodable, Hashable {
    let type_id: FlexString
    let type_name: String
    var id: String { type_id.value }
}

struct VodItem: Identifiable, Hashable, Codable {
    let vod_id: FlexString
    let vod_name: String
    let vod_pic: String?
    let type_name: String?
    let vod_year: FlexString?
    let vod_remarks: String?
    let vod_content: String?
    let vod_play_from: String?
    let vod_play_url: String?
    var sourceKey: String = ""
    var sourceName: String = ""
    var id: String { sourceKey + "-" + vod_id.value }

    enum CodingKeys: String, CodingKey {
        case vod_id, vod_name, vod_pic, type_name, vod_year, vod_remarks
        case vod_content, vod_play_from, vod_play_url, sourceKey, sourceName
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vod_id = (try? c.decode(FlexString.self, forKey: .vod_id)) ?? FlexString(value: "")
        vod_name = (try? c.decode(String.self, forKey: .vod_name)) ?? ""
        vod_pic = try? c.decode(String.self, forKey: .vod_pic)
        type_name = try? c.decode(String.self, forKey: .type_name)
        vod_year = try? c.decode(FlexString.self, forKey: .vod_year)
        vod_remarks = try? c.decode(String.self, forKey: .vod_remarks)
        vod_content = try? c.decode(String.self, forKey: .vod_content)
        vod_play_from = try? c.decode(String.self, forKey: .vod_play_from)
        vod_play_url = try? c.decode(String.self, forKey: .vod_play_url)
        sourceKey = (try? c.decode(String.self, forKey: .sourceKey)) ?? ""
        sourceName = (try? c.decode(String.self, forKey: .sourceName)) ?? ""
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vod_id.value, forKey: .vod_id)
        try c.encode(vod_name, forKey: .vod_name)
        try c.encodeIfPresent(vod_pic, forKey: .vod_pic)
        try c.encodeIfPresent(type_name, forKey: .type_name)
        try c.encodeIfPresent(vod_year?.value, forKey: .vod_year)
        try c.encodeIfPresent(vod_remarks, forKey: .vod_remarks)
        try c.encodeIfPresent(vod_content, forKey: .vod_content)
        try c.encodeIfPresent(vod_play_from, forKey: .vod_play_from)
        try c.encodeIfPresent(vod_play_url, forKey: .vod_play_url)
        try c.encode(sourceKey, forKey: .sourceKey)
        try c.encode(sourceName, forKey: .sourceName)
    }
    static func == (a: VodItem, b: VodItem) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension FlexString: Encodable {
    init(value: String) { self.value = value }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

struct CMSResponse: Decodable {
    let page: FlexString?
    let pagecount: FlexString?
    let list: [VodItem]?
    let `class`: [Category]?
}

struct Episode: Identifiable, Hashable {
    let name: String
    let url: String
    var id: String { name + url }
}

struct PlayLine: Identifiable, Hashable {
    let name: String
    let episodes: [Episode]
    var id: String { name }
}

// MARK: - API

enum APIError: LocalizedError {
    case badURL, badResponse(String)
    var errorDescription: String? {
        switch self {
        case .badURL: return "地址格式不对"
        case .badResponse(let m): return m
        }
    }
}

struct API {
    static func fetch<T: Decodable>(_ urlString: String) async throws -> T {
        guard let url = URL(string: urlString) else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)",
                     forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw APIError.badResponse("服务器返回 \(http.statusCode)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func loadSites(configURL: String) async throws -> [Site] {
        let config: TVBoxConfig = try await fetch(configURL)
        return config.sites.filter { $0.type == 1 && $0.api.hasPrefix("http") }
    }

    static func cmsURL(api: String, params: [String: String]) -> String {
        var comps = URLComponents(string: api)
        var items = comps?.queryItems ?? []
        for (k, v) in params { items.append(URLQueryItem(name: k, value: v)) }
        comps?.queryItems = items
        return comps?.url?.absoluteString ?? api
    }

    static func list(site: Site, category: String?, page: Int) async throws -> CMSResponse {
        var params = ["ac": "list", "pg": String(page)]
        if let category, !category.isEmpty { params["t"] = category }
        var resp: CMSResponse = try await fetch(cmsURL(api: site.api, params: params))
        resp = tag(resp, site: site)
        return resp
    }

    static func search(site: Site, keyword: String) async throws -> [VodItem] {
        let resp: CMSResponse = try await fetch(
            cmsURL(api: site.api, params: ["ac": "list", "wd": keyword, "pg": "1"]))
        return tag(resp, site: site).list ?? []
    }

    static func detail(site: Site, id: String) async throws -> VodItem? {
        let resp: CMSResponse = try await fetch(
            cmsURL(api: site.api, params: ["ac": "detail", "ids": id]))
        return tag(resp, site: site).list?.first
    }

    private static func tag(_ resp: CMSResponse, site: Site) -> CMSResponse {
        var items = resp.list ?? []
        for i in items.indices {
            items[i].sourceKey = site.key
            items[i].sourceName = site.name
        }
        return CMSResponse(page: resp.page, pagecount: resp.pagecount,
                           list: items, class: resp.class)
    }

    static func playLines(item: VodItem) -> [PlayLine] {
        guard let urls = item.vod_play_url, !urls.isEmpty else { return [] }
        let froms = (item.vod_play_from ?? "").components(separatedBy: "$$$")
        let groups = urls.components(separatedBy: "$$$")
        var lines: [PlayLine] = []
        for (idx, group) in groups.enumerated() {
            var episodes: [Episode] = []
            for part in group.components(separatedBy: "#") where !part.isEmpty {
                let pair = part.components(separatedBy: "$")
                if pair.count >= 2 {
                    episodes.append(Episode(name: pair[0], url: pair[1]))
                } else if part.hasPrefix("http") {
                    episodes.append(Episode(name: "播放", url: part))
                }
            }
            if !episodes.isEmpty {
                let name = idx < froms.count && !froms[idx].isEmpty
                    ? froms[idx] : "线路\(idx + 1)"
                lines.append(PlayLine(name: name, episodes: episodes))
            }
        }
        return lines
    }
}

// MARK: - Store

final class Store: ObservableObject {
    @Published var sites: [Site] = []
    @Published var favorites: [VodItem] = []
    @Published var history: [VodItem] = []

    init() {
        favorites = Self.load("favorites")
        history = Self.load("history")
    }
    private static func load(_ key: String) -> [VodItem] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([VodItem].self, from: data)
        else { return [] }
        return items
    }
    private func save(_ items: [VodItem], _ key: String) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    func toggleFavorite(_ item: VodItem) {
        if favorites.contains(item) { favorites.removeAll { $0 == item } }
        else { favorites.insert(item, at: 0) }
        save(favorites, "favorites")
    }
    func isFavorite(_ item: VodItem) -> Bool { favorites.contains(item) }
    func addHistory(_ item: VodItem) {
        history.removeAll { $0 == item }
        history.insert(item, at: 0)
        if history.count > 50 { history = Array(history.prefix(50)) }
        save(history, "history")
    }
}

// MARK: - Views

struct ContentView: View {
    @AppStorage("configURL") private var configURL = ""
    @StateObject private var store = Store()

    var body: some View {
        Group {
            if configURL.isEmpty {
                SetupView()
            } else {
                TabView {
                    HomeView().tabItem { Label("首页", systemImage: "house.fill") }
                    SearchView().tabItem { Label("搜索", systemImage: "magnifyingglass") }
                    FavoritesView().tabItem { Label("收藏", systemImage: "star.fill") }
                    SettingsView().tabItem { Label("设置", systemImage: "gearshape.fill") }
                }
                .tint(.red)
            }
        }
        .environmentObject(store)
        .preferredColorScheme(.dark)
    }
}

struct SetupView: View {
    @AppStorage("configURL") private var configURL = ""
    @State private var draft = ""
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 56)).foregroundStyle(.red)
            Text("LYTV").font(.largeTitle.bold())
            Text("填入你的 TVBox 配置地址").foregroundStyle(.secondary)
            TextField("http://你的域名/api/tvbox/config?...", text: $draft)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .autocapitalization(.none)
                .autocorrectionDisabled()
                .padding(.horizontal, 24)
            Button("保存并进入") {
                configURL = draft.trimmingCharacters(in: .whitespaces)
            }
            .buttonStyle(.borderedProminent).tint(.red)
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
    }
}

struct PosterCard: View {
    let item: VodItem
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AsyncImage(url: URL(string: item.vod_pic ?? "")) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    ZStack {
                        Color.gray.opacity(0.3)
                        Image(systemName: "film").foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .clipped()
            .cornerRadius(10)
            Text(item.vod_name).font(.subheadline).lineLimit(1)
            Text(item.vod_remarks ?? item.type_name ?? "")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct HomeView: View {
    @AppStorage("configURL") private var configURL = ""
    @EnvironmentObject var store: Store
    @State private var site: Site?
    @State private var categories: [Category] = []
    @State private var category: String?
    @State private var items: [VodItem] = []
    @State private var page = 1
    @State private var pageCount = 1
    @State private var loading = false
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 12)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !store.sites.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.sites) { s in
                                chip(s.name, selected: site?.id == s.id) {
                                    site = s; category = nil
                                    Task { await reload() }
                                }
                            }
                        }.padding(.horizontal).padding(.vertical, 8)
                    }
                }
                if !categories.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("全部", selected: category == nil) {
                                category = nil; Task { await reload() }
                            }
                            ForEach(categories) { c in
                                chip(c.type_name, selected: category == c.id) {
                                    category = c.id; Task { await reload() }
                                }
                            }
                        }.padding(.horizontal).padding(.bottom, 8)
                    }
                }
                content
            }
            .navigationTitle("LYTV")
            .task { await loadSites() }
            .refreshable { await reload() }
        }
    }

    @ViewBuilder private var content: some View {
        if loading && items.isEmpty {
            Spacer(); ProgressView("加载中…"); Spacer()
        } else if let error, items.isEmpty {
            Spacer()
            VStack(spacing: 12) {
                Text(error).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal)
                Button("重试") { Task { await reload() } }
                    .buttonStyle(.borderedProminent).tint(.red)
            }
            Spacer()
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(items) { item in
                        NavigationLink(value: item) { PosterCard(item: item) }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == items.last?.id { Task { await loadMore() } }
                            }
                    }
                }.padding()
                if loading { ProgressView().padding() }
            }
            .navigationDestination(for: VodItem.self) { DetailView(item: $0) }
        }
    }

    private func chip(_ title: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(selected ? Color.red : Color.gray.opacity(0.25))
                .foregroundStyle(.white).cornerRadius(16)
        }
    }

    private func loadSites() async {
        if store.sites.isEmpty {
            do {
                store.sites = try await API.loadSites(configURL: configURL)
                if store.sites.isEmpty { error = "配置里没有可用的 CMS 源" }
            } catch {
                self.error = "配置加载失败：\(error.localizedDescription)"
            }
        }
        if site == nil { site = store.sites.first }
        if items.isEmpty { await reload() }
    }

    private func reload() async {
        guard let site else { return }
        page = 1; loading = true; error = nil
        do {
            let resp = try await API.list(site: site, category: category, page: 1)
            items = resp.list ?? []
            if let cats = resp.class, !cats.isEmpty { categories = cats }
            pageCount = Int(resp.pagecount?.value ?? "1") ?? 1
        } catch {
            self.error = "加载失败：\(error.localizedDescription)"
        }
        loading = false
    }

    private func loadMore() async {
        guard let site, !loading, page < pageCount else { return }
        loading = true
        do {
            let resp = try await API.list(site: site, category: category, page: page + 1)
            page += 1
            items.append(contentsOf: resp.list ?? [])
        } catch { }
        loading = false
    }
}

struct SearchView: View {
    @EnvironmentObject var store: Store
    @State private var keyword = ""
    @State private var results: [VodItem] = []
    @State private var loading = false
    @State private var searched = false
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("全站搜索中…")
                } else if searched && results.isEmpty {
                    Text("没有找到").foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(results) { item in
                                NavigationLink(value: item) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        PosterCard(item: item)
                                        Text(item.sourceName).font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }.padding()
                    }
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $keyword, prompt: "片名 / 演员")
            .onSubmit(of: .search) { Task { await search() } }
            .navigationDestination(for: VodItem.self) { DetailView(item: $0) }
        }
    }

    private func search() async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty, !store.sites.isEmpty else { return }
        loading = true; searched = true
        var all: [VodItem] = []
        await withTaskGroup(of: [VodItem].self) { group in
            for site in store.sites.prefix(12) {
                group.addTask { (try? await API.search(site: site, keyword: kw)) ?? [] }
            }
            for await part in group { all.append(contentsOf: part) }
        }
        results = all
        loading = false
    }
}

struct FavoritesView: View {
    @EnvironmentObject var store: Store
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 12)]
    var body: some View {
        NavigationStack {
            ScrollView {
                if !store.history.isEmpty {
                    sectionTitle("最近观看")
                    grid(store.history)
                }
                sectionTitle("我的收藏")
                if store.favorites.isEmpty {
                    Text("还没有收藏").foregroundStyle(.secondary).padding()
                } else {
                    grid(store.favorites)
                }
            }
            .navigationTitle("收藏")
            .navigationDestination(for: VodItem.self) { DetailView(item: $0) }
        }
    }
    private func sectionTitle(_ t: String) -> some View {
        HStack { Text(t).font(.headline); Spacer() }
            .padding(.horizontal).padding(.top, 12)
    }
    private func grid(_ items: [VodItem]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items) { item in
                NavigationLink(value: item) { PosterCard(item: item) }
                    .buttonStyle(.plain)
            }
        }.padding()
    }
}

struct SettingsView: View {
    @AppStorage("configURL") private var configURL = ""
    @EnvironmentObject var store: Store
    @State private var draft = ""
    @State private var message: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("TVBox 配置地址") {
                    TextField("配置地址", text: $draft)
                        .keyboardType(.URL).autocapitalization(.none)
                        .autocorrectionDisabled()
                    Button("保存并重新加载源") {
                        configURL = draft.trimmingCharacters(in: .whitespaces)
                        store.sites = []
                        Task {
                            do {
                                store.sites = try await API.loadSites(configURL: configURL)
                                message = "已加载 \(store.sites.count) 个源"
                            } catch {
                                message = "加载失败：\(error.localizedDescription)"
                            }
                        }
                    }
                    if let message { Text(message).font(.footnote)
                        .foregroundStyle(.secondary) }
                }
                Section("当前源（\(store.sites.count)）") {
                    ForEach(store.sites) { s in Text(s.name) }
                }
                Section {
                    Button("清空收藏和记录", role: .destructive) {
                        store.favorites = []; store.history = []
                    }
                }
            }
            .navigationTitle("设置")
            .onAppear { draft = configURL }
        }
    }
}

struct DetailView: View {
    let item: VodItem
    @EnvironmentObject var store: Store
    @State private var detail: VodItem?
    @State private var lineIndex = 0
    @State private var playing: Episode?
    @State private var loading = true
    @State private var error: String?

    private var lines: [PlayLine] {
        guard let detail else { return [] }
        return API.playLines(item: detail)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if loading {
                    ProgressView("加载详情…").frame(maxWidth: .infinity)
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                } else if lines.isEmpty {
                    Text("这个源没有播放地址，换个源试试")
                        .foregroundStyle(.secondary)
                } else {
                    if lines.count > 1 {
                        Picker("线路", selection: $lineIndex) {
                            ForEach(lines.indices, id: \.self) { i in
                                Text(lines[i].name).tag(i)
                            }
                        }.pickerStyle(.segmented)
                    }
                    Text("选集").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)],
                              spacing: 10) {
                        ForEach(lines[min(lineIndex, lines.count - 1)].episodes) { ep in
                            Button(ep.name) { playing = ep }
                                .font(.subheadline)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .background(Color.gray.opacity(0.25))
                                .foregroundStyle(.white)
                                .cornerRadius(8)
                        }
                    }
                }
                if let content = detail?.vod_content, !content.isEmpty {
                    Text("简介").font(.headline)
                    Text(stripHTML(content)).font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }.padding()
        }
        .navigationTitle(item.vod_name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                store.toggleFavorite(detail ?? item)
            } label: {
                Image(systemName: store.isFavorite(detail ?? item)
                      ? "star.fill" : "star")
            }
        }
        .fullScreenCover(item: $playing) { ep in
            PlayerView(episode: ep, title: item.vod_name)
        }
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: URL(string: item.vod_pic ?? "")) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: Color.gray.opacity(0.3)
                }
            }
            .frame(width: 110, height: 155).clipped().cornerRadius(10)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.vod_name).font(.title3.bold())
                Text([item.type_name, item.vod_year?.value, item.vod_remarks]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                    .joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("源：\(item.sourceName)").font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
        }
    }

    private func load() async {
        guard let site = store.sites.first(where: { $0.key == item.sourceKey })
        else {
            detail = item; loading = false
            if API.playLines(item: item).isEmpty {
                error = "源已变更，请从首页重新进入"
            }
            return
        }
        do {
            detail = try await API.detail(site: site, id: item.vod_id.value) ?? item
            store.addHistory(detail ?? item)
        } catch {
            self.error = "详情加载失败：\(error.localizedDescription)"
        }
        loading = false
    }

    private func stripHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "",
                               options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct PlayerView: View {
    let episode: Episode
    let title: String
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
                player?.pause(); dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title).foregroundStyle(.white.opacity(0.85))
            }.padding()
        }
        .onAppear {
            if let url = URL(string: episode.url) {
                let p = AVPlayer(url: url)
                player = p
                p.play()
            }
        }
        .onDisappear { player?.pause() }
    }
}
