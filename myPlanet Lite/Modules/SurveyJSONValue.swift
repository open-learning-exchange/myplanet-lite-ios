import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

enum SurveyJSONValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: SurveyJSONValue])
    case array([SurveyJSONValue])
    case null

    init(any value: Any) throws {
        switch value {
        case let value as String: self = .string(value)
        case let value as Bool: self = .bool(value)
        case let value as Int: self = .number(Double(value))
        case let value as Int64: self = .number(Double(value))
        case let value as Double: self = .number(value)
        case let value as [Any]:
            var encodedValues: [SurveyJSONValue] = []
            encodedValues.reserveCapacity(value.count)
            for element in value {
                encodedValues.append(try SurveyJSONValue(any: element))
            }
            self = .array(encodedValues)
        case let value as [String: Any]:
            var encodedValues: [String: SurveyJSONValue] = [:]
            encodedValues.reserveCapacity(value.count)
            for (key, element) in value {
                encodedValues[key] = try SurveyJSONValue(any: element)
            }
            self = .object(encodedValues)
        case is NSNull: self = .null
        default:
            throw SurveySubmissionEncodingError.invalidJSONObject(String(describing: type(of: value)))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}
