import SwiftUI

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
                        DatePicker(LocalizedStringKey("calendar_choose_date"), selection: $selectedDay, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(Color("button_primary"))
                        HStack {
                            Text(LocalizedStringKey("calendar_events")).font(.headline)
                            Spacer()
                            if isLoading { ProgressView() }
                            Button { showCreate = true } label: { Image(systemName: "plus.circle").font(.title2) }
                                .disabled(isOffline)
                                .accessibilityLabel(Text(LocalizedStringKey("calendar_create_event")))
                        }
                        if let errorKey {
                            Text(LocalizedStringKey(errorKey)).foregroundColor(.secondary)
                        } else if dayEvents.isEmpty && !isLoading {
                            Text(LocalizedStringKey("calendar_no_events")).foregroundColor(.secondary)
                        }
                        ForEach(dayEvents) { event in
                            Button { selectedEvent = event } label: { eventRow(event) }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .refreshable { await load() }
            }
        }
        .task(id: "\(teamId)|\(isOffline)") { await load() }
        .sheet(isPresented: $showCreate) {
            TeamEventEditorView(client: client, teamId: teamId, planetCode: planetCode, meetup: nil, initialDay: selectedDay) {
                Task { await load() }
            }
        }
        .sheet(item: $selectedEvent) { event in
            TeamEventDetailView(client: client, teamId: teamId, planetCode: planetCode, meetup: event) {
                Task { await load() }
            }
        }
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
        do {
            events = try await client.events(teamId: teamId)
            errorKey = nil
        } catch let error as TeamCalendarError {
            events = []
            errorKey = error.messageKey
        } catch {
            events = []
            errorKey = "calendar_load_error"
        }
    }
}

/// One event, with edit (creator) and delete (creator, administrator or team owner).
struct TeamEventDetailView: View {
    let client: TeamCalendarClient
    let teamId: String
    let planetCode: String
    let meetup: TeamMeetup
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var permissions = TeamEventPermissions(canEdit: false, canDelete: false)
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
                    } else if permissions.canEdit || permissions.canDelete {
                        Menu {
                            if permissions.canEdit {
                                Button { showEdit = true } label: { Label(LocalizedStringKey("calendar_edit_event"), systemImage: "pencil") }
                            }
                            if permissions.canDelete {
                                Button(role: .destructive) { confirmDelete = true } label: {
                                    Label(LocalizedStringKey("calendar_delete_event"), systemImage: "trash")
                                }
                            }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel(Text(LocalizedStringKey("calendar_event_actions")))
                    }
                }
            }
            .task { permissions = await client.permissions(for: meetup, teamId: teamId) }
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
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TeamEventDraft()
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
        isSaving = true
        errorKey = nil
        defer { isSaving = false }
        do {
            if let meetup {
                try await client.update(meetup, teamId: teamId, draft: final)
            } else {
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
