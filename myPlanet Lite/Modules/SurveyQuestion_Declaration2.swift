import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveyQuestion {
    func mergingSurveyStructure(from source: SurveyQuestion?) -> SurveyQuestion {
        guard let source else { return self }
        let translatedChoicesById = Dictionary(choices.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let mergedChoices = source.choices.map { sourceChoice in
            SurveyQuestionChoice(
                id: sourceChoice.id,
                text: translatedChoicesById[sourceChoice.id]?.text ?? sourceChoice.text,
                isOther: sourceChoice.isOther
            )
        }

        return SurveyQuestion(
            id: source.id,
            body: body,
            type: source.type,
            choices: mergedChoices,
            correctChoice: source.correctChoice,
            correctChoices: source.correctChoices,
            hasOtherOption: source.hasOtherOption,
            scaleMax: source.scaleMax,
            scaleLabels: mergedScaleLabels(from: source),
            marks: source.marks,
            isExam: source.isExam,
            isOptionalSurveyQuestion: source.isOptionalSurveyQuestion
        )
    }

    func mergedScaleLabels(from source: SurveyQuestion) -> [String]? {
        source.scaleLabels?.enumerated().map { index, label in
            guard !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let translated = scaleLabels, translated.indices.contains(index),
                  !translated[index].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return label
            }
            return translated[index]
        }
    }

    func visibleScaleLabels(maximumRating: Int) -> [String] {
        let source = scaleLabels ?? []
        let labels = (0..<maximumRating).map { index in
            source.indices.contains(index) ? source[index].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        }
        return labels.contains { !$0.isEmpty } ? labels : []
    }

    func originalChoice(for choice: SurveyQuestionChoice) -> SurveyQuestionChoice {
        guard !choice.isOther else { return choice }
        return choices.first { $0.id == choice.id } ?? choice
    }
}
