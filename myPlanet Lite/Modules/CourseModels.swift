import Foundation

struct CoursesSession {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String
    let parentCode: String
    let serverCode: String
    let teamId: String

    var userId: String {
        username.lowercased().hasPrefix("org.couchdb.user:") ? username : "org.couchdb.user:\(username)"
    }
}

nonisolated struct CourseDocument: Codable, Identifiable {
    let id: String
    let revision: String?
    let courseTitle: String
    let description: String
    let coverFileName: String?
    let attachments: [String: CourseAttachment]?
    let steps: [CourseStep]

    enum CodingKeys: String, CodingKey {
        case id = "_id", revision = "_rev", courseTitle, description, coverFileName
        case attachments = "_attachments", steps
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        revision = try? box.decodeIfPresent(String.self, forKey: .revision)
        courseTitle = (try? box.decode(String.self, forKey: .courseTitle)) ?? ""
        description = (try? box.decode(String.self, forKey: .description)) ?? ""
        coverFileName = try? box.decodeIfPresent(String.self, forKey: .coverFileName)
        attachments = try? box.decodeIfPresent([String: CourseAttachment].self, forKey: .attachments)
        steps = ((try? box.decodeIfPresent([CourseStep].self, forKey: .steps)) ?? [])
            .filter { !$0.stepTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

nonisolated struct CourseAttachment: Codable {
    let contentType: String?
    let length: Int?
    let stub: Bool?
    enum CodingKeys: String, CodingKey { case contentType = "content_type", length, stub }
}

nonisolated struct CourseStep: Codable, Identifiable {
    let id: String
    let stepTitle: String
    let description: String?
    let resources: [CourseResource]
    let survey: SurveyDocument?
    let exam: SurveyDocument?
    let passingRequired: Bool

    enum CodingKeys: String, CodingKey { case id = "_id", stepTitle, description, resources, survey, exam, passingRequired }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        stepTitle = (try? box.decode(String.self, forKey: .stepTitle)) ?? ""
        id = (try? box.decode(String.self, forKey: .id)) ?? stepTitle
        description = try? box.decodeIfPresent(String.self, forKey: .description)
        resources = (try? box.decodeIfPresent([CourseResource].self, forKey: .resources)) ?? []
        survey = try? box.decodeIfPresent(SurveyDocument.self, forKey: .survey)
        exam = try? box.decodeIfPresent(SurveyDocument.self, forKey: .exam)
        passingRequired = (try? box.decodeIfPresent(Bool.self, forKey: .passingRequired)) ?? false
    }

    var requiresPass: Bool { passingRequired && !(exam?.questions.isEmpty ?? true) }
    var passesOnOpen: Bool { exam?.questions.isEmpty ?? true }
}

enum CourseStepGating {
    static func blockingStepIndex(steps: [CourseStep], passedStepNumbers: Set<Int>) -> Int? {
        steps.indices.first { steps[$0].requiresPass && !passedStepNumbers.contains($0 + 1) }
    }

    static func reachableStepIndex(_ index: Int, steps: [CourseStep], passedStepNumbers: Set<Int>) -> Int {
        guard let blocking = blockingStepIndex(steps: steps, passedStepNumbers: passedStepNumbers) else { return index }
        return min(index, blocking)
    }
}

enum CoursePassStore {
    private static let key = "course_passed_steps"

    static func passedSteps(userId: String, courseId: String) -> Set<Int> {
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Int]] ?? [:]
        return Set(all["\(userId)|\(courseId)"] ?? [])
    }

    static func add(userId: String, courseId: String, steps: Set<Int>) {
        guard !steps.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Int]] ?? [:]
        let id = "\(userId)|\(courseId)"
        all[id] = Array(Set(all[id] ?? []).union(steps.filter { $0 > 0 })).sorted()
        UserDefaults.standard.set(all, forKey: key)
    }
}

nonisolated struct CourseResource: Codable, Identifiable {
    let id: String
    let filename: String?
    let mediaType: String?
    let attachments: [String: CourseAttachment]?

    enum CodingKeys: String, CodingKey {
        case id = "_id", resourceId, filename, mediaType, type
        case attachments = "_attachments"
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? box.decode(String.self, forKey: .id))
            ?? (try? box.decode(String.self, forKey: .resourceId)) ?? ""
        attachments = try? box.decodeIfPresent([String: CourseAttachment].self, forKey: .attachments)
        filename = (try? box.decodeIfPresent(String.self, forKey: .filename))
            ?? attachments?.keys.sorted().first
        mediaType = (try? box.decodeIfPresent(String.self, forKey: .mediaType))
            ?? (try? box.decodeIfPresent(String.self, forKey: .type))
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(id, forKey: .id)
        try box.encodeIfPresent(filename, forKey: .filename)
        try box.encodeIfPresent(mediaType, forKey: .mediaType)
        try box.encodeIfPresent(attachments, forKey: .attachments)
    }

    var normalizedType: String {
        let value = (mediaType ?? attachments?[filename ?? ""]?.contentType ?? "").lowercased()
        if value.contains("video") { return "video" }
        if value.contains("audio") { return "audio" }
        if value.contains("image") { return "image" }
        if value.contains("pdf") { return "pdf" }
        return "other"
    }
}

struct CourseShelfDocument: Codable {
    let id: String
    let revision: String?
    var courseIds: [String]
    enum CodingKeys: String, CodingKey { case id = "_id", revision = "_rev", courseIds }

    init(id: String, revision: String?, courseIds: [String]) {
        self.id = id
        self.revision = revision
        self.courseIds = courseIds
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try box.decode(String.self, forKey: .id)
        revision = try? box.decodeIfPresent(String.self, forKey: .revision)
        courseIds = (try? box.decodeIfPresent([String].self, forKey: .courseIds)) ?? []
    }
}

struct CourseProgressDocument: Decodable, Identifiable {
    let id: String?
    let revision: String?
    let userId: String
    let courseId: String
    let stepNum: Int
    let passed: Bool
    enum CodingKeys: String, CodingKey {
        case id = "_id", revision = "_rev", userId, courseId, stepNum, passed
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        id = try? box.decodeIfPresent(String.self, forKey: .id)
        revision = try? box.decodeIfPresent(String.self, forKey: .revision)
        userId = (try? box.decode(String.self, forKey: .userId)) ?? ""
        courseId = (try? box.decode(String.self, forKey: .courseId)) ?? ""
        stepNum = (try? box.decode(Int.self, forKey: .stepNum)) ?? 0
        passed = (try? box.decode(Bool.self, forKey: .passed)) ?? false
    }
}

struct CourseRatingDocument: Decodable {
    let item: String
    let rate: Double?
    enum CodingKeys: String, CodingKey { case item, rate }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        item = (try? box.decode(String.self, forKey: .item)) ?? ""
        rate = try? box.decode(Double.self, forKey: .rate)
    }
}

struct CourseTag: Codable, Identifiable { let id: String; let name: String; enum CodingKeys: String, CodingKey { case id = "_id", name } }
struct CourseTagLink: Codable { let tagId: String?; let linkId: String? }
struct CourseFindResponse<T: Decodable>: Decodable { let docs: [T] }
struct CourseAllDocsResponse: Decodable { let rows: [Row]; struct Row: Decodable { let doc: CourseDocument? } }
struct CourseTeamDocument: Decodable {
    let courses: [Reference]?
    struct Reference: Decodable { let id: String?; enum CodingKeys: String, CodingKey { case id = "_id" } }
}
struct CourseBulkResult: Decodable { let ok: Bool?; let id: String?; let rev: String?; let error: String?; let reason: String? }
struct CourseWriteResult: Decodable { let ok: Bool; let id: String; let rev: String }

enum CourseDashboardTab: String, CaseIterable, Identifiable {
    case mine, all, team
    var id: String { rawValue }
    var titleKey: String {
        switch self { case .mine: return "courses_tab_mine"; case .all: return "courses_tab_all"; case .team: return "courses_tab_team" }
    }
}

nonisolated enum OfflineCourseOrigin: String, Codable { case myCourses = "MY_COURSES"; case teamCourses = "TEAM_COURSES" }
nonisolated struct OfflineCourseManifest: Codable, Identifiable {
    let id: String
    let course: CourseDocument
    let origin: OfflineCourseOrigin
    let downloadedAt: Date
    let coverRelativePath: String?
    let resourceRelativePaths: [String: String]
    let averageRating: Double?
    let completedStep: Int?
}
