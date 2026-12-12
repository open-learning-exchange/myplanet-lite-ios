import SwiftUI
import EventKit
import EventKitUI
import Combine

// MARK: - Time ranges (Android's CalendarOverlapValidator)

extension TeamMeetup {
    /// The first day of each occurrence, following Planet's recurrence rules.
    func occurrenceStarts() -> [Date] {
        let calendar = Calendar.current
        let start = startDay
        let count = max(recurringNumber, 0)
        switch recurring {
        case "daily":
            return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        case "weekly" where !weekdays.isEmpty:
            var result: [Date] = []
            var day = start
            // A year of weeks is plenty: Planet caps recurrences well below that.
            for _ in 0..<(count * 7 + 7) where result.count < count {
                if weekdays.contains(calendar.component(.weekday, from: day)) { result.append(day) }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
            return result
        default:
            return [start]
        }
    }

    /// Half-open ranges: back-to-back events do not overlap; all-day end dates are inclusive.
    func timeRanges() -> [Range<Date>] {
        let calendar = Calendar.current
        let duration = max(Self.days(from: startDay, to: endDay ?? startDay), 0)
        return occurrenceStarts().compactMap { day in
            let begin: Date
            let end: Date
            if startTime.isEmpty {
                begin = day
                end = calendar.date(byAdding: .day, value: duration + 1, to: day) ?? day
            } else {
                begin = Self.time(startTime, on: day) ?? day
                if !endTime.isEmpty, let last = calendar.date(byAdding: .day, value: duration, to: day) {
                    end = Self.time(endTime, on: last) ?? begin.addingTimeInterval(60)
                } else {
                    end = begin.addingTimeInterval(60)
                }
            }
            return begin..<max(end, begin.addingTimeInterval(0.001))
        }
    }

    static func time(_ text: String, on day: Date) -> Date? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}

// MARK: - Linked iOS calendars

/// The iPhone's calendars (iCloud, Google, Exchange… whatever the user added in Settings),
/// standing in for Android's synced Google calendars. Each team or community calendar keeps its
/// own list of linked calendars, like Android's `GoogleCalendarSelectionStore`.
@MainActor
final class DeviceCalendarStore: ObservableObject {
    static let shared = DeviceCalendarStore()
    let store = EKEventStore()

    var hasFullAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        if hasFullAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    func calendars() -> [EKCalendar] {
        store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private static func key(_ scope: String) -> String { "ios_calendar_selection_\(scope)" }

    func selected(scope: String) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: Self.key(scope)) ?? [])
    }

    func setSelected(_ ids: Set<String>, scope: String) {
        UserDefaults.standard.set(Array(ids), forKey: Self.key(scope))
        objectWillChange.send()
    }

    func events(scope: String, from: Date, to: Date) -> [EKEvent] {
        let ids = selected(scope: scope)
        guard hasFullAccess, !ids.isEmpty else { return [] }
        let calendars = store.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: from, end: to, calendars: calendars)
        return store.events(matching: predicate)
    }
}

enum CalendarOverlap: Error {
    case planet, device, checkFailed

    var messageKey: String {
        switch self {
        case .planet: return "calendar_overlap_planet"
        case .device: return "calendar_overlap_ios"
        case .checkFailed: return "calendar_overlap_check_failed_ios"
        }
    }
}

/// Checks a new event against the other Planet events and the linked iOS calendars.
@MainActor
func validateCalendarOverlap(candidate: TeamMeetup, existing: [TeamMeetup], scope: String) throws {
    let ranges = candidate.timeRanges()
    for event in existing where event.id != candidate.id {
        for old in event.timeRanges() where ranges.contains(where: { $0.overlaps(old) }) {
            throw CalendarOverlap.planet
        }
    }
    let device = DeviceCalendarStore.shared
    guard !device.selected(scope: scope).isEmpty else { return }
    guard device.hasFullAccess else { throw CalendarOverlap.checkFailed }
    for range in ranges {
        let events = device.events(scope: scope, from: range.lowerBound, to: range.upperBound)
        if events.contains(where: { event in
            guard let start = event.startDate, let end = event.endDate else { return false }
            return range.overlaps(start..<max(end, start.addingTimeInterval(0.001)))
        }) {
            throw CalendarOverlap.device
        }
    }
}

/// Picks which iOS calendars to show next to this calendar's Planet events.
struct DeviceCalendarPicker: View {
    let scope: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var device = DeviceCalendarStore.shared
    @State private var selection: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(LocalizedStringKey("calendar_ios_hint")).font(.footnote).foregroundColor(.secondary)
                }
                let calendars = device.calendars()
                if calendars.isEmpty {
                    Text(LocalizedStringKey("calendar_ios_no_calendars")).foregroundColor(.secondary)
                }
                ForEach(calendars, id: \.calendarIdentifier) { calendar in
                    Button {
                        if selection.contains(calendar.calendarIdentifier) {
                            selection.remove(calendar.calendarIdentifier)
                        } else {
                            selection.insert(calendar.calendarIdentifier)
                        }
                    } label: {
                        HStack {
                            Circle().fill(Color(cgColor: calendar.cgColor)).frame(width: 12, height: 12)
                            VStack(alignment: .leading) {
                                Text(calendar.title).foregroundColor(.primary)
                                Text(calendar.source.title).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if selection.contains(calendar.calendarIdentifier) {
                                Image(systemName: "checkmark").foregroundColor(Color("button_primary"))
                            }
                        }
                    }
                }
                if !device.selected(scope: scope).isEmpty {
                    Button(LocalizedStringKey("calendar_google_disconnect"), role: .destructive) {
                        device.setSelected([], scope: scope)
                        dismiss()
                    }
                }
            }
            .navigationTitle(LocalizedStringKey("calendar_ios_choose"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey("dashboard_enterprise_tasks_save")) {
                        device.setSelected(selection, scope: scope)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { selection = device.selected(scope: scope) }
    }
}

// MARK: - Add to the iOS calendar (Android's "Add to Google Calendar")

extension TeamMeetup {
    /// One occurrence as an iOS event for the user to review and save, like Android's export.
    func deviceEvent(occurrence day: Date, in store: EKEventStore) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.title = title
        event.location = location
        event.notes = [description, link].filter { !$0.isEmpty }.joined(separator: "\n\n")
        if let url = URL(string: link), !link.isEmpty { event.url = url }
        let calendar = Calendar.current
        let duration = max(Self.days(from: startDay, to: endDay ?? startDay), 0)
        let last = calendar.date(byAdding: .day, value: duration, to: day) ?? day
        if startTime.isEmpty && endTime.isEmpty {
            event.isAllDay = true
            event.startDate = day
            event.endDate = last
        } else {
            event.startDate = Self.time(startTime, on: day) ?? day
            event.endDate = endTime.isEmpty ? event.startDate.addingTimeInterval(3600) : (Self.time(endTime, on: last) ?? event.startDate)
        }
        event.calendar = store.defaultCalendarForNewEvents
        return event
    }
}

/// iOS's own event editor, so the user chooses the calendar and confirms before saving.
struct DeviceEventEditor: UIViewControllerRepresentable {
    let event: EKEvent
    let store: EKEventStore
    let onFinish: () -> Void

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            onFinish()
        }
    }
}

struct DeviceEventItem: Identifiable {
    let event: EKEvent
    var id: ObjectIdentifier { ObjectIdentifier(event) }
}
