import Foundation

/// A Planet `meetups` document linked to a team calendar.
struct TeamMeetup: Identifiable {
    let id: String
    let revision: String
    let title: String
    let description: String
    let startDate: Int64
    let endDate: Int64?
    let startTime: String
    let endTime: String
    let recurring: String
    let recurringNumber: Int
    /// Calendar weekdays, 1 = Sunday … 7 = Saturday.
    let weekdays: Set<Int>
    let category: String
    let location: String
    let link: String
    let createdBy: String
    let raw: [String: Any]

    init?(document: [String: Any]) {
        guard let id = document["_id"] as? String, !id.isEmpty,
              let start = TeamMeetup.millis(document["startDate"]) else { return nil }
        func text(_ key: String) -> String { document[key] as? String ?? "" }
        self.id = id
        revision = text("_rev")
        title = text("title")
        description = text("description")
        startDate = start
        endDate = TeamMeetup.millis(document["endDate"])
        startTime = text("startTime")
        endTime = text("endTime")
        recurring = text("recurring")
        recurringNumber = (document["recurringNumber"] as? NSNumber)?.intValue ?? 10
        weekdays = Set((document["day"] as? [String] ?? []).compactMap(TeamMeetup.weekday(named:)))
        category = text("category")
        location = text("meetupLocation")
        link = text("meetupLink")
        createdBy = text("createdBy")
        raw = document
    }

    /// Dates arrive as numbers, but some servers store them as text; Android's `optLong` reads both.
    static func millis(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        if let text = value as? String { return Int64(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    nonisolated static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    nonisolated static func weekday(named name: String) -> Int? {
        weekdayNames.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }.map { $0 + 1 }
    }

    var startDay: Date { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(startDate) / 1000)) }
    var endDay: Date? { endDate.map { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: TimeInterval($0) / 1000)) } }

    var timeText: String { [startTime, endTime].filter { !$0.isEmpty }.joined(separator: " – ") }

    /// Whether an occurrence of the event covers `day`, following Planet's recurrence rules
    /// (as in Android's `TeamMeetup.occurrences`).
    func occurs(on day: Date) -> Bool {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: day)
        let start = startDay
        let duration = max(Self.days(from: start, to: endDay ?? start), 0)
        let count = max(recurringNumber, 0)
        guard target >= start else { return false }
        switch recurring {
        case "daily", "weekly":
            for back in 0...duration {
                guard let candidate = calendar.date(byAdding: .day, value: -back, to: target), candidate >= start else { continue }
                if recurring == "daily" {
                    if Self.days(from: start, to: candidate) < count { return true }
                } else if weekdays.contains(calendar.component(.weekday, from: candidate)),
                          weeklyOccurrenceNumber(start: start, date: candidate) <= count {
                    return true
                }
            }
            return false
        default:
            return Self.days(from: start, to: target) <= duration
        }
    }

    private func weeklyOccurrenceNumber(start: Date, date: Date) -> Int {
        let elapsed = Self.days(from: start, to: date) + 1
        let startWeekday = Calendar.current.component(.weekday, from: start)
        let remaining = (0..<(elapsed % 7)).filter { weekdays.contains((startWeekday - 1 + $0) % 7 + 1) }.count
        return (elapsed / 7) * weekdays.count + remaining
    }

    static func days(from: Date, to: Date) -> Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: from), to: Calendar.current.startOfDay(for: to)).day ?? 0
    }
}

/// Planet's meetup categories (stored value → label key).
let meetupCategories: [(value: String, key: String)] = [
    ("", "calendar_optional"), ("ICT", "calendar_category_ict"), ("First Time", "calendar_category_first_time"),
    ("Mothers", "calendar_category_mothers"), ("General", "calendar_category_general"),
    ("E Learning", "calendar_category_e_learning"), ("Farming", "calendar_category_farming"),
    ("Academic Discussion", "calendar_category_academic_discussion"),
    ("Academic Help", "calendar_category_academic_help"), ("Awareness", "calendar_category_awareness")
]

struct TeamEventValidationError: Error { let key: String }

/// What the event form edits. `json()` checks it like Android's `TeamEventDraft` and returns the
/// fields Planet stores.
struct TeamEventDraft {
    var title = ""
    var description = ""
    var startDate = Calendar.current.startOfDay(for: Date())
    var endDate: Date?
    var startTime: Date?
    var endTime: Date?
    var recurring = "none"
    var recurringNumber = 10
    var weekdays = Set<Int>()
    var category = ""
    var location = ""
    var link = ""

    init() {}

    init(meetup: TeamMeetup) {
        title = meetup.title
        description = meetup.description
        startDate = meetup.startDay
        endDate = meetup.endDate == nil ? nil : meetup.endDay
        startTime = Self.time(from: meetup.startTime, on: meetup.startDay)
        endTime = Self.time(from: meetup.endTime, on: meetup.startDay)
        recurring = ["daily", "weekly"].contains(meetup.recurring) ? meetup.recurring : "none"
        recurringNumber = meetup.recurringNumber
        weekdays = meetup.weekdays
        category = meetupCategories.contains { $0.value == meetup.category } ? meetup.category : ""
        location = meetup.location
        link = meetup.link
    }

    private static func time(from text: String, on day: Date) -> Date? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }

    private static func hhmm(_ date: Date?) -> String {
        guard let date else { return "" }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    func json(isNew: Bool) throws -> [String: Any] {
        func check(_ valid: Bool, _ key: String) throws { if !valid { throw TeamEventValidationError(key: key) } }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        let end = endDate.map { calendar.startOfDay(for: $0) }
        try check(!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "calendar_required_fields")
        try check((end ?? start) >= start, "calendar_invalid_dates")
        let startHour = Self.hhmm(startTime)
        let endHour = Self.hhmm(endTime)
        try check(endHour.isEmpty || !startHour.isEmpty, "calendar_invalid_times")
        try check((end ?? start) == start || startHour.isEmpty || !endHour.isEmpty, "calendar_invalid_times")
        if !startHour.isEmpty, !endHour.isEmpty,
           let s = Self.time(from: startHour, on: start), let e = Self.time(from: endHour, on: end ?? start) {
            try check(e >= s, "calendar_invalid_times")
        }
        if isNew {
            let today = calendar.startOfDay(for: Date())
            try check(start >= today, "calendar_past_date")
            if !startHour.isEmpty, let s = Self.time(from: startHour, on: start) {
                let now = calendar.date(bySetting: .second, value: 0, of: Date()) ?? Date()
                try check(s >= calendar.date(byAdding: .minute, value: -1, to: now)!, "calendar_past_time")
            }
        }
        try check(["none", "daily", "weekly"].contains(recurring), "calendar_invalid_recurrence")
        try check(recurring == "none" || recurringNumber >= 2, "calendar_invalid_recurrence")
        try check(recurring != "weekly" || !weekdays.isEmpty, "calendar_invalid_recurrence")
        let url = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if !url.isEmpty {
            let host = URLComponents(string: url)?.host ?? ""
            try check((url.hasPrefix("https://") || url.hasPrefix("http://"))
                      && !url.contains(where: \.isWhitespace) && host.contains(".")
                      && host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
                          !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-")
                              && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
                      }, "calendar_invalid_link")
        }
        let storedDays: [String]
        switch recurring {
        case "daily": storedDays = TeamMeetup.weekdayNames
        case "weekly": storedDays = (1...7).filter { weekdays.contains($0) }.map { TeamMeetup.weekdayNames[$0 - 1] }
        default: storedDays = []
        }
        return [
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description.trimmingCharacters(in: .whitespacesAndNewlines),
            "startDate": Int64(start.timeIntervalSince1970 * 1000),
            "endDate": end.map { Int64($0.timeIntervalSince1970 * 1000) as Any } ?? NSNull(),
            "startTime": startHour, "endTime": endHour, "recurring": recurring,
            "recurringNumber": recurring == "none" ? 10 : recurringNumber,
            "day": storedDays, "category": category,
            "meetupLocation": location.trimmingCharacters(in: .whitespacesAndNewlines), "meetupLink": url
        ]
    }
}
