import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyDocument {
    var isExam: Bool {
        questions.contains(where: \.isExam)
    }

    func mergingSurveyStructure(from source: SurveyDocument) -> SurveyDocument {
        let sourceQuestionsByKey = Dictionary(source.questions.map { ($0.structureKey, $0) }, uniquingKeysWith: { first, _ in first })
        let mergedQuestions = questions.enumerated().map { index, translatedQuestion in
            let sourceQuestion = sourceQuestionsByKey[translatedQuestion.structureKey]
                ?? (source.questions.indices.contains(index) ? source.questions[index] : nil)
            return translatedQuestion.mergingSurveyStructure(from: sourceQuestion)
        }

        return SurveyDocument(
            id: source.id,
            rev: source.rev,
            name: name,
            description: description,
            teamId: source.teamId,
            sourceSurveyId: source.sourceSurveyId,
            courseId: source.courseId,
            passingPercentage: source.passingPercentage,
            teamShareAllowed: source.teamShareAllowed,
            createdDate: source.createdDate,
            languageCode: languageCode,
            questions: mergedQuestions,
            wasTranslatedWithAI: wasTranslatedWithAI
        )
    }
}
