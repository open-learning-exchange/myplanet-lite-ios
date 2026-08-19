import Foundation

struct TeamMembersContext {
    let teamId: String
    let teamName: String?
    let teamPlanetCode: String?
    let teamType: String
}

struct TeamMembershipDocument: Codable, Identifiable {
    let id: String?
    let revision: String?
    let teamId: String?
    let userId: String?
    let teamPlanetCode: String?
    let teamType: String?
    let userPlanetCode: String?
    let docType: String?
    let isLeader: Bool?
    let status: String?

    enum CodingKeys: String, CodingKey {
        case id = "_id", revision = "_rev", teamId, userId, teamPlanetCode
        case teamType, userPlanetCode, docType, isLeader, status
    }
}

struct TeamJoinRequestDocument: Codable, Identifiable {
    let id: String?
    let revision: String?
    let teamId: String?
    let teamType: String?
    let teamPlanetCode: String?
    let userId: String?
    let userPlanetCode: String?

    enum CodingKeys: String, CodingKey {
        case id = "_id", revision = "_rev", teamId, teamType, teamPlanetCode, userId, userPlanetCode
    }
}

struct TeamUserDocument: Codable, Identifiable {
    let id: String
    let name: String?
    let planetCode: String?
    let parentCode: String?
    let firstName: String?
    let middleName: String?
    let lastName: String?
    let email: String?
    let language: String?
    let phoneNumber: String?
    let birthDate: String?
    let gender: String?
    let level: String?
    let attachments: [String: TeamUserAttachment]?

    enum CodingKeys: String, CodingKey {
        case id = "_id", name, planetCode, parentCode, firstName, middleName, lastName
        case email, language, phoneNumber, birthDate, gender, level
        case attachments = "_attachments"
    }

    var username: String {
        id.replacingOccurrences(of: "org.couchdb.user:", with: "", options: [.caseInsensitive])
    }

    var fullName: String {
        let value = [firstName, middleName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return value.isEmpty ? (name?.isEmpty == false ? name! : username) : value
    }

    var hasAvatar: Bool { attachments?["img"] != nil }
}

struct TeamUserAttachment: Codable {
    let contentType: String?
    let digest: String?
    let length: Int?
    let stub: Bool?

    enum CodingKeys: String, CodingKey {
        case contentType = "content_type", digest, length, stub
    }
}

struct TeamMemberItem: Identifiable {
    let membership: TeamMembershipDocument
    let profile: TeamUserDocument?

    var id: String { membership.id ?? membership.userId ?? UUID().uuidString }
    var username: String {
        (membership.userId ?? profile?.id ?? "")
            .replacingOccurrences(of: "org.couchdb.user:", with: "", options: [.caseInsensitive])
    }
    var fullName: String { profile?.fullName ?? username }
    var isLeader: Bool { membership.isLeader == true }
}

struct TeamRequestItem: Identifiable {
    let request: TeamJoinRequestDocument
    let profile: TeamUserDocument?
    var id: String { request.id ?? request.userId ?? UUID().uuidString }
    var username: String {
        (request.userId ?? profile?.id ?? "")
            .replacingOccurrences(of: "org.couchdb.user:", with: "", options: [.caseInsensitive])
    }
    var fullName: String { profile?.fullName ?? username }
}

struct TeamFindResponse<T: Decodable>: Decodable { let docs: [T] }

struct TeamBulkResult: Decodable {
    let ok: Bool?
    let id: String?
    let rev: String?
    let error: String?
    let reason: String?
}
