import Foundation

struct CourseContentCompletion {
    var completed = Set<String>()
    var isVerified = false
}

enum CourseContentKey {
    static func survey(in steps: [CourseStep], at index: Int) -> String? {
        key("survey", document: steps[index].survey, index: index)
    }

    static func exam(in steps: [CourseStep], at index: Int) -> String? {
        key("exam", document: steps[index].exam, index: index)
    }

    static func keysByParentId(steps: [CourseStep], courseId: String) -> [String: Set<String>] {
        var result: [String: Set<String>] = [:]
        for index in steps.indices {
            let entries = [
                (steps[index].survey, survey(in: steps, at: index)),
                (steps[index].exam, exam(in: steps, at: index))
            ]
            for case let (document?, key?) in entries where !document.id.isEmpty {
                result["\(document.id)@\(courseId)", default: []].insert(key)
            }
        }
        return result
    }

    private static func key(_ type: String, document: SurveyDocument?, index: Int) -> String? {
        guard let document, !document.questions.isEmpty else { return nil }
        return document.id.isEmpty ? "\(type):step:\(index + 1)" : "\(type):\(document.id)"
    }
}

extension CourseStepGating {
    static func isExamPending(
        at index: Int, steps: [CourseStep], passedStepNumbers: Set<Int>, completion: CourseContentCompletion
    ) -> Bool {
        guard let key = CourseContentKey.exam(in: steps, at: index) else { return false }
        let isSubmitted = completion.completed.contains(key)
        guard steps[index].requiresPass else { return !isSubmitted }
        return !passedStepNumbers.contains(index + 1) || (completion.isVerified && !isSubmitted)
    }

    static func isStepPending(
        at index: Int, steps: [CourseStep], passedStepNumbers: Set<Int>, completion: CourseContentCompletion
    ) -> Bool {
        if let key = CourseContentKey.survey(in: steps, at: index), !completion.completed.contains(key) { return true }
        return isExamPending(at: index, steps: steps, passedStepNumbers: passedStepNumbers, completion: completion)
    }

    static func firstPendingStepIndex(
        steps: [CourseStep], passedStepNumbers: Set<Int>, completion: CourseContentCompletion
    ) -> Int? {
        steps.indices.first {
            isStepPending(at: $0, steps: steps, passedStepNumbers: passedStepNumbers, completion: completion)
        }
    }
}

enum CourseContentCompletionStore {
    private static let storageKey = "course_completed_content"

    static func completed(userId: String, courseId: String) -> Set<String> {
        let all = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: [String]] ?? [:]
        return Set(all["\(userId)|\(courseId)"] ?? [])
    }

    static func add(userId: String, courseId: String, keys: Set<String>) {
        guard !keys.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: storageKey) as? [String: [String]] ?? [:]
        let id = "\(userId)|\(courseId)"
        all[id] = Set(all[id] ?? []).union(keys).sorted()
        UserDefaults.standard.set(all, forKey: storageKey)
    }
}

struct CourseSubmissionReference: Decodable {
    let parentId: String?
}

extension CoursesAPIClient {
    func submittedParentIds(_ parentIds: [String]) async throws -> Set<String> {
        guard !parentIds.isEmpty else { return [] }
        let prefix = "org.couchdb.user:"
        let isPrefixed = session.username.lowercased().hasPrefix(prefix)
        let username = isPrefixed ? String(session.username.dropFirst(prefix.count)) : session.username
        let selector: [String: Any] = [
            "$or": [["user._id": session.userId], ["user.name": username]],
            "parentId": ["$in": parentIds],
            "status": ["$ne": "pending"]
        ]
        let response: CourseFindResponse<CourseSubmissionReference> = try await json(
            path: "db/submissions/_find", method: "POST",
            body: ["selector": selector, "fields": ["parentId"], "limit": 1000]
        )
        return Set(response.docs.compactMap(\.parentId))
    }
}

extension CoursesDashboardViewModel {
    func contentCompletion(for course: CourseDocument, isOffline: Bool) async -> CourseContentCompletion {
        let userId = repository.client.session.userId
        let stored = CourseContentCompletionStore.completed(userId: userId, courseId: course.id)
        guard !isOffline else { return CourseContentCompletion(completed: stored) }
        let keysByParentId = CourseContentKey.keysByParentId(steps: course.steps, courseId: course.id)
        guard let submitted = try? await repository.client.submittedParentIds(keysByParentId.keys.sorted()) else {
            return CourseContentCompletion(completed: stored)
        }
        let fetched = submitted.reduce(into: Set<String>()) { $0.formUnion(keysByParentId[$1] ?? []) }
        CourseContentCompletionStore.add(userId: userId, courseId: course.id, keys: fetched)
        return CourseContentCompletion(completed: stored.union(fetched), isVerified: true)
    }

    func markContentCompleted(_ key: String, course: CourseDocument) {
        CourseContentCompletionStore.add(userId: repository.client.session.userId, courseId: course.id, keys: [key])
    }
}
