import SwiftUI
import QuickLook

struct CourseResourceViewer: View {
    let resource: CourseResource
    let courseId: String
    let client: CoursesAPIClient
    let manifest: OfflineCourseManifest?
    @Environment(\.dismiss) private var dismiss
    @State private var localURL: URL?
    @State private var errorKey: String?

    var body: some View {
        NavigationStack {
            Group {
                if let localURL { QuickLookPreview(url: localURL) }
                else if let errorKey { ContentUnavailableView(LocalizedStringKey(errorKey), systemImage: "exclamationmark.triangle") }
                else { ProgressView() }
            }
            .navigationTitle(resource.filename ?? "")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image("ic_close").resizable().frame(width: 22, height: 22) } } }
            .task { await prepare() }
        }
    }

    private func prepare() async {
        if let path = manifest?.resourceRelativePaths[resource.id],
           let url = await OfflineCoursesStore.shared.localURL(courseId: courseId, relativePath: path) {
            localURL = url; return
        }
        guard let filename = resource.filename else { errorKey = "courses_resource_error"; return }
        do {
            let data = try await client.data(path: client.resourcePath(resourceId: resource.id, filename: filename))
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("course-preview", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("\(UUID().uuidString)-\(filename)")
            try data.write(to: url, options: .atomic)
            localURL = url
        } catch { errorKey = "courses_resource_error" }
    }
}

private struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController(); controller.dataSource = context.coordinator; return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
