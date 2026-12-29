import Foundation
import XCTest
@testable import myPlanet_Lite

nonisolated final class RatingStubProtocol: URLProtocol {
    nonisolated(unsafe) static var ratings: [[String: Any]] = []
    nonisolated(unsafe) static var queries: [[String: Any]] = []
    nonisolated(unsafe) static var saved: [[String: Any]] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "rating.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else { return }
        let body = Self.body(of: request)
        var payload: [String: Any] = ["ok": true]
        if url.path.hasSuffix("/_find") {
            Self.queries.append(body)
            payload = ["docs": Self.ratings]
        } else if url.path.contains("/_users/") {
            payload = ["_id": "org.couchdb.user:ana", "name": "ana", "gender": "female", "salt": "x", "derived_key": "y"]
        } else {
            Self.saved.append(body)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func body(of request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(contentsOf: buffer[0..<count])
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

@MainActor
final class CourseRatingClientTests: XCTestCase {
    private func makeClient(ratings: [[String: Any]] = []) -> ResourceLibraryClient {
        URLProtocol.registerClass(RatingStubProtocol.self)
        RatingStubProtocol.ratings = ratings
        RatingStubProtocol.queries = []
        RatingStubProtocol.saved = []
        return ResourceLibraryClient(
            writer: PlanetDocumentWriter(baseURL: "http://rating.test", username: "ana", password: "p", sessionCookie: ""),
            planetCode: "local", parentCode: "earth"
        )
    }

    func testNewCourseRatingUsesPlanetFormat() async throws {
        let client = makeClient()
        try await client.rate(itemId: "c1", title: "Curso", type: .course, rate: 4, comment: "Bien")
        let document = try XCTUnwrap(RatingStubProtocol.saved.first)
        XCTAssertEqual(document["type"] as? String, "course")
        XCTAssertEqual(document["item"] as? String, "c1")
        XCTAssertEqual(document["title"] as? String, "Curso")
        XCTAssertEqual((document["rate"] as? NSNumber)?.intValue, 4)
        XCTAssertEqual(document["comment"] as? String, "Bien")
        XCTAssertEqual(document["createdOn"] as? String, "local")
        XCTAssertEqual(document["parentCode"] as? String, "earth")
        XCTAssertNotNil(document["createdTime"])
        XCTAssertNil(document["_id"])
        let user = try XCTUnwrap(document["user"] as? [String: Any])
        XCTAssertEqual(user["name"] as? String, "ana")
        XCTAssertNil(user["salt"])
        XCTAssertNil(user["derived_key"])
    }

    func testExistingCourseRatingIsUpdated() async throws {
        let client = makeClient(ratings: [["_id": "r1", "_rev": "2-a", "createdTime": 5, "rate": 2, "comment": "Antes"]])
        try await client.rate(itemId: "c1", title: "Curso", type: .course, rate: 5, comment: "Mejor")
        let document = try XCTUnwrap(RatingStubProtocol.saved.first)
        XCTAssertEqual(document["_id"] as? String, "r1")
        XCTAssertEqual(document["_rev"] as? String, "2-a")
        XCTAssertEqual((document["createdTime"] as? NSNumber)?.intValue, 5)
        XCTAssertEqual((document["rate"] as? NSNumber)?.intValue, 5)
        let selector = try XCTUnwrap(RatingStubProtocol.queries.first?["selector"] as? [String: Any])
        XCTAssertEqual(selector["type"] as? String, "course")
        XCTAssertEqual(selector["user.name"] as? String, "ana")
    }

    func testCourseRatingsIncludeOwnRating() async throws {
        let client = makeClient(ratings: [
            ["item": "c1", "rate": 5, "comment": "Otro", "user": ["name": "luis"]],
            ["item": "c1", "rate": 2, "comment": "Mío", "user": ["name": "ana"]]
        ])
        let ratings = try await client.ratings(for: ["c1"], type: .course)
        XCTAssertEqual(ratings["c1"], ResourceRating(average: 3.5, count: 2, ownRate: 2, ownComment: "Mío"))
        let selector = try XCTUnwrap(RatingStubProtocol.queries.first?["selector"] as? [String: Any])
        XCTAssertEqual(selector["type"] as? String, "course")
    }
}
