import SwiftUI
import Combine

@MainActor
final class CoursesDashboardViewModel: ObservableObject {
    @Published var selectedTab: CourseDashboardTab = .mine
    @Published var mine: [CourseDocument] = []
    @Published var available: [CourseDocument] = []
    @Published var team: [CourseDocument] = []
    @Published var tags: [CourseTag] = []
    @Published var selectedTagId: String?
    @Published var progress: [String: CourseProgressDocument] = [:]
    @Published var offline: [OfflineCourseManifest] = []
    @Published var isLoading = false
    @Published var isLoadingPage = false
    @Published var hasMore = true
    @Published var actionCourseIDs = Set<String>()
    @Published var errorKey: String?

    let repository: CoursesRepository
    let isOffline: Bool
    private var shelfIds: [String] = []
    private var tagCourseIDs: Set<String>?
    private var tagTask: Task<Void, Never>?

    init(session: CoursesSession, isOffline: Bool) {
        repository = CoursesRepository(client: CoursesAPIClient(session: session))
        self.isOffline = isOffline
    }

    var visibleCourses: [CourseDocument] {
        let base: [CourseDocument]
        if isOffline {
            switch selectedTab {
            case .mine: base = offline.filter { $0.origin == .myCourses }.map(\.course)
            case .team: base = offline.filter { $0.origin == .teamCourses }.map(\.course)
            case .all: base = []
            }
        } else {
            switch selectedTab { case .mine: base = mine; case .all: base = available; case .team: base = team }
        }
        guard let tagCourseIDs else { return base }
        return base.filter { tagCourseIDs.contains($0.id) }
    }

    func load() async {
        offline = await OfflineCoursesStore.shared.manifests()
        guard !isOffline else { return }
        isLoading = true; errorKey = nil
        do {
            await syncPendingProgress()
            let data = try await repository.initialData()
            shelfIds = data.shelf.courseIds
            mine = data.mine; available = data.all; team = data.team
            tags = data.tags; progress = data.progress
            hasMore = data.all.count == 20
        } catch { errorKey = (error as? CoursesAPIError)?.errorDescription ?? "courses_error_server" }
        isLoading = false
    }

    func loadNextPageIfNeeded(course: CourseDocument) async {
        guard selectedTab == .all, course.id == available.last?.id,
              hasMore, !isLoadingPage, !isOffline else { return }
        isLoadingPage = true
        do {
            let page = try await repository.nextAvailablePage(excluding: shelfIds, skip: available.count)
            let existing = Set(available.map(\.id))
            available.append(contentsOf: page.filter { !existing.contains($0.id) })
            hasMore = page.count == 20
        } catch { errorKey = (error as? CoursesAPIError)?.errorDescription ?? "courses_error_server" }
        isLoadingPage = false
    }

    @discardableResult
    func setEnrollment(_ course: CourseDocument, enrolled: Bool) async -> Bool {
        guard !isOffline, !actionCourseIDs.contains(course.id) else { return false }
        actionCourseIDs.insert(course.id); defer { actionCourseIDs.remove(course.id) }
        do { try await repository.setEnrollment(courseId: course.id, enrolled: enrolled); await load(); return true }
        catch { errorKey = (error as? CoursesAPIError)?.errorDescription ?? "courses_error_server"; return false }
    }

    func toggleDownload(_ course: CourseDocument) async {
        guard !actionCourseIDs.contains(course.id), selectedTab != .all else { return }
        actionCourseIDs.insert(course.id); defer { actionCourseIDs.remove(course.id) }
        do {
            if offline.contains(where: { $0.id == course.id }) {
                try await OfflineCoursesStore.shared.remove(courseId: course.id)
            } else {
                let origin: OfflineCourseOrigin = selectedTab == .team ? .teamCourses : .myCourses
                try await OfflineCoursesStore.shared.download(
                    course: course, origin: origin, client: repository.client
                )
            }
            offline = await OfflineCoursesStore.shared.manifests()
        } catch { errorKey = (error as? CoursesAPIError)?.errorDescription ?? "courses_download_error" }
    }

    func selectTag(_ tagId: String?) {
        selectedTagId = tagId; tagTask?.cancel()
        guard let tagId else { tagCourseIDs = nil; return }
        tagTask = Task {
            do {
                let ids = try await repository.categoryCourseIDs(tagId: tagId)
                guard !Task.isCancelled else { return }
                tagCourseIDs = ids
            } catch { if !Task.isCancelled { errorKey = "courses_error_server" } }
        }
    }

    func percentage(for course: CourseDocument) -> Int {
        guard !course.steps.isEmpty else { return 0 }
        let step = progress[course.id]?.stepNum ?? pendingStep(courseId: course.id)
        return min(max(Int((Double(step) / Double(course.steps.count)) * 100), 0), 100)
    }

    func completedStep(for course: CourseDocument) -> Int {
        min(max(progress[course.id]?.stepNum ?? pendingStep(courseId: course.id), 0), course.steps.count)
    }

    func saveProgress(course: CourseDocument, step: Int) async {
        if isOffline {
            savePendingStep(courseId: course.id, step: step)
            return
        }
        do {
            try await repository.saveProgress(course: course, step: step)
            let values = try await repository.client.progress(courseIds: [course.id])
            if let highest = values.max(by: { $0.stepNum < $1.stepNum }) { progress[course.id] = highest }
        } catch { errorKey = "courses_progress_error" }
    }

    private func pendingStep(courseId: String) -> Int {
        UserDefaults.standard.dictionary(forKey: "offline_course_pending_progress")?[courseId] as? Int ?? 0
    }
    private func savePendingStep(courseId: String, step: Int) {
        var values = UserDefaults.standard.dictionary(forKey: "offline_course_pending_progress") ?? [:]
        values[courseId] = max(values[courseId] as? Int ?? 0, step)
        UserDefaults.standard.set(values, forKey: "offline_course_pending_progress")
    }

    private func syncPendingProgress() async {
        var values = UserDefaults.standard.dictionary(forKey: "offline_course_pending_progress") ?? [:]
        guard !values.isEmpty else { return }
        for manifest in offline {
            guard let step = values[manifest.id] as? Int, step > 0 else { continue }
            do {
                try await repository.saveProgress(course: manifest.course, step: step)
                values.removeValue(forKey: manifest.id)
            } catch { continue }
        }
        UserDefaults.standard.set(values, forKey: "offline_course_pending_progress")
    }
}
