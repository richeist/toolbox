import SwiftUI
import AVKit

// MoonTV iOS client: native UI, data from the user's own MoonTV server.

struct FlexString: Decodable, Hashable {
    let value: String
    init(value: String) { self.value = value }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let d = try? c.decode(Double.self) { value = String(Int(d)) }
        else { value = "" }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(value)
    }
}
extension FlexString: Encodable {}

struct Video: Identifiable, Hashable, Codable {
    let id: FlexString
    let title: String
    let poster: String?
    let episodes: [String]?
    let source: String?
    let source_name: String?
    let year: FlexString?
    let desc: String?
    let type_name: String?
    var uid: String { (source ?? "") + "-" + id.value }

    enum CodingKeys: String, CodingKey {
        case id, title, poster, episodes, source, source_name, year, desc, type_name
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(FlexString.self, forKey: .id)) ?? FlexString(value: "")
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        poster = try? c.decode(String.self, forKey: .poster)
        episodes = try? c.decode([String].self, forKey: .episodes)
        source = try? c.decode(String.self, forKey: .source)
        source_name = try? c.decode(String.self, forKey: .source_name)
        year = try? c.decode(FlexString.self, forKey: .year)
        desc = try? c.decode(String.self, forKey: .desc)
        type_name = try? c.decode(String.self, forKey: .type_name)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id.value, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(poster, forKey: .poster)
        try c.encodeIfPresent(episodes, forKey: .episodes)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(source_name, forKey: .source_name)
        try c.encodeIfPresent(year?.value, forKey: .year)
        try c.encodeIfPresent(desc, forKey: .desc)
        try c.encodeIfPresent(type_name, forKey: .type_name)
    }
    static func == (a: Video, b: Video) -> Bool { a.uid == b.uid }
    func hash(into hasher: inout Hasher) { hasher.combine(uid) }
}

struct DoubanItem: Identifiable, Decodable, Hashable {
    let id: FlexString
    let title: String
    let poster: String?
    let rate: FlexString?
    let year: FlexString?
    var uid: String { id.value + title }
}

struct DoubanResponse: Decodable { let list: [DoubanItem]? }
struct SearchResponse: Decodable { let results: [Video]? }

enum APIError: LocalizedError {
    case badURL, message(String)
    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址格式不对"
        case .message(let m): return m
        }
    }
}

struct MoonAPI {
    let base: String
    init(server: String) {
        var s = server.trimmingCharacters(in: .whitespaces)
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        base = s
    }

    private func request(_ path: String, params: [String: String] = [:]) -> URLRequest? {
        var comps = URLComponents(string: base + path)
        if !params.isEmpty {
            comps?.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)",
                     forHTTPHeaderField: "User-Agent")
        return req
    }

    private func get<T: Decodable>(_ path: String,
                                   params: [String: String] = [:]) async throws -> T {
        guard let req = request(path, params: params) else { throw APIError.badURL }
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw APIError.message("未登录或密码不对，去设置里登录")
            }
            if http.statusCode != 200 {
                throw APIError.message("服务器返回 \(http.statusCode)")
            }
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw APIError.message("数据解析失败，确认这是 MoonTV 地址") }
    }

    func login(username: String, password: String) async throws {
        guard var req = request("/api/login") else { throw APIError.badURL }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: String] = ["password": password]
        if !username.isEmpty { body["username"] = username }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw APIError.message("登录失败（\(http.statusCode)），检查账号密码")
        }
    }

    func douban(type: String, tag: String, pageStart: Int) async throws -> [DoubanItem] {
        let resp: DoubanResponse = try await get("/api/douban", params: [
            "type": type, "tag": tag, "pageSize": "24",
            "pageStart": String(pageStart)])
        return resp.list ?? []
    }

    func search(_ keyword: String) async throws -> [Video] {
        let resp: SearchResponse = try await get("/api/search", params: ["q": keyword])
        return resp.results ?? []
    }

    func detail(source: String, id: String) async throws -> Video {
        try await get("/api/detail", params: ["source": source, "id": id])
    }
}

final class Store: ObservableObject {
    @Published var favorites: [Video] = []
    @Published var history: [Video] = []
    init() {
        favorites = Self.load("fav")
        history = Self.load("hist")
    }
    private static func load(_ key: String) -> [Video] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let items = try? JSONDecoder().decode([Video].self, from: data)
        else { return [] }
        return items
    }
    private func save(_ items: [Video], _ key: String) {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    func toggleFavorite(_ v: Video) {
        if favorites.contains(v) { favorites.removeAll { $0 == v } }
        else { favorites.insert(v, at: 0) }
        save(favorites, "fav")
    }
    func isFavorite(_ v: Video) -> Bool { favorites.contains(v) }
    func addHistory(_ v: Video) {
        history.removeAll { $0 == v }
        history.insert(v, at: 0)
        if history.count > 50 { history = Array(history.prefix(50)) }
        save(history, "hist")
    }
    func clearAll() {
        favorites = []; history = []
        save(favorites, "fav"); save(history, "hist")
    }
}

// MARK: - Views

struct ContentView: View {
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("theme") private var theme = "dark"
    @StateObject private var store = Store()
    var body: some View {
        Group {
            if serverURL.isEmpty {
                SetupView()
            } else {
                TabView {
                    HomeView().tabItem { Label("首页", systemImage: "house.fill") }
                    SearchView().tabItem { Label("搜索", systemImage: "magnifyingglass") }
                    FavoritesView().tabItem { Label("收藏", systemImage: "star.fill") }
                    SettingsView().tabItem { Label("设置", systemImage: "gearshape.fill") }
                }.tint(.red)
            }
        }
        .environmentObject(store)
        .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
    }
}

struct SetupView: View {
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("username") private var username = ""
    @State private var draft = ""
    @State private var user = ""
    @State private var password = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 56)).foregroundStyle(.red)
            Text("LYTV").font(.largeTitle.bold())
            Text("填你的 MoonTV 服务器地址").foregroundStyle(.secondary)
            TextField("https://你的域名", text: $draft)
                .textFieldStyle(.roundedBorder).keyboardType(.URL)
                .autocapitalization(.none).autocorrectionDisabled()
            TextField("用户名（没有可空）", text: $user)
                .textFieldStyle(.roundedBorder)
                .autocapitalization(.none).autocorrectionDisabled()
            SecureField("访问密码（没有可空）", text: $password)
                .textFieldStyle(.roundedBorder)
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button(busy ? "连接中…" : "保存并进入") { Task { await enter() } }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(busy || draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(24)
    }

    private func enter() async {
        busy = true; message = nil
        let server = draft.trimmingCharacters(in: .whitespaces)
        if !password.isEmpty {
            do {
                try await MoonAPI(server: server)
                    .login(username: user, password: password)
            } catch {
                message = error.localizedDescription
                busy = false
                return
            }
        }
        username = user
        serverURL = server
        busy = false
    }
}

struct Poster: View {
    let url: String?
    var body: some View {
        AsyncImage(url: URL(string: url ?? "")) { phase in
            switch phase {
            case .success(let image): image.resizable().scaledToFill()
            default:
                ZStack {
                    Color.gray.opacity(0.3)
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
            }
        }
        .frame(height: 170).frame(maxWidth: .infinity)
        .clipped().cornerRadius(10)
    }
}

struct HomeView: View {
    @AppStorage("serverURL") private var serverURL = ""
    @State private var type = "movie"
    @State private var tag = "热门"
    @State private var items: [DoubanItem] = []
    @State private var loading = false
    @State private var error: String?

    private let movieTags = ["热门", "最新", "豆瓣高分", "冷门佳片", "华语", "欧美", "韩国", "日本"]
    private let tvTags = ["热门", "国产剧", "美剧", "英剧", "韩剧", "日剧", "港剧", "日本动画", "综艺", "纪录片"]
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 12)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $type) {
                    Text("电影").tag("movie")
                    Text("电视剧").tag("tv")
                }
                .pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
                .onChange(of: type) { _, _ in
                    tag = "热门"; Task { await reload() }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(type == "movie" ? movieTags : tvTags, id: \.self) { t in
                            Button(t) { tag = t; Task { await reload() } }
                                .font(.subheadline)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(tag == t ? Color.red
                                            : Color.gray.opacity(0.25))
                                .foregroundStyle(.white).cornerRadius(16)
                        }
                    }.padding(.horizontal).padding(.vertical, 8)
                }
                content
            }
            .navigationTitle("LYTV")
            .task { if items.isEmpty { await reload() } }
            .refreshable { await reload() }
            .navigationDestination(for: String.self) { title in
                SearchResultsView(keyword: title)
            }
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
                    ForEach(items, id: \.uid) { item in
                        NavigationLink(value: item.title) {
                            VStack(alignment: .leading, spacing: 6) {
                                Poster(url: item.poster)
                                Text(item.title).font(.subheadline).lineLimit(1)
                                Text([item.rate?.value.map { "★ " + $0 },
                                      item.year?.value]
                                    .compactMap { $0 }.joined(separator: "  "))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }.buttonStyle(.plain)
                            .onAppear {
                                if item.uid == items.last?.uid {
                                    Task { await loadMore() }
                                }
                            }
                    }
                }.padding()
                if loading { ProgressView().padding() }
            }
        }
    }

    private func reload() async {
        loading = true; error = nil
        do {
            items = try await MoonAPI(server: serverURL)
                .douban(type: type, tag: tag, pageStart: 0)
        } catch {
            self.error = "加载失败：\(error.localizedDescription)"
        }
        loading = false
    }

    private func loadMore() async {
        guard !loading else { return }
        loading = true
        if let more = try? await MoonAPI(server: serverURL)
            .douban(type: type, tag: tag, pageStart: items.count) {
            items.append(contentsOf: more)
        }
        loading = false
    }
}

struct SearchView: View {
    @State private var keyword = ""
    @State private var submitted = ""
    var body: some View {
        NavigationStack {
            Group {
                if submitted.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.largeTitle).foregroundStyle(.secondary)
                        Text("搜片名、演员").foregroundStyle(.secondary)
                    }
                } else {
                    SearchResultsView(keyword: submitted)
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $keyword, prompt: "片名 / 演员")
            .onSubmit(of: .search) {
                submitted = keyword.trimmingCharacters(in: .whitespaces)
            }
        }
    }
}

struct SearchResultsView: View {
    let keyword: String
    @AppStorage("serverURL") private var serverURL = ""
    @State private var results: [Video] = []
    @State private var loading = true
    @State private var error: String?
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 12)]

    var body: some View {
        Group {
            if loading {
                ProgressView("全站搜索中…")
            } else if let error {
                VStack(spacing: 12) {
                    Text(error).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.horizontal)
                    Button("重试") { Task { await search() } }
                        .buttonStyle(.borderedProminent).tint(.red)
                }
            } else if results.isEmpty {
                Text("没有找到").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(results) { v in
                            NavigationLink(value: v) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Poster(url: v.poster)
                                    Text(v.title).font(.subheadline).lineLimit(1)
                                    Text(v.source_name ?? "")
                                        .font(.caption).foregroundStyle(.red)
                                        .lineLimit(1)
                                }
                            }.buttonStyle(.plain)
                        }
                    }.padding()
                }
            }
        }
        .navigationTitle(keyword)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: Video.self) { DetailView(video: $0) }
        .task(id: keyword) { await search() }
    }

    private func search() async {
        loading = true; error = nil
        do {
            results = try await MoonAPI(server: serverURL).search(keyword)
        } catch {
            self.error = "搜索失败：\(error.localizedDescription)"
        }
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
                    title("最近观看"); grid(store.history)
                }
                title("我的收藏")
                if store.favorites.isEmpty {
                    Text("还没有收藏").foregroundStyle(.secondary).padding()
                } else { grid(store.favorites) }
            }
            .navigationTitle("收藏")
            .navigationDestination(for: Video.self) { DetailView(video: $0) }
        }
    }
    private func title(_ t: String) -> some View {
        HStack { Text(t).font(.headline); Spacer() }
            .padding(.horizontal).padding(.top, 12)
    }
    private func grid(_ videos: [Video]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(videos) { v in
                NavigationLink(value: v) {
                    VStack(alignment: .leading, spacing: 6) {
                        Poster(url: v.poster)
                        Text(v.title).font(.subheadline).lineLimit(1)
                    }
                }.buttonStyle(.plain)
            }
        }.padding()
    }
}

struct SettingsView: View {
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("username") private var username = ""
    @AppStorage("theme") private var theme = "dark"
    @AppStorage("autoNext") private var autoNext = true
    @EnvironmentObject var store: Store
    @State private var draft = ""
    @State private var user = ""
    @State private var password = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section("MoonTV 接口") {
                    TextField("服务器地址", text: $draft)
                        .keyboardType(.URL).autocapitalization(.none)
                        .autocorrectionDisabled()
                    TextField("用户名（没有可空）", text: $user)
                        .autocapitalization(.none).autocorrectionDisabled()
                    SecureField("访问密码（没有可空）", text: $password)
                    Button(busy ? "连接中…" : "保存并登录") {
                        Task { await save() }
                    }.disabled(busy)
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("播放") {
                    Toggle("自动连播下一集", isOn: $autoNext)
                }
                Section("外观") {
                    Picker("主题", selection: $theme) {
                        Text("深色").tag("dark")
                        Text("浅色").tag("light")
                        Text("跟随系统").tag("auto")
                    }
                }
                Section("数据") {
                    Button("清空收藏和观看记录", role: .destructive) {
                        store.clearAll()
                    }
                    Button("退出当前接口", role: .destructive) {
                        serverURL = ""
                    }
                }
                Section("关于") {
                    LabeledContent("应用", value: "LYTV")
                    LabeledContent("版本", value: "1.0")
                    LabeledContent("当前接口", value: serverURL)
                }
            }
            .navigationTitle("设置")
            .onAppear { draft = serverURL; user = username }
        }
    }

    private func save() async {
        busy = true; message = nil
        let server = draft.trimmingCharacters(in: .whitespaces)
        if !password.isEmpty {
            do {
                try await MoonAPI(server: server)
                    .login(username: user, password: password)
                message = "登录成功，已保存"
            } catch {
                message = error.localizedDescription
                busy = false
                return
            }
        } else {
            message = "已保存"
        }
        username = user
        serverURL = server
        busy = false
    }
}

struct DetailView: View {
    let video: Video
    @AppStorage("serverURL") private var serverURL = ""
    @EnvironmentObject var store: Store
    @State private var detail: Video?
    @State private var loading = true
    @State private var playing: PlayItem?

    struct PlayItem: Identifiable {
        let index: Int
        let url: String
        var id: String { "\(index)-\(url)" }
    }

    private var episodes: [String] { detail?.episodes ?? video.episodes ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Poster(url: video.poster)
                        .frame(width: 110, height: 155)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(video.title).font(.title3.bold())
                        Text([video.type_name, video.year?.value]
                            .compactMap { $0 }.filter { !$0.isEmpty }
                            .joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("源：\(video.source_name ?? "")")
                            .font(.caption).foregroundStyle(.red)
                    }
                    Spacer()
                }
                if loading && episodes.isEmpty {
                    ProgressView("加载选集…").frame(maxWidth: .infinity)
                } else if episodes.isEmpty {
                    Text("没有播放地址，换个源试试").foregroundStyle(.secondary)
                } else {
                    Text("选集（\(episodes.count)）").font(.headline)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 10)],
                              spacing: 10) {
                        ForEach(episodes.indices, id: \.self) { i in
                            Button(episodes.count == 1 ? "播放" : "第\(i + 1)集") {
                                playing = PlayItem(index: i, url: episodes[i])
                                store.addHistory(detail ?? video)
                            }
                            .font(.subheadline).padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(Color.gray.opacity(0.25))
                            .foregroundStyle(.white).cornerRadius(8)
                        }
                    }
                }
                if let desc = detail?.desc ?? video.desc, !desc.isEmpty {
                    Text("简介").font(.headline)
                    Text(desc).font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding()
        }
        .navigationTitle(video.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { store.toggleFavorite(detail ?? video) } label: {
                Image(systemName: store.isFavorite(detail ?? video)
                      ? "star.fill" : "star")
            }
        }
        .fullScreenCover(item: $playing) { item in
            PlayerView(episodes: episodes, startIndex: item.index)
        }
        .task { await load() }
    }

    private func load() async {
        if let source = video.source {
            detail = try? await MoonAPI(server: serverURL)
                .detail(source: source, id: video.id.value)
        }
        loading = false
    }
}

struct PlayerView: View {
    let episodes: [String]
    let startIndex: Int
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoNext") private var autoNext = true
    @State private var player: AVPlayer?
    @State private var index = 0
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Button { player?.pause(); dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title).foregroundStyle(.white.opacity(0.85))
                }
                if episodes.count > 1 {
                    Text("第\(index + 1)/\(episodes.count)集")
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Button("下一集") { play(index + 1) }
                        .foregroundStyle(.white)
                        .disabled(index + 1 >= episodes.count)
                }
            }.padding()
        }
        .onAppear {
            index = startIndex
            play(startIndex)
            NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: nil, queue: .main) { _ in
                if autoNext { play(index + 1) }
            }
        }
        .onDisappear { player?.pause() }
    }
    private func play(_ i: Int) {
        guard episodes.indices.contains(i),
              let u = URL(string: episodes[i]) else { return }
        index = i
        let p = AVPlayer(url: u)
        player = p
        p.play()
    }
}
