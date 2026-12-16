import SwiftUI
import EventKit
import UIKit
import Combine

/// The selected team's calendar: pick a day to see its events, create events and open one to
/// edit or delete it.
struct TeamCalendarView: View {
    let client: TeamCalendarClient
    let teamId: String
    let planetCode: String
    let isOffline: Bool
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var events: [TeamMeetup] = []
    @State private var isLoading = false
    @State private var errorKey: String?
    @State private var showCreate = false
    @State private var selectedEvent: TeamMeetup?
    @State private var showDevicePicker = false
    @State private var showPermissionAlert = false
    @State private var deviceEvents: [EKEvent] = []
    @ObservedObject private var device = DeviceCalendarStore.shared

    private var linkedCalendars: Set<String> { device.selected(scope: teamId) }

    private var dayEvents: [TeamMeetup] {
        events.filter { $0.occurs(on: selectedDay) }
            .sorted { ($0.startTime.isEmpty ? "" : $0.startTime) < ($1.startTime.isEmpty ? "" : $1.startTime) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if teamId.isEmpty {
                message("resources_select_team_hint", image: "calendar")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        // Like Android, days with events show a dot under the number.
                        EventMarkedCalendar(selectedDay: $selectedDay, events: events,
                                            tint: UIColor(named: "button_primary") ?? .tintColor)
                            .accessibilityLabel(Text(LocalizedStringKey("calendar_choose_date")))
                        HStack {
                            Text(LocalizedStringKey("calendar_events")).font(.headline)
                            Spacer()
                            if isLoading { ProgressView() }
                            Button { showCreate = true } label: { Image(systemName: "plus.circle").font(.title2) }
                                .disabled(isOffline)
                                .accessibilityLabel(Text(LocalizedStringKey("calendar_create_event")))
                        }
                        deviceCalendarBar
                        if let errorKey {
                            Text(LocalizedStringKey(errorKey)).foregroundColor(.secondary)
                        } else if dayEvents.isEmpty && deviceEvents.isEmpty && !isLoading {
                            Text(LocalizedStringKey("calendar_no_events")).foregroundColor(.secondary)
                        }
                        ForEach(dayEvents) { event in
                            Button { selectedEvent = event } label: { eventRow(event) }.buttonStyle(.plain)
                        }
                        ForEach(deviceEvents, id: \.eventIdentifier) { event in
                            deviceEventRow(event)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .refreshable { await load() }
            }
        }
        .task(id: "\(teamId)|\(isOffline)") { await load() }
        .task(id: "\(teamId)|\(selectedDay.timeIntervalSince1970)|\(linkedCalendars.sorted().joined())") { loadDeviceEvents() }
        .sheet(isPresented: $showCreate) {
            TeamEventEditorView(client: client, teamId: teamId, planetCode: planetCode, meetup: nil, initialDay: selectedDay, existingEvents: events) {
                Task { await load() }
            }
        }
        .sheet(item: $selectedEvent) { event in
            TeamEventDetailView(client: client, teamId: teamId, planetCode: planetCode, meetup: event, occurrenceDay: selectedDay) {
                Task { await load() }
            }
        }
        .sheet(isPresented: $showDevicePicker, onDismiss: loadDeviceEvents) {
            DeviceCalendarPicker(scope: teamId)
        }
        .alert(LocalizedStringKey("calendar_ios_choose"), isPresented: $showPermissionAlert) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("calendar_google_settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        } message: {
            Text(LocalizedStringKey("calendar_ios_permission"))
        }
    }

    /// Android's "Link Google Calendar" row, here for the calendars on this iPhone (read only).
    private var deviceCalendarBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                Task {
                    if await device.requestAccess() { showDevicePicker = true } else { showPermissionAlert = true }
                }
            } label: {
                Label {
                    Text(LocalizedStringKey(linkedCalendars.isEmpty ? "calendar_ios_connect" : "calendar_ios_manage"))
                } icon: {
                    Image("ic_calendar_24").resizable().renderingMode(.template).frame(width: 20, height: 20)
                }
            }
            .font(.subheadline)
            Text(LocalizedStringKey(linkedCalendars.isEmpty ? "calendar_ios_hint"
                                    : (device.hasFullAccess ? "calendar_ios_linked" : "calendar_ios_permission")))
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func deviceEventRow(_ event: EKEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: event.calendar.cgColor)).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title ?? "").font(.headline)
                Text(event.isAllDay ? String(localized: "calendar_all_day")
                     : "\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline).foregroundColor(.secondary)
                Text(event.calendar.title).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(10)
        .background(Color.gray.opacity(0.04))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.2)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func loadDeviceEvents() {
        guard !teamId.isEmpty, !linkedCalendars.isEmpty,
              let end = Calendar.current.date(byAdding: .day, value: 1, to: selectedDay) else {
            deviceEvents = []
            return
        }
        deviceEvents = device.events(scope: teamId, from: selectedDay, to: end)
            .sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }
    }

    private func eventRow(_ event: TeamMeetup) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Color("button_primary")).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.headline)
                Text(event.timeText.isEmpty ? String(localized: "calendar_all_day") : event.timeText)
                    .font(.subheadline).foregroundColor(.secondary)
                if !event.location.isEmpty {
                    Text(event.location).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Color.gray.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func message(_ key: String, image: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: image).font(.largeTitle).foregroundColor(.gray)
            Text(LocalizedStringKey(key)).foregroundColor(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }

    @MainActor
    private func load() async {
        guard !teamId.isEmpty, !isOffline else { return }
        isLoading = true
        defer { isLoading = false }
        // Pull to refresh cancels its own task when this view redraws (isLoading changes),
        // which cancelled the request and emptied the list. A separate task keeps it alive.
        let client = client
        let teamId = teamId
        let result = await Task { try await client.events(teamId: teamId) }.result
        switch result {
        case .success(let loaded):
            events = loaded
            errorKey = nil
        case .failure(let error):
            // A cancelled load keeps the events already on screen, as Android does.
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            events = []
            errorKey = (error as? TeamCalendarError)?.messageKey ?? "calendar_load_error"
        }
    }
}

/// One event, with edit (creator) and delete (creator, administrator or team owner).
struct TeamEventDetailView: View {
    let client: TeamCalendarClient
    let teamId: String
    let planetCode: String
    let meetup: TeamMeetup
    /// The day picked in the calendar: "Add to iOS Calendar" exports that occurrence.
    var occurrenceDay: Date? = nil
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var permissions = TeamEventPermissions(canEdit: false, canDelete: false)
    @State private var exportEvent: EKEvent?
    @State private var showExportPermission = false
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var isDeleting = false
    @State private var errorKey: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(meetup.title).font(.title3.weight(.semibold))
                    MarkdownPreservingLineBreaksText(text: meetup.description, font: .body, color: .primary)
                }
                Section {
                    row("calendar_start_date", Text(meetup.startDay, style: .date))
                    if let end = meetup.endDay { row("calendar_end_date", Text(end, style: .date)) }
                    row("calendar_duration", Text(meetup.timeText.isEmpty ? String(localized: "calendar_all_day") : meetup.timeText))
                    if meetup.recurring == "daily" || meetup.recurring == "weekly" {
                        row("calendar_recurrence", Text(LocalizedStringKey("calendar_recurrence_\(meetup.recurring)")))
                    }
                    if !meetup.location.isEmpty { row("calendar_location", Text(meetup.location)) }
                    if !meetup.link.isEmpty, let url = URL(string: meetup.link) {
                        Link(meetup.link, destination: url)
                    }
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("close")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if isDeleting {
                        ProgressView()
                    } else {
                        Menu {
                            if permissions.canEdit {
                                Button { showEdit = true } label: {
                                    Label { Text(LocalizedStringKey("calendar_edit_event")) } icon: { Image("ic_dashboard_edit_24") }
                                }
                            }
                            Button { Task { await exportToDevice() } } label: {
                                Label { Text(LocalizedStringKey("calendar_ios_add_event")) } icon: { Image("ic_calendar_24") }
                            }
                            if permissions.canDelete {
                                Button(role: .destructive) { confirmDelete = true } label: {
                                    Label { Text(LocalizedStringKey("calendar_delete_event")) } icon: { Image("ic_dashboard_delete_24") }
                                }
                            }
                        } label: {
                            Image("ic_more_vert_24").resizable().renderingMode(.template).frame(width: 24, height: 24)
                        }
                        .accessibilityLabel(Text(LocalizedStringKey("calendar_event_actions")))
                    }
                }
            }
            .task { permissions = await client.permissions(for: meetup, teamId: teamId) }
            .sheet(item: Binding(
                get: { exportEvent.map(DeviceEventItem.init) },
                set: { if $0 == nil { exportEvent = nil } }
            )) { item in
                DeviceEventEditor(event: item.event, store: DeviceCalendarStore.shared.store) { exportEvent = nil }
                    .ignoresSafeArea()
            }
            .alert(LocalizedStringKey("calendar_ios_add_event"), isPresented: $showExportPermission) {
                Button(LocalizedStringKey("cancel"), role: .cancel) {}
                Button(LocalizedStringKey("calendar_google_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } message: {
                Text(LocalizedStringKey("calendar_ios_permission"))
            }
            .sheet(isPresented: $showEdit) {
                TeamEventEditorView(client: client, teamId: teamId, planetCode: planetCode, meetup: meetup, initialDay: meetup.startDay) {
                    onChanged()
                    dismiss()
                }
            }
            .alert(Text(LocalizedStringKey("calendar_delete_event")), isPresented: $confirmDelete) {
                Button(LocalizedStringKey("cancel"), role: .cancel) {}
                Button(LocalizedStringKey("teams_manage_delete"), role: .destructive) { Task { await delete() } }
            } message: {
                Text(String(format: NSLocalizedString("calendar_delete_confirm", comment: ""), meetup.title))
            }
        }
    }

    /// Opens the occurrence in iOS's event editor so the user picks the calendar and saves it.
    private func exportToDevice() async {
        let device = DeviceCalendarStore.shared
        guard await device.requestAccess() else { showExportPermission = true; return }
        let day = occurrenceDay.flatMap { meetup.occurs(on: $0) ? $0 : nil } ?? meetup.startDay
        exportEvent = meetup.deviceEvent(occurrence: Calendar.current.startOfDay(for: day), in: device.store)
    }

    private func row(_ key: String, _ value: Text) -> some View {
        HStack {
            Text(LocalizedStringKey(key)).foregroundColor(.secondary)
            Spacer()
            value
        }
    }

    @MainActor
    private func delete() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await client.delete(meetup, teamId: teamId)
            onChanged()
            dismiss()
        } catch TeamCalendarError.conflict {
            errorKey = "calendar_delete_conflict"
            onChanged()
        } catch TeamCalendarError.accessDenied {
            errorKey = "calendar_delete_denied"
        } catch {
            errorKey = "calendar_delete_error"
        }
    }
}

/// Creates (meetup nil) or edits an event with Planet's fields.
struct TeamEventEditorView: View {
    let client: TeamCalendarClient
    let teamId: String
    let planetCode: String
    let meetup: TeamMeetup?
    let initialDay: Date
    /// The calendar's events, to warn about overlaps on new events like Android.
    var existingEvents: [TeamMeetup] = []
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TeamEventDraft()
    @State private var overlapKey: String?
    @State private var pendingOverlapDraft: TeamEventDraft?
    @State private var hasEndDate = false
    @State private var hasStartTime = false
    @State private var hasEndTime = false
    @State private var isSaving = false
    @State private var errorKey: String?
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(LocalizedStringKey("resources_field_title"), text: $draft.title)
                    TextField(LocalizedStringKey("calendar_description_markdown"), text: $draft.description, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section {
                    DatePicker(LocalizedStringKey("calendar_start_date"), selection: $draft.startDate, displayedComponents: .date)
                    Toggle(LocalizedStringKey("calendar_end_date"), isOn: $hasEndDate)
                    if hasEndDate {
                        DatePicker(LocalizedStringKey("calendar_end_date"), selection: endDateBinding, in: draft.startDate..., displayedComponents: .date)
                    }
                    Toggle(LocalizedStringKey("calendar_start_time"), isOn: $hasStartTime)
                    if hasStartTime {
                        DatePicker(LocalizedStringKey("calendar_start_time"), selection: timeBinding(\.startTime), displayedComponents: .hourAndMinute)
                    }
                    Toggle(LocalizedStringKey("calendar_end_time"), isOn: $hasEndTime)
                    if hasEndTime {
                        DatePicker(LocalizedStringKey("calendar_end_time"), selection: timeBinding(\.endTime), displayedComponents: .hourAndMinute)
                    }
                }
                Section {
                    Picker(LocalizedStringKey("calendar_recurrence"), selection: $draft.recurring) {
                        Text(LocalizedStringKey("calendar_recurrence_none")).tag("none")
                        Text(LocalizedStringKey("calendar_recurrence_daily")).tag("daily")
                        Text(LocalizedStringKey("calendar_recurrence_weekly")).tag("weekly")
                    }
                    if draft.recurring != "none" {
                        Stepper(value: $draft.recurringNumber, in: 2...365) {
                            Text("\(String(localized: "calendar_repetitions")): \(draft.recurringNumber)")
                        }
                    }
                    if draft.recurring == "weekly" {
                        HStack {
                            ForEach(1...7, id: \.self) { day in
                                let symbol = Calendar.current.veryShortWeekdaySymbols[day - 1]
                                Button {
                                    if draft.weekdays.contains(day) { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                                } label: {
                                    Text(symbol)
                                        .frame(width: 32, height: 32)
                                        .background(draft.weekdays.contains(day) ? Color("button_primary") : Color.gray.opacity(0.15))
                                        .foregroundColor(draft.weekdays.contains(day) ? .white : .primary)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section {
                    Picker(LocalizedStringKey("calendar_category"), selection: $draft.category) {
                        ForEach(meetupCategories.indices, id: \.self) { index in
                            Text(LocalizedStringKey(meetupCategories[index].key)).tag(meetupCategories[index].value)
                        }
                    }
                    TextField(LocalizedStringKey("calendar_location"), text: $draft.location)
                    TextField(LocalizedStringKey("calendar_link"), text: $draft.link)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey(meetup == nil ? "calendar_create_event" : "calendar_edit_event"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else {
                        Button(LocalizedStringKey("teams_edit_action")) { Task { await save() } }
                    }
                }
            }
            .interactiveDismissDisabled(isSaving)
            .alert(LocalizedStringKey("calendar_create_event"), isPresented: Binding(
                get: { overlapKey != nil }, set: { if !$0 { overlapKey = nil } }
            )) {
                Button(LocalizedStringKey("cancel"), role: .cancel) { pendingOverlapDraft = nil }
                Button(LocalizedStringKey("calendar_add_anyway")) {
                    if let pending = pendingOverlapDraft { Task { await persist(pending, allowOverlaps: true) } }
                }
            } message: {
                Text(LocalizedStringKey(overlapKey ?? ""))
            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            if let meetup {
                draft = TeamEventDraft(meetup: meetup)
            } else {
                draft.startDate = max(initialDay, Calendar.current.startOfDay(for: Date()))
            }
            hasEndDate = draft.endDate != nil
            hasStartTime = draft.startTime != nil
            hasEndTime = draft.endTime != nil
        }
    }

    private var endDateBinding: Binding<Date> {
        Binding(get: { max(draft.endDate ?? draft.startDate, draft.startDate) }, set: { draft.endDate = $0 })
    }

    private func timeBinding(_ keyPath: WritableKeyPath<TeamEventDraft, Date?>) -> Binding<Date> {
        Binding(
            get: { draft[keyPath: keyPath] ?? Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: draft.startDate) ?? Date() },
            set: { draft[keyPath: keyPath] = $0 }
        )
    }

    @MainActor
    private func save() async {
        var final = draft
        if !hasEndDate { final.endDate = nil } else if final.endDate == nil { final.endDate = final.startDate }
        if !hasStartTime { final.startTime = nil } else if final.startTime == nil {
            final.startTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: final.startDate)
        }
        if !hasEndTime { final.endTime = nil } else if final.endTime == nil {
            final.endTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: final.startDate)
        }
        await persist(final, allowOverlaps: false)
    }

    @MainActor
    private func persist(_ final: TeamEventDraft, allowOverlaps: Bool) async {
        isSaving = true
        errorKey = nil
        defer { isSaving = false }
        do {
            if let meetup {
                try await client.update(meetup, teamId: teamId, draft: final)
            } else {
                if !allowOverlaps {
                    var document = try final.json(isNew: true)
                    document["_id"] = "new-event"
                    if let candidate = TeamMeetup(document: document) {
                        do {
                            try validateCalendarOverlap(candidate: candidate, existing: existingEvents, scope: teamId)
                        } catch let overlap as CalendarOverlap {
                            if overlap == .checkFailed {
                                errorKey = overlap.messageKey
                            } else {
                                pendingOverlapDraft = final
                                overlapKey = overlap.messageKey
                            }
                            return
                        }
                    }
                }
                try await client.create(teamId: teamId, planetCode: planetCode, draft: final)
            }
            onSaved()
            dismiss()
        } catch let error as TeamEventValidationError {
            errorKey = error.key
        } catch TeamCalendarError.conflict {
            errorKey = "calendar_edit_conflict"
        } catch TeamCalendarError.accessDenied {
            errorKey = meetup == nil ? "calendar_create_error" : "calendar_edit_denied"
        } catch {
            errorKey = meetup == nil ? "calendar_create_error" : "teams_error_generic"
        }
    }
}

/// Month calendar that marks the days with events with a dot under the number, as Android does.
/// SwiftUI's graphical DatePicker can't mark days, so this wraps UICalendarView.
struct EventMarkedCalendar: UIViewRepresentable {
    @Binding var selectedDay: Date
    let events: [TeamMeetup]
    let tint: UIColor

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Calendar.current
        view.locale = Locale.current
        view.tintColor = tint
        view.delegate = context.coordinator
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        selection.selectedDate = Self.components(selectedDay)
        view.selectionBehavior = selection
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        context.coordinator.eventKeys = Self.keys(events)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        let keys = Self.keys(events)
        if keys != coordinator.eventKeys {
            coordinator.eventKeys = keys
            view.reloadDecorations(forDateComponents: Self.visibleDays(of: view), animated: true)
        }
        if let selection = view.selectionBehavior as? UICalendarSelectionSingleDate {
            let current = selection.selectedDate.flatMap { Calendar.current.date(from: $0) }
            if current.map({ !Calendar.current.isDate($0, inSameDayAs: selectedDay) }) ?? true {
                selection.setSelected(Self.components(selectedDay), animated: false)
            }
        }
    }

    private static func components(_ date: Date) -> DateComponents {
        Calendar.current.dateComponents([.year, .month, .day], from: date)
    }

    private static func keys(_ events: [TeamMeetup]) -> [String] {
        events.map { "\($0.id)|\($0.revision)" }.sorted()
    }

    /// The days of the month on screen, plus a week on each side for the leading and trailing days.
    private static func visibleDays(of view: UICalendarView) -> [DateComponents] {
        let calendar = Calendar.current
        var month = view.visibleDateComponents
        month.day = 1
        guard let first = calendar.date(from: month),
              let start = calendar.date(byAdding: .day, value: -7, to: first) else { return [] }
        return (0..<45).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map(components)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: EventMarkedCalendar
        var eventKeys: [String] = []

        init(_ parent: EventMarkedCalendar) { self.parent = parent }

        func calendarView(_ calendarView: UICalendarView, decorationFor dateComponents: DateComponents) -> UICalendarView.Decoration? {
            var parts = dateComponents
            parts.calendar = nil
            guard let day = Calendar.current.date(from: parts),
                  parent.events.contains(where: { $0.occurs(on: day) }) else { return nil }
            return .default(color: parent.tint, size: .medium)
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard var parts = dateComponents else { return }
            parts.calendar = nil
            guard let day = Calendar.current.date(from: parts) else { return }
            parent.selectedDay = Calendar.current.startOfDay(for: day)
        }
    }
}
