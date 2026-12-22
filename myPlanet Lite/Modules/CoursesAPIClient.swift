import Foundation

enum CoursesAPIError: LocalizedError {
    case invalidConfiguration, unauthorized, forbidden, notFound, conflict, server(Int), invalidResponse, bulk(String)
    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "courses_error_configuration"
        case .unauthorized: return "courses_error_session"
        case .forbidden: return "courses_error_forbidden"
        case .notFound: return "courses_error_not_found"
        case .conflict: return "courses_error_conflict"
        case .server: return "courses_error_server"
        case .invalidResponse: return "courses_error_response"
        case .bulk(let reason): return reason
        }
    }
}

struct CoursesAPIClient {
    let session: CoursesSession

    func findShelf() async throws -> CourseShelfDocument {
        let response: CourseFindResponse<CourseShelfDocument> = try await json(
            path: "db/shelf/_find", method: "POST",
            body: ["selector": ["_id": session.userId]]
        )
        return response.docs.first ?? CourseShelfDocument(id: session.userId, revision: nil, courseIds: [])
    }

    func rawShelf() async throws -> [String: Any] {
        do {
            let data = try await request(path: "db/shelf/\(segment(session.userId))", method: "GET", body: nil)
            guard let document = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw CoursesAPIError.invalidResponse
            }
            return document
        } catch CoursesAPIError.notFound {
            return ["_id": session.userId]
        }
    }

    func putShelf(_ document: [String: Any]) async throws -> CourseWriteResult {
        let id = document["_id"] as? String ?? session.userId
        return try await json(path: "db/shelf/\(segment(id))", method: "PUT", body: document)
    }

    func courses(ids: [String]) async throws -> [CourseDocument] {
        guard !ids.isEmpty else { return [] }
        let response: CourseAllDocsResponse = try await json(
            path: "db/courses/_all_docs?include_docs=true", method: "POST", body: ["keys": ids]
        )
        return response.rows.compactMap(\.doc)
    }

    func availableCourses(excluding ids: [String], skip: Int, limit: Int) async throws -> [CourseDocument] {
        let selector: [String: Any] = ids.isEmpty ? [:] : ["_id": ["$nin": ids]]
        let response: CourseFindResponse<CourseDocument> = try await json(
            path: "db/courses/_find", method: "POST",
            body: ["selector": selector, "limit": limit, "skip": skip]
        )
        return response.docs
    }

    func teamCourseIDs(teamId: String) async throws -> [String] {
        guard !teamId.isEmpty else { return [] }
        let selector: [String: Any] = [
            "status": "active", "type": "team", "_id": ["$in": [teamId]]
        ]
        let response: CourseFindResponse<CourseTeamDocument> = try await json(
            path: "db/teams/_find", method: "POST", body: ["selector": selector]
        )
        return Array(Set(response.docs.flatMap { $0.courses ?? [] }.compactMap(\.id).filter { !$0.isEmpty }))
    }

    func progress(courseIds: [String]) async throws -> [CourseProgressDocument] {
        guard !courseIds.isEmpty else { return [] }
        let selector: [String: Any] = ["userId": session.userId, "courseId": ["$in": courseIds]]
        let response: CourseFindResponse<CourseProgressDocument> = try await json(
            path: "db/courses_progress/_find", method: "POST",
            body: ["selector": selector, "limit": 50000]
        )
        return response.docs
    }

    func averageRatings(courseIds: [String]) async throws -> [String: Double] {
        guard !courseIds.isEmpty else { return [:] }
        let selector: [String: Any] = ["type": "course", "item": ["$in": courseIds]]
        let response: CourseFindResponse<CourseRatingDocument> = try await json(
            path: "db/ratings/_find", method: "POST",
            body: ["selector": selector, "fields": ["item", "rate"], "limit": 50000]
        )
        var rates: [String: [Double]] = [:]
        for rating in response.docs {
            if let rate = rating.rate { rates[rating.item, default: []].append(rate) }
        }
        return rates.mapValues { $0.reduce(0, +) / Double($0.count) }
    }

    func rawProgress(courseId: String) async throws -> [[String: Any]] {
        let body: [String: Any] = [
            "selector": ["userId": session.userId, "courseId": courseId], "limit": 1000
        ]
        let data = try await request(path: "db/courses_progress/_find", method: "POST", body: body)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CoursesAPIError.invalidResponse
        }
        return root["docs"] as? [[String: Any]] ?? []
    }

    func passedSteps(courseIds: [String]) async throws -> [String: Set<Int>] {
        guard !courseIds.isEmpty else { return [:] }
        let selector: [String: Any] = ["userId": session.userId, "courseId": ["$in": courseIds], "passed": true]
        let response: CourseFindResponse<CourseProgressDocument> = try await json(
            path: "db/courses_progress/_find", method: "POST",
            body: ["selector": selector, "limit": 50000]
        )
        return Dictionary(grouping: response.docs.filter(\.passed), by: \.courseId)
            .mapValues { Set($0.map(\.stepNum)) }
    }

    func bulkProgress(_ documents: [[String: Any]]) async throws {
        guard !documents.isEmpty else { return }
        let results: [CourseBulkResult] = try await json(
            path: "db/courses_progress/_bulk_docs", method: "POST", body: ["docs": documents]
        )
        if let failed = results.first(where: { $0.error != nil }) {
            throw CoursesAPIError.bulk(failed.reason ?? failed.error ?? "Course progress failed")
        }
    }

    func tags() async throws -> [CourseTag] {
        let response: CourseFindResponse<CourseTag> = try await json(
            path: "db/tags/_find", method: "POST",
            body: ["selector": ["db": "courses", "docType": "definition"]]
        )
        return response.docs.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func courseIDs(tagId: String) async throws -> Set<String> {
        let response: CourseFindResponse<CourseTagLink> = try await json(
            path: "db/tags/_find", method: "POST",
            body: ["selector": ["db": "courses", "docType": "link", "tagId": tagId]]
        )
        return Set(response.docs.compactMap(\.linkId))
    }

    func recordVisit(course: CourseDocument) async throws {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let body: [String: Any] = [
            "courseId": course.id, "title": course.courseTitle, "user": session.username,
            "type": "visit", "time": now, "createdOn": session.serverCode,
            "parentCode": session.parentCode, "androidId": NSNull(),
            "deviceName": "iPhone", "customDeviceName": NSNull(),
            "session": session.sessionCookie,
            PlanetAppIdentity.fieldName: PlanetAppIdentity.appId
        ]
        let _: CourseWriteResult = try await json(path: "db/course_activities", method: "POST", body: body)
    }

    func data(path: String) async throws -> Data { try await request(path: path, method: "GET", body: nil) }
    func contentLength(path: String) async throws -> Int64? {
        let (_, response) = try await rawRequest(path: path, method: "HEAD", body: nil)
        return response.expectedContentLength >= 0 ? response.expectedContentLength : nil
    }

    func courseAssetPath(courseId: String, filename: String) -> String {
        "db/courses/\(segment(courseId))/\(segment(filename))"
    }
    func resourcePath(resourceId: String, filename: String) -> String {
        "db/resources/\(segment(resourceId))/\(segment(filename))"
    }

    private func json<T: Decodable>(path: String, method: String, body: [String: Any]?) async throws -> T {
        let value = try await request(path: path, method: method, body: body)
        do { return try JSONDecoder().decode(T.self, from: value) }
        catch { throw CoursesAPIError.invalidResponse }
    }

    private func request(path: String, method: String, body: [String: Any]?) async throws -> Data {
        let (data, _) = try await rawRequest(path: path, method: method, body: body)
        return data
    }

    private func rawRequest(path: String, method: String, body: [String: Any]?) async throws -> (Data, URLResponse) {
        guard !session.username.isEmpty, !session.password.isEmpty,
              let root = URL(string: session.baseURL.hasSuffix("/") ? session.baseURL : "\(session.baseURL)/"),
              let url = URL(string: path, relativeTo: root)?.absoluteURL else {
            throw CoursesAPIError.invalidConfiguration
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let raw = "\(session.username):\(session.password)"
        request.setValue("Basic \(Data(raw.utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        if !session.sessionCookie.isEmpty {
            request.setValue(session.sessionCookie.hasPrefix("AuthSession=") ? session.sessionCookie : "AuthSession=\(session.sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CoursesAPIError.invalidResponse }
        switch http.statusCode {
        case 200...299: return (data, response)
        case 401: throw CoursesAPIError.unauthorized
        case 403: throw CoursesAPIError.forbidden
        case 404: throw CoursesAPIError.notFound
        case 409: throw CoursesAPIError.conflict
        default: throw CoursesAPIError.server(http.statusCode)
        }
    }

    private func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
