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
            marks: source.marks,
            isExam: source.isExam,
            isOptionalSurveyQuestion: source.isOptionalSurveyQuestion
        )
    }

    /// Opción en el idioma original de esta pregunta para una opción que pudo guardarse traducida.
    /// Las opciones "Otro" conservan el texto escrito por la persona.
    func originalChoice(for choice: SurveyQuestionChoice) -> SurveyQuestionChoice {
        guard !choice.isOther else { return choice }
        return choices.first { $0.id == choice.id } ?? choice
    }
}
