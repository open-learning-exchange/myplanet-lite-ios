import SwiftUI

struct CourseCoverView: View {
    let course: CourseDocument
    let client: CoursesAPIClient
    let offlineManifest: OfflineCourseManifest?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.1))
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image("no_image").resizable().renderingMode(.template).scaledToFit().foregroundColor(.gray).padding(28) }
        }
        .clipped()
        .task(id: "\(course.id)|\(offlineManifest?.downloadedAt.timeIntervalSince1970 ?? 0)") { await load() }
    }

    private func load() async {
        guard let filename = course.coverFileName, !filename.isEmpty else { return }
        if let path = offlineManifest?.coverRelativePath,
           let url = await OfflineCoursesStore.shared.localURL(courseId: course.id, relativePath: path),
           let data = try? Data(contentsOf: url), let value = UIImage(data: data) {
            image = value; return
        }
        guard let data = try? await client.data(path: client.courseAssetPath(courseId: course.id, filename: filename)) else { return }
        image = UIImage(data: data)
    }
}
