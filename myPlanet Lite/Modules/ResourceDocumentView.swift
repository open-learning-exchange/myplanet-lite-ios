import Combine
import SwiftUI
import UIKit
import WebKit

enum ResourceContentSource {
    case epub(EpubBook)
    case document(entry: String, content: ResourceContent, resourceId: String, client: ResourcesAPIClient)

    func content(at path: String) async -> ResourceContent? {
        switch self {
        case .epub(let book):
            guard !path.components(separatedBy: "/").contains("..") else { return nil }
            guard let data = try? Data(contentsOf: book.root.appendingPathComponent(path)) else { return nil }
            let mimeType = book.mediaTypes[path] ?? ResourceFormat.mimeType(forPath: path)
            guard book.chapters.contains(path) else { return ResourceContent(data: data, mimeType: mimeType, encoding: nil) }
            return ResourceContent(data: ResourceDocumentContent.styledChapter(data), mimeType: mimeType, encoding: "utf-8")
        case .document(let entry, let content, let resourceId, let client):
            if path == entry { return content }
            guard let data = try? await client.fileData(resourceId: resourceId, fileName: path) else { return nil }
            return ResourceContent(data: data, mimeType: ResourceFormat.mimeType(forPath: path), encoding: nil)
        }
    }
}

final class ResourceSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "planet-resource"
    var source: ResourceContentSource?
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    static func url(for path: String, fragment: String? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = "resource"
        components.path = "/\(path)"
        components.fragment = fragment
        return components.url
    }

    static func path(of url: URL) -> String {
        String(url.path(percentEncoded: false).drop { $0 == "/" })
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask as AnyObject)
        guard let url = urlSchemeTask.request.url, let source else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        tasks[id] = Task { [weak self] in
            let content = await source.content(at: Self.path(of: url))
            guard let self, self.tasks.removeValue(forKey: id) != nil else { return }
            guard let content else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            urlSchemeTask.didReceive(URLResponse(
                url: url, mimeType: content.mimeType,
                expectedContentLength: content.data.count, textEncodingName: content.encoding
            ))
            urlSchemeTask.didReceive(content.data)
            urlSchemeTask.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask as AnyObject))?.cancel()
    }
}

final class ResourceDocumentModel: NSObject, ObservableObject, WKNavigationDelegate {
    enum Phase { case loading, ready, failed }

    @Published private(set) var phase = Phase.loading
    @Published private(set) var chapterIndex = 0
    @Published private(set) var chapterCount = 0
    @Published private(set) var isTruncated = false
    let webView: WKWebView
    private let item: ResourceViewerItem
    private let handler: ResourceSchemeHandler
    private var book: EpubBook?
    private var folder: URL?
    private var pendingFraction = 0.0
    private var isPageLoaded = false
    private var isPrepared = false

    init(item: ResourceViewerItem) {
        self.item = item
        handler = ResourceSchemeHandler()
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = item.format == .html
        configuration.setURLSchemeHandler(handler, forURLScheme: ResourceSchemeHandler.scheme)
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = item.format == .html
    }

    func prepare(client: ResourcesAPIClient) async {
        guard !isPrepared else { return }
        isPrepared = true
        let url = item.url
        let format = item.format
        let saved = ResourceProgressStore.documentPosition(for: item.progressKey)
        do {
            if format == .epub {
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("resource-epub", isDirectory: true)
                    .appendingPathComponent(UUID().uuidString, isDirectory: true)
                self.folder = folder
                let opened = try await Task.detached { try ResourceEpubReader.open(url, destination: folder) }.value
                book = opened
                chapterCount = opened.chapters.count
                handler.source = .epub(opened)
                openChapter(min(max(saved.chapter, 0), opened.chapters.count - 1), fraction: saved.fraction)
            } else {
                let page = try await Task.detached { try ResourceDocumentContent.load(url, format: format) }.value
                let entry = item.resource.fileName ?? "document"
                isTruncated = page.isTruncated
                pendingFraction = saved.fraction
                handler.source = .document(entry: entry, content: page.content, resourceId: item.resource.id, client: client)
                load(path: entry)
            }
        } catch {
            phase = .failed
        }
    }

    func openChapter(_ index: Int, fraction: Double = 0, fragment: String? = nil) {
        guard let book, book.chapters.indices.contains(index) else { return }
        chapterIndex = index
        pendingFraction = fraction
        if fraction == 0 { ResourceProgressStore.saveDocumentPosition(chapter: index, fraction: 0, for: item.progressKey) }
        load(path: book.chapters[index], fragment: fragment)
    }

    func savePosition() {
        guard isPageLoaded else { return }
        let scrollView = webView.scrollView
        let range = scrollView.contentSize.height - scrollView.bounds.height
        let fraction = range > 0 ? scrollView.contentOffset.y / range : 0
        ResourceProgressStore.saveDocumentPosition(chapter: chapterIndex, fraction: fraction, for: item.progressKey)
    }

    func close() {
        savePosition()
        webView.stopLoading()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func load(path: String, fragment: String? = nil) {
        guard let url = ResourceSchemeHandler.url(for: path, fragment: fragment) else {
            phase = .failed
            return
        }
        isPageLoaded = false
        webView.load(URLRequest(url: url))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        phase = .ready
        let fraction = pendingFraction
        pendingFraction = 0
        guard fraction > 0 else {
            isPageLoaded = true
            return
        }
        let script = "window.scrollTo(0, \(fraction) * (document.documentElement.scrollHeight - window.innerHeight))"
        webView.evaluateJavaScript(script) { [weak self] _, _ in self?.isPageLoaded = true }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as? URLError)?.code != .cancelled, phase == .loading { phase = .failed }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        if url.scheme == ResourceSchemeHandler.scheme {
            guard navigationAction.navigationType == .linkActivated, let book else { return .allow }
            let path = ResourceSchemeHandler.path(of: url)
            guard let index = book.chapters.firstIndex(of: path), index != chapterIndex else { return .allow }
            openChapter(index, fragment: url.fragment)
            return .cancel
        }
        if let frame = navigationAction.targetFrame, !frame.isMainFrame { return .allow }
        if navigationAction.navigationType == .linkActivated, ["http", "https", "mailto", "tel"].contains(url.scheme ?? "") {
            _ = await UIApplication.shared.open(url)
        }
        return .cancel
    }
}

private struct ResourceWebView: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ResourceDocumentView: View {
    let client: ResourcesAPIClient
    @StateObject private var model: ResourceDocumentModel
    @Environment(\.scenePhase) private var scenePhase

    init(item: ResourceViewerItem, client: ResourcesAPIClient) {
        self.client = client
        _model = StateObject(wrappedValue: ResourceDocumentModel(item: item))
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.isTruncated {
                Text(LocalizedStringKey("resources_document_truncated"))
                    .font(.footnote).padding(10).frame(maxWidth: .infinity)
                    .background(Color.yellow.opacity(0.2))
            }
            ZStack {
                ResourceWebView(webView: model.webView).opacity(model.phase == .ready ? 1 : 0)
                if model.phase == .loading { ProgressView() }
                if model.phase == .failed {
                    ContentUnavailableView(
                        LocalizedStringKey("resources_document_error"), systemImage: "exclamationmark.triangle"
                    )
                }
            }
            if model.chapterCount > 1 { chapterBar }
        }
        .task { await model.prepare(client: client) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.savePosition() }
        }
        .onDisappear { model.close() }
    }

    private var chapterBar: some View {
        HStack {
            Button { model.openChapter(model.chapterIndex - 1) } label: {
                Image(systemName: "chevron.backward").frame(width: 56, height: 44)
            }
            .disabled(model.chapterIndex == 0)
            .accessibilityLabel(Text(LocalizedStringKey("resources_previous_chapter")))
            Spacer()
            Text(verbatim: "\(model.chapterIndex + 1) / \(model.chapterCount)").font(.footnote.monospacedDigit())
            Spacer()
            Button { model.openChapter(model.chapterIndex + 1) } label: {
                Image(systemName: "chevron.forward").frame(width: 56, height: 44)
            }
            .disabled(model.chapterIndex >= model.chapterCount - 1)
            .accessibilityLabel(Text(LocalizedStringKey("resources_next_chapter")))
        }
        .background(.bar)
    }
}
