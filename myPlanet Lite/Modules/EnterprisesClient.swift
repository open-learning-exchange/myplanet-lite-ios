import Foundation

/// An active Planet enterprise (a `teams` document with `type` "enterprise").
struct EnterpriseSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    let services: String
    let rules: String
    let isPublic: Bool
    let teamType: String
    let teamPlanetCode: String
    let createdBy: String
    let coverFileName: String?
    var memberCount: Int

    init?(document: [String: Any]) {
        guard let id = document["_id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        name = (document["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        description = document["description"] as? String ?? ""
        services = document["services"] as? String ?? ""
        rules = document["rules"] as? String ?? ""
        isPublic = document["public"] as? Bool ?? false
        teamType = (document["teamType"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "sync"
        teamPlanetCode = (document["teamPlanetCode"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? document["planetCode"] as? String ?? ""
        createdBy = document["createdBy"] as? String ?? ""
        coverFileName = (document["coverFileName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        memberCount = 0
    }
}

/// A `membership` or `request` document of the signed-in user.
struct EnterpriseRelationship {
    let id: String
    let revision: String
    let teamId: String
    let docType: String
    let isLeader: Bool
    let userId: String
}

struct EnterprisesSnapshot {
    var enterprises: [EnterpriseSummary]
    var memberships: [String: EnterpriseRelationship]
    var requests: [String: EnterpriseRelationship]
}

/// A person who can be assigned enterprise tasks.
struct EnterpriseMember: Identifiable, Hashable {
    let userId: String
    let userPlanetCode: String
    let name: String
    let fullName: String
    var id: String { "\(userId)@\(userPlanetCode)" }
    var displayName: String { fullName.isEmpty ? name : fullName }
}

struct EnterpriseTask: Identifiable {
    let id: String
    let revision: String
    let title: String
    let description: String
    let deadline: Int64
    let completed: Bool
    let assignees: [EnterpriseMember]
    let raw: [String: Any]

    init?(document: [String: Any]) {
        guard let id = document["_id"] as? String, !id.isEmpty else { return nil }
        self.id = id
        revision = document["_rev"] as? String ?? ""
        title = document["title"] as? String ?? ""
        description = document["description"] as? String ?? ""
        deadline = EnterprisesClient.int64(document["deadline"])
        completed = document["completed"] as? Bool ?? false
        assignees = EnterprisesClient.effectiveAssignees(document).map {
            EnterpriseMember(
                userId: $0["userId"] as? String ?? "",
                userPlanetCode: $0["userPlanetCode"] as? String ?? "",
                name: $0["name"] as? String ?? "",
                fullName: ($0["userDoc"] as? [String: Any])?["fullName"] as? String ?? ""
            )
        }
        raw = document
    }

    /// Android does not let a task be completed while its description has unchecked items.
    var hasPendingChecklist: Bool {
        description.components(separatedBy: .newlines).contains {
            let line = $0.trimmingCharacters(in: .whitespaces)
            return line.hasPrefix("- [ ]") || line.hasPrefix("* [ ]")
        }
    }
}

struct EnterpriseTasksSnapshot {
    let enterprise: EnterpriseSummary
    let canManage: Bool
    let tasks: [EnterpriseTask]
}

enum FinanceTransactionType: String, CaseIterable, Identifiable {
    case credit, debit
    var id: String { rawValue }
    var titleKey: String { self == .credit ? "dashboard_enterprise_finance_credit" : "dashboard_enterprise_finance_debit" }
}

struct FinanceTransaction: Identifiable {
    let id: String
    let revision: String
    let type: FinanceTransactionType
    let description: String
    let amount: Double
    let date: Int64
    var runningBalance: Double
    let receipts: [String]
}

struct FinanceSnapshot {
    let enterprise: EnterpriseSummary
    let canManage: Bool
    let transactions: [FinanceTransaction]
}

struct FinanceReceipt {
    let fileName: String
    let contentType: String
    let data: Data
}

enum EnterpriseError: Error {
    case accessDenied, notMember, conflict, invalid, server(Int)
}

/// Enterprises, their tasks and finances, following myPlanet Lite for Android (and Planet).
struct EnterprisesClient {
    let baseURL: String
    let username: String
    let password: String
    let sessionCookie: String
    let userPlanetCode: String

    static let receiptTypes: Set<String> = ["image/jpeg", "image/png", "image/webp"]

    var userId: String {
        username.lowercased().hasPrefix("org.couchdb.user:") ? username : "org.couchdb.user:\(username)"
    }
    private var writer: PlanetDocumentWriter {
        PlanetDocumentWriter(baseURL: baseURL, username: username, password: password, sessionCookie: sessionCookie)
    }

    // MARK: Enterprises

    func snapshot() async throws -> EnterprisesSnapshot {
        let docs = try await find("teams", ["type": "enterprise", "status": "active"], limit: 1000)
        var enterprises = docs.filter { $0["type"] as? String == "enterprise" && $0["status"] as? String == "active" }
            .compactMap(EnterpriseSummary.init(document:))
        let ids = Set(enterprises.map(\.id))
        let relationships = try await find("teams", ["userId": userId, "userPlanetCode": userPlanetCode], limit: 1000)
            .compactMap(Self.relationship).filter { ids.contains($0.teamId) }
        var memberships: [String: EnterpriseRelationship] = [:]
        for item in relationships where item.docType == "membership" { memberships[item.teamId] = item }
        var requests: [String: EnterpriseRelationship] = [:]
        for item in relationships where item.docType == "request" && memberships[item.teamId] == nil {
            requests[item.teamId] = item
        }
        if !ids.isEmpty {
            let counts = (try? await memberCounts(Array(ids))) ?? [:]
            for index in enterprises.indices { enterprises[index].memberCount = counts[enterprises[index].id] ?? 0 }
        }
        return EnterprisesSnapshot(enterprises: enterprises, memberships: memberships, requests: requests)
    }

    private func memberCounts(_ ids: [String]) async throws -> [String: Int] {
        let docs = try await find("teams", [
            "teamId": ["$in": ids], "docType": "membership",
            "$or": [["status": ["$exists": false]], ["status": ["$ne": "archived"]]]
        ], limit: 50000, fields: ["_id", "teamId"])
        var counts: [String: Int] = [:]
        for doc in docs { if let id = doc["teamId"] as? String { counts[id, default: 0] += 1 } }
        return counts
    }

    /// Asks to join, unless a membership or request already exists. Enterprises are `sync`, so the
    /// profile image is copied for the parent planet, as Planet does (best effort).
    func requestToJoin(_ enterprise: EnterpriseSummary, manage: TeamsManageClient) async throws {
        let existing = try await find("teams", ["userId": userId, "userPlanetCode": userPlanetCode], limit: 1000)
            .compactMap(Self.relationship)
            .contains { $0.teamId == enterprise.id && ($0.docType == "membership" || $0.docType == "request") }
        if existing { return }
        guard !enterprise.teamPlanetCode.isEmpty else { throw EnterpriseError.invalid }
        _ = try await post("teams", [
            "docType": "request", "teamId": enterprise.id, "teamType": enterprise.teamType,
            "teamPlanetCode": enterprise.teamPlanetCode, "userId": userId,
            "userPlanetCode": userPlanetCode, "createdDate": PlanetDocumentWriter.now
        ])
        if enterprise.teamType == "sync" { _ = try? await manage.replicateProfileImage() }
    }

    /// Leaves like Android: a leaving leader hands the role to another member, and the last
    /// member to leave archives the enterprise.
    func leave(_ membership: EnterpriseRelationship) async throws {
        let all = try await find("teams", [
            "teamId": membership.teamId, "docType": "membership",
            "$or": [["status": ["$exists": false]], ["status": ["$ne": "archived"]]]
        ], limit: 1000)
        let others = all.filter { $0["_id"] as? String != membership.id && $0["userId"] as? String != membership.userId }
        if membership.isLeader, let next = others.first, !others.contains(where: { $0["isLeader"] as? Bool == true }),
           let nextId = next["_id"] as? String {
            var leader = try await get("teams/\(Self.segment(nextId))")
            leader["isLeader"] = true
            _ = try await post("teams", leader)
        }
        _ = try await writer.send(try url("db/teams/\(Self.segment(membership.id))?rev=\(membership.revision)"), method: "DELETE", body: nil)
        if others.isEmpty {
            var team = try await get("teams/\(Self.segment(membership.teamId))")
            if team["status"] as? String != "archived" {
                team["status"] = "archived"
                _ = try await post("teams", team)
            }
        }
    }

    // MARK: Members (task assignees)

    func members(enterpriseId: String) async throws -> [EnterpriseMember] {
        let docs = try await find("teams", [
            "teamId": enterpriseId, "docType": "membership",
            "$or": [["status": ["$exists": false]], ["status": ["$ne": "archived"]]]
        ], limit: 1000)
        let ids = Array(Set(docs.compactMap { $0["userId"] as? String }))
        var names: [String: String] = [:]
        if !ids.isEmpty {
            for db in ["_users", "child_users", "parent_users"] {
                let profiles = (try? await find(db, ["$or": [["_id": ["$in": ids]], ["couchId": ["$in": ids]]]], limit: 1000)) ?? []
                for profile in profiles {
                    let full = ["firstName", "middleName", "lastName"].compactMap { profile[$0] as? String }
                        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
                    for key in ["_id", "couchId"] { if let id = profile[key] as? String, !full.isEmpty { names[id] = full } }
                }
            }
        }
        var seen = Set<String>()
        return docs.compactMap { doc -> EnterpriseMember? in
            guard let userId = doc["userId"] as? String else { return nil }
            let member = EnterpriseMember(
                userId: userId, userPlanetCode: doc["userPlanetCode"] as? String ?? "",
                name: userId.replacingOccurrences(of: "org.couchdb.user:", with: ""),
                fullName: names[userId] ?? ""
            )
            return seen.insert(member.id).inserted ? member : nil
        }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    // MARK: Tasks

    private func accessibleEnterprise(_ id: String) async throws -> (EnterpriseSummary, Bool) {
        let document = try await get("teams/\(Self.segment(id))")
        guard document["type"] as? String == "enterprise", let enterprise = EnterpriseSummary(document: document) else {
            throw EnterpriseError.invalid
        }
        let isMember = !(try await find("teams", [
            "teamId": id, "userId": userId, "userPlanetCode": userPlanetCode, "docType": "membership"
        ], limit: 1)).isEmpty
        if !enterprise.isPublic && !isMember { throw EnterpriseError.accessDenied }
        return (enterprise, isMember)
    }

    func tasks(enterpriseId: String) async throws -> EnterpriseTasksSnapshot {
        let (enterprise, isMember) = try await accessibleEnterprise(enterpriseId)
        let docs = try await find("tasks", [
            "link.teams": enterpriseId,
            "$or": [["status": ["$exists": false]], ["status": ["$ne": "archived"]]]
        ], limit: 1000)
        let tasks = docs.compactMap(EnterpriseTask.init(document:)).sorted {
            $0.completed != $1.completed ? !$0.completed : $0.deadline > $1.deadline
        }
        return EnterpriseTasksSnapshot(enterprise: enterprise, canManage: isMember, tasks: tasks)
    }

    func saveTask(
        enterprise: EnterpriseSummary, title: String, description: String, deadline: Int64,
        assignees: [EnterpriseMember], original: EnterpriseTask?
    ) async throws {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, deadline > 0 else { throw EnterpriseError.invalid }
        var json = original?.raw ?? [:]
        let people = assignees.map(Self.assigneeJSON)
        json["title"] = cleanTitle
        json["description"] = description.trimmingCharacters(in: .whitespacesAndNewlines)
        json["deadline"] = deadline
        json["completed"] = original?.completed ?? false
        if let first = people.first { json["assignee"] = first } else { json["assignee"] = "" }
        json["assignees"] = people
        json["link"] = ["teams": enterprise.id]
        json["sync"] = ["type": enterprise.teamType, "planetCode": enterprise.teamPlanetCode]
        json["status"] = Self.effectiveStatus(json)
        do { _ = try await post("tasks", json) } catch PlanetWriteError.status(409) { throw EnterpriseError.conflict }
        let previous = Set((original?.assignees ?? []).map(\.id))
        for person in assignees where person.userId != userId && !previous.contains(person.id) {
            try? await notify(enterpriseId: enterprise.id, assignee: person)
        }
    }

    func setCompleted(_ task: EnterpriseTask, completed: Bool) async throws {
        var current = try await get("tasks/\(Self.segment(task.id))")
        current["completed"] = completed
        current["status"] = completed ? "completed" : "to_do"
        if completed { current["completedTime"] = PlanetDocumentWriter.now } else { current.removeValue(forKey: "completedTime") }
        do { _ = try await post("tasks", current) } catch PlanetWriteError.status(409) { throw EnterpriseError.conflict }
    }

    func archiveTask(_ task: EnterpriseTask) async throws {
        var current = task.raw
        current["status"] = "archived"
        do { _ = try await post("tasks", current) } catch PlanetWriteError.status(409) { throw EnterpriseError.conflict }
    }

    private func notify(enterpriseId: String, assignee: EnterpriseMember) async throws {
        let link = "/enterprises/view/\(enterpriseId)"
        let existing = try await find("notifications", [
            "link": link, "type": "newTask", "status": "unread",
            "user": assignee.userId, "userPlanetCode": assignee.userPlanetCode
        ], limit: 1)
        guard existing.isEmpty else { return }
        _ = try await post("notifications", [
            "user": assignee.userId, "userPlanetCode": assignee.userPlanetCode,
            "message": "You were assigned a new task", "link": link,
            "linkParams": ["activeTab": "taskTab"], "type": "newTask", "priority": 1,
            "status": "unread", "time": PlanetDocumentWriter.now
        ])
    }

    static func effectiveAssignees(_ document: [String: Any]) -> [[String: Any]] {
        if let many = document["assignees"] as? [[String: Any]], !many.isEmpty { return many }
        if let one = document["assignee"] as? [String: Any] { return [one] }
        return []
    }

    private static func assigneeJSON(_ member: EnterpriseMember) -> [String: Any] {
        ["userId": member.userId, "userPlanetCode": member.userPlanetCode, "name": member.name,
         "userDoc": ["fullName": member.fullName]]
    }

    /// Planet's `effectiveTaskStatus`.
    private static func effectiveStatus(_ task: [String: Any]) -> String {
        if task["status"] as? String == "archived" { return "archived" }
        if task["completed"] as? Bool == true { return "completed" }
        if task["status"] as? String == "in_progress" { return "in_progress" }
        return "to_do"
    }

    // MARK: Finance

    func finance(enterpriseId: String) async throws -> FinanceSnapshot {
        let (enterprise, isMember) = try await accessibleEnterprise(enterpriseId)
        guard !enterprise.teamPlanetCode.isEmpty else { throw EnterpriseError.invalid }
        let docs = try await find("teams", [
            "teamId": enterpriseId, "teamPlanetCode": enterprise.teamPlanetCode, "docType": "transaction",
            "$or": [["status": ["$exists": false]], ["status": ["$ne": "archived"]]]
        ], limit: 1000)
        var balance = 0.0
        let rows = docs.compactMap(Self.transaction).sorted { $0.date < $1.date }.map { item -> FinanceTransaction in
            var row = item
            balance += item.type == .credit ? item.amount : -item.amount
            row.runningBalance = balance
            return row
        }
        return FinanceSnapshot(enterprise: enterprise, canManage: isMember, transactions: rows.reversed())
    }

    func saveTransaction(
        enterprise: EnterpriseSummary, type: FinanceTransactionType, description: String, amount: Double,
        date: Int64, original: FinanceTransaction?, keptReceipts: [String], newReceipts: [FinanceReceipt]
    ) async throws {
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, amount > 0, date > 0 else { throw EnterpriseError.invalid }
        var document: [String: Any] = [:]
        if let original { document = try await get("teams/\(Self.segment(original.id))") }
        if var attachments = document["_attachments"] as? [String: Any] {
            for key in attachments.keys where !keptReceipts.contains(key) { attachments.removeValue(forKey: key) }
            if attachments.isEmpty { document.removeValue(forKey: "_attachments") } else { document["_attachments"] = attachments }
        }
        let now = PlanetDocumentWriter.now
        document["type"] = type.rawValue
        document["description"] = text
        document["amount"] = amount
        document["date"] = date
        document["docType"] = "transaction"
        document["teamId"] = enterprise.id
        document["teamType"] = enterprise.teamType
        document["teamPlanetCode"] = enterprise.teamPlanetCode
        if document["createdDate"] == nil { document["createdDate"] = now }
        document["updatedDate"] = now
        let saved: [String: Any]
        do { saved = try await post("teams", document) } catch PlanetWriteError.status(409) { throw EnterpriseError.conflict }
        guard let id = saved["id"] as? String, var revision = saved["rev"] as? String else { throw EnterpriseError.invalid }
        for receipt in newReceipts.prefix(max(0, 2 - keptReceipts.count)) {
            guard Self.receiptTypes.contains(receipt.contentType) else { continue }
            revision = try await upload(id: id, revision: revision, receipt: receipt)
        }
    }

    func archiveTransaction(_ transaction: FinanceTransaction) async throws {
        var current = try await get("teams/\(Self.segment(transaction.id))")
        current["status"] = "archived"
        current["updatedDate"] = PlanetDocumentWriter.now
        _ = try await post("teams", current)
    }

    func receiptData(transactionId: String, name: String) async throws -> Data {
        try await raw(try url("db/teams/\(Self.segment(transactionId))/\(Self.segment(name))"), method: "GET", body: nil, contentType: nil).0
    }

    private func upload(id: String, revision: String, receipt: FinanceReceipt) async throws -> String {
        let target = try url("db/teams/\(Self.segment(id))/\(Self.segment(receipt.fileName))?rev=\(revision)")
        let (data, _) = try await raw(target, method: "PUT", body: receipt.data, contentType: receipt.contentType)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let rev = json?["rev"] as? String else { throw EnterpriseError.invalid }
        return rev
    }

    private static func transaction(_ doc: [String: Any]) -> FinanceTransaction? {
        guard let id = doc["_id"] as? String, let type = FinanceTransactionType(rawValue: doc["type"] as? String ?? "") else { return nil }
        let attachments = doc["_attachments"] as? [String: Any] ?? [:]
        let receipts = attachments.compactMap { key, value -> String? in
            receiptTypes.contains((value as? [String: Any])?["content_type"] as? String ?? "") ? key : nil
        }.sorted()
        return FinanceTransaction(
            id: id, revision: doc["_rev"] as? String ?? "", type: type,
            description: doc["description"] as? String ?? "", amount: double(doc["amount"]),
            date: int64(doc["date"]), runningBalance: 0, receipts: receipts
        )
    }

    // MARK: HTTP

    private static func relationship(_ doc: [String: Any]) -> EnterpriseRelationship? {
        guard let id = doc["_id"] as? String, let teamId = doc["teamId"] as? String,
              let type = doc["docType"] as? String else { return nil }
        return EnterpriseRelationship(
            id: id, revision: doc["_rev"] as? String ?? "", teamId: teamId, docType: type,
            isLeader: doc["isLeader"] as? Bool ?? false, userId: doc["userId"] as? String ?? ""
        )
    }

    static func int64(_ value: Any?) -> Int64 {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text) ?? 0 }
        return 0
    }

    static func double(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) ?? 0 }
        return 0
    }

    static func segment(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func url(_ path: String) throws -> URL {
        guard let url = writer.url(path) else { throw EnterpriseError.invalid }
        return url
    }

    private func get(_ path: String) async throws -> [String: Any] {
        try await writer.send(try url("db/\(path)"), method: "GET", body: nil)
    }

    private func post(_ db: String, _ document: [String: Any]) async throws -> [String: Any] {
        try await writer.send(try url("db/\(db)"), method: "POST", body: document)
    }

    private func find(_ db: String, _ selector: [String: Any], limit: Int, fields: [String]? = nil) async throws -> [[String: Any]] {
        var body: [String: Any] = ["selector": selector, "limit": limit]
        if let fields { body["fields"] = fields }
        let response = try await writer.send(try url("db/\(db)/_find"), method: "POST", body: body)
        return response["docs"] as? [[String: Any]] ?? []
    }

    private func raw(_ url: URL, method: String, body: Data?, contentType: String?) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 60
        if let contentType { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if !username.isEmpty, !password.isEmpty {
            request.setValue("Basic \(Data("\(username):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        }
        if !sessionCookie.isEmpty {
            request.setValue(sessionCookie.hasPrefix("AuthSession=") ? sessionCookie : "AuthSession=\(sessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            if status == 409 { throw EnterpriseError.conflict }
            throw EnterpriseError.server(status)
        }
        return (data, status)
    }
}
