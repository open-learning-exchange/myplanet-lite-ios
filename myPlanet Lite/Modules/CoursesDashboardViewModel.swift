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
    @Published var progress: [String: Int] = [:]
    @Published var ratings: [String: Double] = [:]
    @Published var offline: [OfflineCourseManifest] = []
    @Published var isLoading = false
    @Published var isLoadingPage = false
    @Published var hasMore = true
    @Published var actionCourseIDs = Set<String>()
    @Published var errorKey: String?
    @Published var ratingLoadingID: String?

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
            let data = try await repository.initialData()
            shelfIds = data.shelf.courseIds
            mine = data.mine; available = data.all; team = data.team
            tags = data.tags; progress = data.progress
            await syncPendingProgress(courses: offline.map(\.course) + data.mine + data.team)
            hasMore = data.all.count == 20
            await loadRatings(courses: data.mine + data.all + data.team)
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
            Task { await loadRatings(courses: page) }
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
                    course: course, origin: origin, client: repository.client,
                    averageRating: ratings[course.id],
                    completedStep: mine.contains { $0.id == course.id } ? completedStep(for: course) : nil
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

    private func loadRatings(courses: [CourseDocument]) async {
        let ids = Array(Set(courses.map(\.id)))
        guard let fetched = try? await repository.client.averageRatings(courseIds: ids) else { return }
        for id in ids { ratings[id] = fetched[id] }
    }

    func ownRating(for course: CourseDocument) async throws -> ResourceRating? {
        guard ratingLoadingID == nil else { throw CancellationError() }
        ratingLoadingID = course.id; defer { ratingLoadingID = nil }
        return try await ratingClient.ratings(for: [course.id], type: .course)[course.id]
    }

    func rate(_ course: CourseDocument, rate: Int, comment: String) async -> Bool {
        do {
            try await ratingClient.rate(
                itemId: course.id, title: course.courseTitle, type: .course, rate: rate, comment: comment
            )
        } catch {
            return false
        }
        await loadRatings(courses: [course])
        return true
    }

    private var ratingClient: ResourceLibraryClient {
        let session = repository.client.session
        return ResourceLibraryClient(
            writer: PlanetDocumentWriter(
                baseURL: session.baseURL, username: session.username,
                password: session.password, sessionCookie: session.sessionCookie
            ),
            planetCode: session.serverCode, parentCode: session.parentCode
        )
    }

    func averageRating(for course: CourseDocument) -> Double? {
        isOffline ? offlineManifest(for: course)?.averageRating : ratings[course.id]
    }

    func percentage(for course: CourseDocument) -> Int? {
        guard !course.steps.isEmpty else { return nil }
        if isOffline && offlineManifest(for: course)?.completedStep == nil { return nil }
        let step = completedStep(for: course)
        return min(max(Int((Double(step) / Double(course.steps.count)) * 100), 0), 100)
    }

    func completedStep(for course: CourseDocument) -> Int {
        let known = isOffline ? offlineManifest(for: course)?.completedStep : progress[course.id]
        let step = max(known ?? 0, pendingSteps(courseId: course.id).keys.max() ?? 0)
        return min(max(step, 0), course.steps.count)
    }

    private func offlineManifest(for course: CourseDocument) -> OfflineCourseManifest? {
        offline.first { $0.id == course.id }
    }

    func passedSteps(for course: CourseDocument) async -> Set<Int> {
        let userId = repository.client.session.userId
        var steps = CoursePassStore.passedSteps(userId: userId, courseId: course.id)
        guard course.steps.contains(where: \.requiresPass), !isOffline else { return steps }
        if let fetched = try? await repository.client.passedSteps(courseIds: [course.id])[course.id] {
            CoursePassStore.add(userId: userId, courseId: course.id, steps: fetched)
            steps.formUnion(fetched)
        }
        return steps
    }

    func saveProgress(course: CourseDocument, step: Int, passed: Bool) async {
        if passed && course.steps.indices.contains(step - 1) && course.steps[step - 1].requiresPass {
            CoursePassStore.add(userId: repository.client.session.userId, courseId: course.id, steps: [step])
        }
        if isOffline {
            savePendingStep(courseId: course.id, step: step, passed: passed)
            return
        }
        do {
            try await repository.saveStepProgress(courseId: course.id, step: step, passed: passed)
            progress[course.id] = max(progress[course.id] ?? 0, step)
        } catch {
            savePendingStep(courseId: course.id, step: step, passed: passed)
            errorKey = "courses_progress_error"
        }
    }

    private static let pendingKey = "offline_course_pending_steps"
    private static let legacyPendingKey = "offline_course_pending_progress"

    private func pendingSteps(courseId: String) -> [Int: Bool] {
        let all = UserDefaults.standard.dictionary(forKey: Self.pendingKey) as? [String: [String: Bool]] ?? [:]
        var steps: [Int: Bool] = [:]
        for (key, value) in all[courseId] ?? [:] { if let step = Int(key) { steps[step] = value } }
        if let legacy = UserDefaults.standard.dictionary(forKey: Self.legacyPendingKey)?[courseId] as? Int, legacy > 0 {
            steps[legacy] = steps[legacy] ?? false
        }
        return steps
    }

    private func savePendingStep(courseId: String, step: Int, passed: Bool) {
        var all = UserDefaults.standard.dictionary(forKey: Self.pendingKey) as? [String: [String: Bool]] ?? [:]
        var steps = all[courseId] ?? [:]
        steps[String(step)] = passed || (steps[String(step)] ?? false)
        all[courseId] = steps
        UserDefaults.standard.set(all, forKey: Self.pendingKey)
    }

    private func removePendingStep(courseId: String, step: Int) {
        var all = UserDefaults.standard.dictionary(forKey: Self.pendingKey) as? [String: [String: Bool]] ?? [:]
        all[courseId]?.removeValue(forKey: String(step))
        if all[courseId]?.isEmpty == true { all.removeValue(forKey: courseId) }
        UserDefaults.standard.set(all, forKey: Self.pendingKey)
        var legacy = UserDefaults.standard.dictionary(forKey: Self.legacyPendingKey) ?? [:]
        if legacy[courseId] as? Int == step {
            legacy.removeValue(forKey: courseId)
            UserDefaults.standard.set(legacy, forKey: Self.legacyPendingKey)
        }
    }

    private func syncPendingProgress(courses: [CourseDocument]) async {
        let userId = repository.client.session.userId
        var seen = Set<String>()
        for course in courses where seen.insert(course.id).inserted {
            let passedOnDevice = CoursePassStore.passedSteps(userId: userId, courseId: course.id)
            for (step, passedPending) in pendingSteps(courseId: course.id).sorted(by: { $0.key < $1.key }) {
                let passesOnOpen = course.steps.indices.contains(step - 1) ? course.steps[step - 1].passesOnOpen : true
                let passed = passedPending || passesOnOpen || passedOnDevice.contains(step)
                do {
                    try await repository.saveStepProgress(courseId: course.id, step: step, passed: passed)
                    removePendingStep(courseId: course.id, step: step)
                    progress[course.id] = max(progress[course.id] ?? 0, step)
                } catch { continue }
            }
        }
    }
}
