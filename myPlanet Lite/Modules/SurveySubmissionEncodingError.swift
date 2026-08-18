import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveySubmissionEncodingError: LocalizedError {
    case answerEncodingFailed(index: Int, questionType: String)
    case invalidJSONObject(String)
    case missingAuthenticatedValue(index: Int, questionType: String)
    case nullAnswer(index: Int, questionType: String)
    case answerCountMismatch(expected: Int, actual: Int)

    var errorDescription: String? {
        switch self {
        case .answerEncodingFailed(let index, let type):
            return "No se pudo codificar la respuesta \(index) (question.type=\(type))."
        case .invalidJSONObject(let detail):
            return "El body de la survey contiene JSON no válido: \(detail)"
        case .missingAuthenticatedValue(let index, let type):
            return "La respuesta autenticada \(index) (question.type=\(type)) no contiene value."
        case .nullAnswer(let index, let type):
            return "La respuesta \(index) (question.type=\(type)) se convirtió en null."
        case .answerCountMismatch(let expected, let actual):
            return "Cantidad de respuestas inválida. Esperadas: \(expected), recibidas: \(actual)."
        }
    }
}
