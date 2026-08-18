import Foundation

struct VoiceQueryResponse: Decodable {
    let docs: [VoiceDocument]
}

struct VoiceDocument: Codable, Equatable {
    let id: String
    var rev: String?
    var message: String
    let docType: String?
    let time: Int64?
    let createdOn: String?
    let parentCode: String?
    let replyTo: VoiceJSONValue?
    let user: VoiceJSONValue?
    let viewIn: VoiceJSONValue?
    let messageType: String?
    let messagePlanetCode: String?
    var images: [VoiceImageReference]?
    var originalFields: [String: VoiceJSONValue]

    enum CodingKeys: String, CodingKey {
        case id = "_id"
        case rev = "_rev"
        case message, docType, time, createdOn, parentCode, replyTo
        case user, viewIn, messageType, messagePlanetCode, images
    }

    init(
        id: String, rev: String?, message: String, docType: String?, time: Int64?, createdOn: String?,
        parentCode: String?, replyTo: VoiceJSONValue?, user: VoiceJSONValue?, viewIn: VoiceJSONValue?,
        messageType: String?, messagePlanetCode: String?, images: [VoiceImageReference]?,
        originalFields: [String: VoiceJSONValue] = [:]
    ) {
        self.id = id
        self.rev = rev
        self.message = message
        self.docType = docType
        self.time = time
        self.createdOn = createdOn
        self.parentCode = parentCode
        self.replyTo = replyTo
        self.user = user
        self.viewIn = viewIn
        self.messageType = messageType
        self.messagePlanetCode = messagePlanetCode
        self.images = images
        self.originalFields = originalFields
    }

    init(from decoder: Decoder) throws {
        originalFields = try decoder.singleValueContainer().decode([String: VoiceJSONValue].self)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        rev = try container.decodeIfPresent(String.self, forKey: .rev)
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        docType = try container.decodeIfPresent(String.self, forKey: .docType)
        time = try container.decodeIfPresent(Int64.self, forKey: .time)
        createdOn = try container.decodeIfPresent(String.self, forKey: .createdOn)
        parentCode = try container.decodeIfPresent(String.self, forKey: .parentCode)
        replyTo = try container.decodeIfPresent(VoiceJSONValue.self, forKey: .replyTo)
        user = try container.decodeIfPresent(VoiceJSONValue.self, forKey: .user)
        viewIn = try container.decodeIfPresent(VoiceJSONValue.self, forKey: .viewIn)
        messageType = try container.decodeIfPresent(String.self, forKey: .messageType)
        messagePlanetCode = try container.decodeIfPresent(String.self, forKey: .messagePlanetCode)
        images = try container.decodeIfPresent([VoiceImageReference].self, forKey: .images)
    }

    func encode(to encoder: Encoder) throws {
        var fields = originalFields
        fields["_id"] = .string(id)
        fields["message"] = .string(message)
        if let rev { fields["_rev"] = .string(rev) }
        try fields.encode(to: encoder)
    }

    var userObject: [String: VoiceJSONValue] { user?.objectValue ?? [:] }
    var username: String? { userObject["userName"]?.stringValue ?? userObject["name"]?.stringValue }
    var firstName: String? { userObject["firstName"]?.stringValue }
    var lastName: String? { userObject["lastName"]?.stringValue }
    var userDisplayName: String? { userObject["name"]?.stringValue }
    var replyToID: String? { replyTo?.stringValue }
    var isDeleted: Bool {
        if case .bool(let value) = originalFields["_deleted"] { return value }
        return false
    }
}

struct VoiceImageReference: Codable, Equatable, Hashable, Identifiable {
    let resourceId: String
    let filename: String
    let markdown: String

    var id: String { "\(resourceId)/\(filename)" }
}
