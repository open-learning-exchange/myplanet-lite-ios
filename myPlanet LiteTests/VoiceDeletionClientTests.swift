import XCTest
@testable import myPlanet_Lite

@MainActor
final class VoiceDeletionClientTests: XCTestCase {
    func testDeleteRequestAndSuccessfulResponse() async throws {
        let session = DeleteMockSession(statuses: [201])
        let before = Int64(Date().timeIntervalSince1970 * 1000)
        let result = try await VoiceDeletionClient(session: session).delete(
            document: document(), baseURL: "https://planet.example", sessionCookie: "cookie"
        )
        let after = Int64(Date().timeIntervalSince1970 * 1000)

        XCTAssertEqual(result, VoiceEditSuccess(ok: true, id: "voice-id", rev: "4-new"))
        let request = try XCTUnwrap(session.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://planet.example/db/news/")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "AuthSession=cookie")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["_id"] as? String, "voice-id")
        XCTAssertEqual(body["_rev"] as? String, "3-old")
        XCTAssertEqual(body["_deleted"] as? Bool, true)
        XCTAssertEqual(body["message"] as? String, "Original")
        XCTAssertNotNil(body["viewIn"])
        XCTAssertNotNil(body["images"])
        let timestamp = try XCTUnwrap(body["updatedDate"] as? Int64 ?? (body["updatedDate"] as? NSNumber)?.int64Value)
        XCTAssertGreaterThanOrEqual(timestamp, before)
        XCTAssertLessThanOrEqual(timestamp, after)
    }

    func testMappedHTTPErrorResponses() async throws {
        let cases: [(Int, VoiceDeletionError)] = [
            (401, .sessionExpired), (403, .sessionExpired), (404, .notFound),
            (409, .revisionConflict), (500, .server(500))
        ]
        for (status, expected) in cases {
            let client = VoiceDeletionClient(session: DeleteMockSession(statuses: [status]))
            do {
                _ = try await client.delete(document: document(), baseURL: "https://planet.example", sessionCookie: "x")
                XCTFail("Expected error for \(status)")
            } catch let error as VoiceDeletionError {
                XCTAssertEqual(error, expected)
            }
        }
    }

    func testDuplicateRequestIsPrevented() async throws {
        let session = DeleteMockSession(statuses: [200], delayNanoseconds: 150_000_000)
        let client = VoiceDeletionClient(session: session)
        let coordinator = VoiceDeletionCoordinator()
        let first = Task {
            try await coordinator.delete(
                document: document(), baseURL: "https://planet.example", sessionCookie: "x", client: client
            )
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        do {
            _ = try await coordinator.delete(
                document: document(), baseURL: "https://planet.example", sessionCookie: "x", client: client
            )
            XCTFail("Expected duplicate request")
        } catch let error as VoiceDeletionError {
            XCTAssertEqual(error, .duplicateRequest)
        }
        _ = try await first.value
        XCTAssertEqual(session.requests.count, 1)
    }

    private func document() -> VoiceDocument {
        let image = VoiceImageReference(resourceId: "resource", filename: "image.jpg", markdown: "![](resources/resource/image.jpg)")
        return VoiceDocument(
            id: "voice-id", rev: "3-old", message: "Original", docType: "message", time: 1787000000000,
            createdOn: "planet", parentCode: "parent", replyTo: .null,
            user: .object(["name": .string("Author")]),
            viewIn: .array([.object(["section": .string("community")])]),
            messageType: "news", messagePlanetCode: "planet", images: [image]
        )
    }
}

private final class DeleteMockSession: VoiceEditingSession {
    private(set) var requests: [URLRequest] = []
    private var statuses: [Int]
    private let delayNanoseconds: UInt64

    init(statuses: [Int], delayNanoseconds: UInt64 = 0) {
        self.statuses = statuses
        self.delayNanoseconds = delayNanoseconds
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        if delayNanoseconds > 0 { try await Task.sleep(nanoseconds: delayNanoseconds) }
        let status = statuses.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        let body = status == 200 || status == 201
            ? #"{"ok":true,"id":"voice-id","rev":"4-new"}"#
            : #"{"error":"failure"}"#
        return (Data(body.utf8), response)
    }
}
