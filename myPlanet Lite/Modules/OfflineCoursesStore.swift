import Foundation

actor OfflineCoursesStore {
    static let shared = OfflineCoursesStore()

    func manifests() -> [OfflineCourseManifest] {
        guard let directories = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory, includingPropertiesForKeys: nil
        ) else { return [] }
        return directories.compactMap { directory in
            let url = directory.appendingPathComponent("manifest.json")
            return try? JSONDecoder().decode(OfflineCourseManifest.self, from: Data(contentsOf: url))
        }
    }

    func download(
        course: CourseDocument, origin: OfflineCourseOrigin, client: CoursesAPIClient,
        averageRating: Double?, completedStep: Int?
    ) async throws {
        guard isSafe(course.id) else { throw CoursesAPIError.invalidConfiguration }
        let directory = rootDirectory.appendingPathComponent(course.id, isDirectory: true)
        let temporary = rootDirectory.appendingPathComponent(".\(course.id)-download", isDirectory: true)
        try? FileManager.default.removeItem(at: temporary)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        var resourcePaths: [String: String] = [:]
        var coverPath: String?
        do {
            if let cover = course.coverFileName, isSafe(cover) {
                let data = try await client.data(path: client.courseAssetPath(courseId: course.id, filename: cover))
                let folder = temporary.appendingPathComponent("cover", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent(cover)
                try data.write(to: file, options: .atomic)
                coverPath = "cover/\(cover)"
            }
            for resource in course.steps.flatMap(\.resources) {
                guard isSafe(resource.id), let filename = resource.filename, isSafe(filename) else { continue }
                let data = try await client.data(path: client.resourcePath(resourceId: resource.id, filename: filename))
                let folder = temporary.appendingPathComponent("resources/\(resource.id)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try data.write(to: folder.appendingPathComponent(filename), options: .atomic)
                resourcePaths[resource.id] = "resources/\(resource.id)/\(filename)"
            }
            let manifest = OfflineCourseManifest(
                id: course.id, course: course, origin: origin, downloadedAt: Date(),
                coverRelativePath: coverPath, resourceRelativePaths: resourcePaths,
                averageRating: averageRating, completedStep: completedStep
            )
            try JSONEncoder().encode(manifest).write(
                to: temporary.appendingPathComponent("manifest.json"), options: .atomic
            )
            try? FileManager.default.removeItem(at: directory)
            try FileManager.default.moveItem(at: temporary, to: directory)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    func remove(courseId: String) throws {
        guard isSafe(courseId) else { throw CoursesAPIError.invalidConfiguration }
        try? FileManager.default.removeItem(at: rootDirectory.appendingPathComponent(courseId))
    }

    func localURL(courseId: String, relativePath: String) -> URL? {
        guard isSafe(courseId), !relativePath.contains("..") else { return nil }
        let url = rootDirectory.appendingPathComponent(courseId).appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = base.appendingPathComponent("offline_courses", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func isSafe(_ value: String) -> Bool {
        !value.isEmpty && !value.contains("..") && !value.contains("/") && !value.contains("\\")
    }
}
