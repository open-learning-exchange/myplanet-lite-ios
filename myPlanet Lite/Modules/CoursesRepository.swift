import Foundation

struct CoursesRepository {
    let client: CoursesAPIClient

    func initialData() async throws -> CoursesInitialData {
        let shelf = try await client.findShelf()
        async let mine = client.courses(ids: shelf.courseIds)
        async let all = client.availableCourses(excluding: shelf.courseIds, skip: 0, limit: 20)
        async let tags = client.tags()
        async let teamIDs = client.teamCourseIDs(teamId: client.session.teamId)
        let resolvedTeamIDs = try await teamIDs
        async let team = client.courses(ids: resolvedTeamIDs)
        let mineCourses = try await mine
        async let progress = client.progress(courseIds: mineCourses.map(\.id))
        return try await CoursesInitialData(
            shelf: shelf, mine: unique(mineCourses), all: unique(all), team: unique(team),
            tags: tags, progress: highestProgress(progress)
        )
    }

    func nextAvailablePage(excluding: [String], skip: Int) async throws -> [CourseDocument] {
        unique(try await client.availableCourses(excluding: excluding, skip: skip, limit: 20))
    }

    func setEnrollment(courseId: String, enrolled: Bool) async throws {
        for attempt in 0...1 {
            var shelf = try await client.latestShelf()
            var ids = shelf.courseIds
            if enrolled {
                if !ids.contains(courseId) { ids.append(courseId) }
            } else {
                ids.removeAll { $0 == courseId }
            }
            shelf.courseIds = Array(Set(ids))
            do { _ = try await client.updateShelf(shelf); return }
            catch CoursesAPIError.conflict where attempt == 0 { continue }
        }
        throw CoursesAPIError.conflict
    }

    func saveProgress(course: CourseDocument, step: Int) async throws {
        let existing = try await client.progress(courseIds: [course.id]).max { $0.stepNum < $1.stepNum }
        guard step > (existing?.stepNum ?? 0) else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let document = CourseProgressDocument(
            id: existing?.id, revision: existing?.revision,
            userId: client.session.userId, courseId: course.id, stepNum: step,
            passed: step >= course.steps.count, createdOn: client.session.serverCode,
            parentCode: client.session.parentCode,
            createdDate: existing?.createdDate ?? now, updatedDate: now
        )
        _ = try await client.saveProgress(document)
    }

    func categoryCourseIDs(tagId: String) async throws -> Set<String> { try await client.courseIDs(tagId: tagId) }

    private func unique(_ courses: [CourseDocument]) -> [CourseDocument] {
        var seen = Set<String>()
        return courses.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }

    private func highestProgress(_ values: [CourseProgressDocument]) -> [String: CourseProgressDocument] {
        Dictionary(grouping: values, by: \.courseId).compactMapValues { docs in docs.max { $0.stepNum < $1.stepNum } }
    }
}

struct CoursesInitialData {
    let shelf: CourseShelfDocument
    let mine: [CourseDocument]
    let all: [CourseDocument]
    let team: [CourseDocument]
    let tags: [CourseTag]
    let progress: [String: CourseProgressDocument]
}
