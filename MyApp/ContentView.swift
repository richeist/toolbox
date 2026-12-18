import SwiftUI
import WebKit

final class WebModel: ObservableObject {
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    weak var webView: WKWebView?

    func load(_ urlString: String) {
        var text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text) else { return }
        webView?.load(URLRequest(url: url))
    }
    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
    func clearCache() {
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast) { }
    }
}

struct WebView: UIViewRepresentable {
    @ObservedObject var model: WebModel
    let initialURL: String

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.alwaysBounceVertical = true

        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator,
                          action: #selector(Coordinator.pullRefresh(_:)),
                          for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        model.webView = webView
        context.coordinator.observe(webView)
        model.load(initialURL)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let model: WebModel
        private var observations: [NSKeyValueObservation] = []
        init(model: WebModel) { self.model = model }

        func observe(_ webView: WKWebView) {
            observations = [
                webView.observe(\.estimatedProgress) { [weak self] view, _ in
                    DispatchQueue.main.async { self?.model.progress = view.estimatedProgress }
                },
                webView.observe(\.canGoBack) { [weak self] view, _ in
                    DispatchQueue.main.async { self?.model.canGoBack = view.canGoBack }
                },
                webView.observe(\.canGoForward) { [weak self] view, _ in
                    DispatchQueue.main.async { self?.model.canGoForward = view.canGoForward }
                },
                webView.observe(\.isLoading) { [weak self] view, _ in
                    DispatchQueue.main.async { self?.model.isLoading = view.isLoading }
                }
            ]
        }

        @objc func pullRefresh(_ sender: UIRefreshControl) {
            model.webView?.reload()
            sender.endRefreshing()
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme,
               scheme != "http", scheme != "https", scheme != "about",
               scheme != "blob", scheme != "data", scheme != "javascript" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}

struct ContentView: View {
    @AppStorage("siteURL") private var siteURL = ""
    @StateObject private var model = WebModel()
    @State private var showSettings = false
    @State private var draftURL = ""

    var body: some View {
        Group {
            if siteURL.isEmpty { setupView } else { browserView }
        }
        .sheet(isPresented: $showSettings) { settingsView }
    }

    private var browserView: some View {
        VStack(spacing: 0) {
            if model.isLoading {
                ProgressView(value: model.progress).progressViewStyle(.linear)
            }
            WebView(model: model, initialURL: siteURL)
            Divider()
            HStack {
                toolbarButton("chevron.left", enabled: model.canGoBack) { model.goBack() }
                toolbarButton("chevron.right", enabled: model.canGoForward) { model.goForward() }
                toolbarButton("house") { model.load(siteURL) }
                toolbarButton("arrow.clockwise") { model.reload() }
                toolbarButton("gearshape") {
                    draftURL = siteURL
                    showSettings = true
                }
            }
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func toolbarButton(_ icon: String, enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .frame(maxWidth: .infinity)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    private var setupView: some View {
        VStack(spacing: 20) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 56))
                .foregroundStyle(.red)
            Text("LYTV").font(.largeTitle.bold())
            Text("填入你的影视网站地址").foregroundStyle(.secondary)
            TextField("https://你的域名", text: $draftURL)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .autocapitalization(.none)
                .autocorrectionDisabled()
                .padding(.horizontal, 32)
            Button("保存并打开") {
                siteURL = draftURL.trimmingCharacters(in: .whitespaces)
            }
            .buttonStyle(.borderedProminent)
            .disabled(draftURL.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding()
    }

    private var settingsView: some View {
        NavigationStack {
            Form {
                Section("网站地址") {
                    TextField("https://你的域名", text: $draftURL)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                }
                Section {
                    Button("清除缓存和登录状态", role: .destructive) {
                        model.clearCache()
                    }
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showSettings = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        siteURL = draftURL.trimmingCharacters(in: .whitespaces)
                        model.load(siteURL)
                        showSettings = false
                    }
                }
            }
        }
    }
}
