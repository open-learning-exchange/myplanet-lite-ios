import XCTest
@testable import myPlanet_Lite

final class SurveySubmissionEncodingTests: XCTestCase {
    private func wrapped(_ value: SurveyAnswerValue) -> SurveyAnswerPayload {
        SurveyAnswerPayload(value: value, mistakes: 0, passed: true, grade: 0)
    }

    private func jsonObject<T: Encodable>(_ value: T) throws -> Any {
        let data = try JSONEncoder().encode(value)
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    private func assertJSONEqual(
        _ actual: Any,
        _ expected: Any,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(actual as? NSObject, expected as? NSObject, file: file, line: line)
    }

    func testShortAnswerIsTrimmedString() throws {
        let value = SurveyAnswerValue.text(SurveySubmissionEncoding.trimmedText("  Respuesta corta \n"))
        assertJSONEqual(try jsonObject(value), "Respuesta corta")
    }

    func testLongAnswerIsTrimmedString() throws {
        let value = SurveyAnswerValue.text(
            SurveySubmissionEncoding.trimmedText(" \nEsta es una respuesta larga.\nSegunda línea. \n")
        )
        assertJSONEqual(try jsonObject(value), "Esta es una respuesta larga.\nSegunda línea.")
    }

    func testSingleSelectionIsCompleteOriginalChoice() throws {
        let value = SurveyAnswerValue.choice(
            SurveyQuestionChoice(id: "choice-yes", text: "Sí", isOther: false)
        )
        assertJSONEqual(try jsonObject(value), [
            "id": "choice-yes",
            "text": "Sí",
            "isOther": false
        ])
    }

    func testMultipleSelectionIsAlwaysArrayOfCompleteChoices() throws {
        let value = SurveyAnswerValue.choices([
            SurveyQuestionChoice(id: "choice-a", text: "Opción A", isOther: false)
        ])
        assertJSONEqual(try jsonObject(value), [[
            "id": "choice-a",
            "text": "Opción A",
            "isOther": false
        ]])
    }

    func testSingleOtherUsesTrimmedCustomText() throws {
        let value = SurveyAnswerValue.choice(
            SurveyQuestionChoice(
                id: "other",
                text: SurveySubmissionEncoding.trimmedText("  Mi respuesta personalizada  "),
                isOther: true
            )
        )
        assertJSONEqual(try jsonObject(value), [
            "id": "other",
            "text": "Mi respuesta personalizada",
            "isOther": true
        ])
    }

    func testMultipleOtherIsIncludedInSameArray() throws {
        let value = SurveyAnswerValue.choices([
            SurveyQuestionChoice(id: "choice-a", text: "Opción A", isOther: false),
            SurveyQuestionChoice(id: "other", text: "Otra respuesta personalizada", isOther: true)
        ])
        assertJSONEqual(try jsonObject(value), [
            ["id": "choice-a", "text": "Opción A", "isOther": false],
            ["id": "other", "text": "Otra respuesta personalizada", "isOther": true]
        ])
    }

    func testRatingScaleIsNumericStringNotNumber() throws {
        let object = try jsonObject(SurveyAnswerValue.text("7"))
        XCTAssertEqual(object as? String, "7")
        XCTAssertFalse(object is NSNumber)
        XCTAssertEqual(surveyScaleMaximum(nil), 9)
        XCTAssertEqual(surveyScaleMaximum(0), 9)
        XCTAssertEqual(surveyScaleMaximum(-1), 9)
        XCTAssertEqual(surveyScaleMaximum(8), 8)
    }

    func testAuthenticatedBodyWrapsEveryAnswerAndPreservesOrder() throws {
        let answers = fixtureAnswers()
        let fields: [String: Any] = [
            "type": "survey",
            "parentId": "survey-id@course-id",
            "parent": [
                "_id": "survey-id",
                "_rev": "1-revision",
                "name": "Survey",
                "type": "surveys",
                "teamShareAllowed": false,
                "questions": [],
                "description": "Description"
            ],
            "user": ["_id": "org.couchdb.user:user", "name": "User", "betaEnabled": false],
            "team": ["_id": "team-id", "name": "Team", "type": "local"],
            "grade": 0,
            "status": "complete",
            "startTime": 1_750_000_000_000,
            "lastUpdateTime": 1_750_000_010_000,
            "source": "planet",
            "parentCode": "parent",
            "deviceName": "iPhone",
            "customDeviceName": "Test iPhone"
        ]

        let questionTypes = ["input", "textarea", "select", "selectmultiple", "select", "selectmultiple", "ratingscale"]
        let body = try SurveySubmissionEncoding.authenticatedBody(
            fields: fields,
            answers: answers,
            questionTypes: questionTypes
        )
        let requestData = try SurveySubmissionEncoding.encodeAndValidate(
            body: body,
            questionTypes: questionTypes,
            authenticated: true
        )
        let encodedBody = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: requestData) as? [String: Any]
        )
        let encodedAnswers = encodedBody["answers"] as? [[String: Any]]
        XCTAssertEqual(encodedAnswers?.count, answers.count)
        XCTAssertEqual(encodedAnswers?.first?["value"] as? String, "Respuesta corta")
        XCTAssertEqual(encodedAnswers?.last?["value"] as? String, "9")
        XCTAssertEqual(encodedAnswers?.first?["mistakes"] as? Int, 0)
        XCTAssertEqual(encodedAnswers?.first?["passed"] as? Bool, true)
        XCTAssertEqual(encodedAnswers?.first?["grade"] as? Int, 0)
        XCTAssertEqual(encodedBody["parentId"] as? String, "survey-id@course-id")
        XCTAssertEqual(encodedBody["type"] as? String, "survey")
    }

    func testPublicBodyContainsOnlyDirectValuesInQuestionOrder() throws {
        let questionTypes = ["input", "textarea", "select", "selectmultiple", "select", "selectmultiple", "ratingscale"]
        let body = try SurveySubmissionEncoding.publicBody(
            answers: fixtureAnswers(),
            questionTypes: questionTypes
        )
        let requestData = try SurveySubmissionEncoding.encodeAndValidate(
            body: body,
            questionTypes: questionTypes,
            authenticated: false
        )
        let encodedBody = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: requestData) as? [String: Any]
        )
        XCTAssertEqual(Set(encodedBody.keys), ["answers"])
        let answers = try XCTUnwrap(encodedBody["answers"] as? [Any])
        XCTAssertEqual(answers.count, 7)
        XCTAssertEqual(answers[0] as? String, "Respuesta corta")
        XCTAssertEqual((answers[2] as? [String: Any])?["id"] as? String, "choice-yes")
        XCTAssertEqual((answers[4] as? [String: Any])?["text"] as? String, "Mi respuesta personalizada")
        XCTAssertEqual(((answers[5] as? [[String: Any]])?[1])?["id"] as? String, "other")
        XCTAssertEqual(answers[6] as? String, "9")
        XCTAssertFalse(answers[6] is NSNumber)
    }

    func testValidationRejectsNullAndMissingAuthenticatedValue() throws {
        let types = ["input"]
        XCTAssertThrowsError(
            try SurveySubmissionEncoding.encodeAndValidate(
                body: ["answers": [NSNull()]],
                questionTypes: types,
                authenticated: false
            )
        )
        XCTAssertThrowsError(
            try SurveySubmissionEncoding.encodeAndValidate(
                body: ["answers": [["answer": "incorrect"]]],
                questionTypes: types,
                authenticated: true
            )
        )
    }

    private func fixtureAnswers() -> [SurveyAnswerPayload] {
        [
            wrapped(.text("Respuesta corta")),
            wrapped(.text("Esta es una respuesta larga que puede contener varias líneas.")),
            wrapped(.choice(SurveyQuestionChoice(id: "choice-yes", text: "Sí", isOther: false))),
            wrapped(.choices([
                SurveyQuestionChoice(id: "choice-a", text: "Opción A", isOther: false),
                SurveyQuestionChoice(id: "choice-c", text: "Opción C", isOther: false)
            ])),
            wrapped(.choice(SurveyQuestionChoice(id: "other", text: "Mi respuesta personalizada", isOther: true))),
            wrapped(.choices([
                SurveyQuestionChoice(id: "choice-a", text: "Opción A", isOther: false),
                SurveyQuestionChoice(id: "other", text: "Otra respuesta personalizada", isOther: true)
            ])),
            wrapped(.text("9"))
        ]
    }
}
