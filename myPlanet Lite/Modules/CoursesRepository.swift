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

    /// Changes only `courseIds` on the user's shelf. The whole document is read and written back,
    /// so `resourceIds`, `meetupIds`, `myTeamIds` and any other field Planet keeps there survive.
    func setEnrollment(courseId: String, enrolled: Bool) async throws {
        for attempt in 0...1 {
            var shelf = try await client.rawShelf()
            var ids = (shelf["courseIds"] as? [Any])?.compactMap { $0 as? String } ?? []
            if enrolled {
                if !ids.contains(courseId) { ids.append(courseId) }
            } else {
                ids.removeAll { $0 == courseId }
            }
            var seen = Set<String>()
            shelf["courseIds"] = ids.filter { seen.insert($0).inserted }
            do { _ = try await client.putShelf(shelf); return }
            catch CoursesAPIError.conflict where attempt == 0 { continue }
        }
        throw CoursesAPIError.conflict
    }

    /// Saves one progress document per step, as Planet does. A step is written `passed` only when
    /// asked to (no exam, or exam passed); a pass is never taken back, and duplicate documents of
    /// the same step are merged into one and the rest deleted. Nothing is written when the step
    /// already matches.
    func saveStepProgress(courseId: String, step: Int, passed passedWanted: Bool) async throws {
        guard !courseId.isEmpty, step > 0 else { return }
        let existing = try await client.rawProgress(courseId: courseId)
            .filter { ($0["stepNum"] as? Int) == step }
        let passed = passedWanted || existing.contains { ($0["passed"] as? Bool) == true }
        if existing.count == 1, (existing[0]["passed"] as? Bool ?? false) == passed { return }

        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var first = existing.first ?? ["createdDate": now, "app": CoursesRepository.appId]
        first["userId"] = client.session.userId
        first["courseId"] = courseId
        first["stepNum"] = step
        first["passed"] = passed
        first["updatedDate"] = now
        if first["createdDate"] == nil { first["createdDate"] = now }
        if (first["createdOn"] as? String ?? "").isEmpty { first["createdOn"] = client.session.serverCode }
        if (first["parentCode"] as? String ?? "").isEmpty { first["parentCode"] = client.session.parentCode }

        var writes: [[String: Any]] = [first]
        for var duplicate in existing.dropFirst() {
            duplicate["_deleted"] = true
            writes.append(duplicate)
        }
        try await client.bulkProgress(writes)
    }

    static let appId = PlanetAppIdentity.appId

    func categoryCourseIDs(tagId: String) async throws -> Set<String> { try await client.courseIDs(tagId: tagId) }

    private func unique(_ courses: [CourseDocument]) -> [CourseDocument] {
        var seen = Set<String>()
        return courses.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
    }

    private func highestProgress(_ values: [CourseProgressDocument]) -> [String: Int] {
        Dictionary(grouping: values, by: \.courseId).compactMapValues { docs in docs.map(\.stepNum).max() }
    }
}

struct CoursesInitialData {
    let shelf: CourseShelfDocument
    let mine: [CourseDocument]
    let all: [CourseDocument]
    let team: [CourseDocument]
    let tags: [CourseTag]
    let progress: [String: Int]
}
