import SwiftUI

/// Android's enterprise tasks: all or my tasks, search, complete or reopen, edit and archive.
struct EnterpriseTasksView: View {
    let client: EnterprisesClient
    let enterpriseId: String
    let isOffline: Bool
    @State private var snapshot: EnterpriseTasksSnapshot?
    @State private var errorKey: String?
    @State private var isLoading = false
    @State private var onlyMine = false
    @State private var searchText = ""
    @State private var editing: EnterpriseTaskEditTarget?
    @State private var pendingArchive: EnterpriseTask?
    @State private var pendingComplete: EnterpriseTask?
    @State private var alertKey: String?

    private var visibleTasks: [EnterpriseTask] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (snapshot?.tasks ?? []).filter { task in
            (!onlyMine || task.assignees.contains { $0.userId == client.userId })
                && (query.isEmpty || task.title.localizedCaseInsensitiveContains(query)
                    || task.description.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(LocalizedStringKey("dashboard_enterprise_tasks_title")).font(.title2.weight(.semibold))
                Picker("", selection: $onlyMine) {
                    Text(LocalizedStringKey("dashboard_enterprise_tasks_all")).tag(false)
                    Text(LocalizedStringKey("dashboard_enterprise_tasks_mine")).tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Image("ic_search_24").resizable().renderingMode(.template).frame(width: 20, height: 20).foregroundColor(.gray)
                    TextField(LocalizedStringKey("dashboard_enterprise_tasks_search_hint"), text: $searchText)
                }
                .padding(10)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.5)))
                content
            }
            .padding(.horizontal, 24)

            if snapshot?.canManage == true && !isOffline {
                Button { editing = EnterpriseTaskEditTarget(task: nil) } label: {
                    Image("ic_add_24").resizable().renderingMode(.template)
                        .frame(width: 24, height: 24).foregroundColor(.white)
                        .frame(width: 56, height: 56).background(Circle().fill(Color("button_primary")))
                        .shadow(radius: 3)
                }
                .padding(24)
                .accessibilityLabel(Text(LocalizedStringKey("dashboard_enterprise_tasks_add")))
            }
        }
        .task(id: "\(enterpriseId)|\(isOffline)") { await load() }
        .sheet(item: $editing) { target in
            if let snapshot {
                EnterpriseTaskEditor(client: client, enterprise: snapshot.enterprise, task: target.task) {
                    Task { await load() }
                }
            }
        }
        .alert(LocalizedStringKey("dashboard_enterprise_tasks_archive_confirmation"), isPresented: Binding(
            get: { pendingArchive != nil }, set: { if !$0 { pendingArchive = nil } }
        )) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("dashboard_enterprise_tasks_archive"), role: .destructive) {
                if let task = pendingArchive { Task { await run { try await client.archiveTask(task) } } }
            }
        }
        .alert(LocalizedStringKey("dashboard_enterprise_tasks_mark_complete"), isPresented: Binding(
            get: { pendingComplete != nil }, set: { if !$0 { pendingComplete = nil } }
        )) {
            Button(LocalizedStringKey("cancel"), role: .cancel) {}
            Button(LocalizedStringKey("dashboard_enterprise_tasks_mark_complete")) {
                if let task = pendingComplete { Task { await run { try await client.setCompleted(task, completed: true) } } }
            }
        } message: {
            Text(LocalizedStringKey("dashboard_enterprise_tasks_complete_confirmation"))
        }
        .alert(LocalizedStringKey(alertKey == "dashboard_enterprise_tasks_pending_checklist"
                                  ? "dashboard_enterprise_tasks_cannot_complete" : "dashboard_enterprise_tasks_title"),
               isPresented: Binding(get: { alertKey != nil }, set: { if !$0 { alertKey = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(alertKey ?? ""))
        }
    }

    @ViewBuilder private var content: some View {
        if enterpriseId.isEmpty {
            message("dashboard_enterprise_tasks_select_hint")
        } else if isLoading && snapshot == nil {
            Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
        } else if let errorKey, snapshot == nil {
            message(errorKey)
        } else if snapshot?.tasks.isEmpty == true {
            message("dashboard_enterprise_tasks_empty")
        } else if visibleTasks.isEmpty {
            message("dashboard_enterprise_tasks_search_empty")
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(visibleTasks) { row($0) }
                }
                .padding(.bottom, 80)
            }
            .refreshable { await load() }
        }
    }

    private func message(_ key: String) -> some View {
        VStack { Spacer(); Text(LocalizedStringKey(key)).foregroundColor(.gray).multilineTextAlignment(.center); Spacer() }
            .frame(maxWidth: .infinity)
    }

    private func row(_ task: EnterpriseTask) -> some View {
        let canManage = snapshot?.canManage == true && !isOffline
        return HStack(alignment: .top, spacing: 12) {
            Button {
                if task.completed {
                    Task { await run { try await client.setCompleted(task, completed: false) } }
                } else if task.hasPendingChecklist {
                    alertKey = "dashboard_enterprise_tasks_pending_checklist"
                } else {
                    pendingComplete = task
                }
            } label: {
                Image(task.completed ? "ic_enterprise_task_completed_24" : "ic_enterprise_task_pending_24")
                    .resizable().renderingMode(.template).frame(width: 26, height: 26)
                    .foregroundColor(task.completed ? Color("button_primary") : .gray)
            }
            .buttonStyle(.plain)
            .disabled(!canManage)
            .accessibilityLabel(Text(LocalizedStringKey("dashboard_enterprise_tasks_complete")))

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title).font(.headline).strikethrough(task.completed).foregroundColor(.black)
                if !task.description.isEmpty {
                    Text(task.description).font(.subheadline).foregroundColor(.gray).lineLimit(3)
                }
                Text(String(format: String(localized: "dashboard_enterprise_tasks_deadline_format"), Self.dateText(task.deadline)))
                    .font(.caption).foregroundColor(.gray)
                Text(task.assignees.isEmpty
                     ? String(localized: "dashboard_enterprise_tasks_unassigned")
                     : String(format: String(localized: "dashboard_enterprise_tasks_assignee_format"),
                              task.assignees.map(\.displayName).joined(separator: ", ")))
                    .font(.caption).foregroundColor(.gray)
            }
            Spacer()
            if canManage {
                Menu {
                    Button { editing = EnterpriseTaskEditTarget(task: task) } label: {
                        Label { Text(LocalizedStringKey("dashboard_enterprise_tasks_edit")) } icon: { Image("ic_dashboard_edit_24") }
                    }
                    Button(role: .destructive) { pendingArchive = task } label: {
                        Label { Text(LocalizedStringKey("dashboard_enterprise_tasks_archive")) } icon: { Image("ic_dashboard_delete_24") }
                    }
                } label: {
                    Image("ic_more_vert_24").resizable().renderingMode(.template)
                        .frame(width: 24, height: 24).foregroundColor(.gray)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 1, green: 0.97, blue: 0.85)))
    }

    static func dateText(_ millis: Int64) -> String {
        guard millis > 0 else { return "-" }
        return Date(timeIntervalSince1970: TimeInterval(millis) / 1000).formatted(date: .abbreviated, time: .omitted)
    }

    private func run(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch EnterpriseError.conflict {
            alertKey = "dashboard_enterprise_tasks_conflict"
        } catch {
            alertKey = "dashboard_enterprise_tasks_save_error"
        }
        await load()
    }

    private func load() async {
        guard !enterpriseId.isEmpty, !isOffline else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            snapshot = try await client.tasks(enterpriseId: enterpriseId)
            errorKey = nil
        } catch EnterpriseError.accessDenied {
            snapshot = nil
            errorKey = "dashboard_enterprise_tasks_access_denied"
        } catch {
            snapshot = nil
            errorKey = "dashboard_enterprise_tasks_error_loading"
        }
    }
}

struct EnterpriseTaskEditTarget: Identifiable {
    let task: EnterpriseTask?
    var id: String { task?.id ?? "new" }
}

/// Creates or edits a task: title, Markdown description with a checklist button, deadline and
/// assignees chosen from the enterprise members.
struct EnterpriseTaskEditor: View {
    let client: EnterprisesClient
    let enterprise: EnterpriseSummary
    let task: EnterpriseTask?
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var description = ""
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var members: [EnterpriseMember] = []
    @State private var assigned: Set<String> = []
    @State private var isSaving = false
    @State private var errorKey: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(LocalizedStringKey("dashboard_enterprise_tasks_field_title"), text: $title)
                    TextField(LocalizedStringKey("dashboard_enterprise_tasks_field_description"), text: $description, axis: .vertical)
                        .lineLimit(4...12)
                    HStack(spacing: 18) {
                        markdownButton("ic_format_bold_24", "**", "**")
                        markdownButton("ic_format_italic_24", "_", "_")
                        markdownButton("ic_format_heading_24", "\n## ", "")
                        markdownButton("ic_format_list_bulleted_24", "\n- ", "")
                        markdownButton("ic_format_list_numbered_24", "\n1. ", "")
                        markdownButton("ic_format_quote_24", "\n> ", "")
                        Button { description += "\n- [ ] " } label: {
                            Image(systemName: "checklist").frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                    }
                    DatePicker(LocalizedStringKey("calendar_choose_date"), selection: $deadline, displayedComponents: .date)
                }
                Section(LocalizedStringKey("dashboard_enterprise_tasks_assignees")) {
                    ForEach(members) { member in
                        Button {
                            if assigned.contains(member.id) { assigned.remove(member.id) } else { assigned.insert(member.id) }
                        } label: {
                            HStack {
                                Text(member.displayName).foregroundColor(.primary)
                                Spacer()
                                if assigned.contains(member.id) { Image(systemName: "checkmark").foregroundColor(Color("button_primary")) }
                            }
                        }
                    }
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey(task == nil ? "dashboard_enterprise_tasks_add" : "dashboard_enterprise_tasks_edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else {
                        Button(LocalizedStringKey("dashboard_enterprise_tasks_save")) { Task { await save() } }
                    }
                }
            }
        }
        .task {
            if let task, title.isEmpty {
                title = task.title
                description = task.description
                if task.deadline > 0 { deadline = Date(timeIntervalSince1970: TimeInterval(task.deadline) / 1000) }
                assigned = Set(task.assignees.map(\.id))
            }
            members = (try? await client.members(enterpriseId: enterprise.id)) ?? []
            // Keep assignees who are no longer members, so editing does not drop them silently.
            for person in task?.assignees ?? [] where !members.contains(where: { $0.id == person.id }) {
                members.append(person)
            }
        }
    }

    private func markdownButton(_ icon: String, _ prefix: String, _ suffix: String) -> some View {
        Button { description += prefix + suffix } label: {
            Image(icon).resizable().renderingMode(.template).frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
    }

    private func save() async {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorKey = "dashboard_enterprise_tasks_title_required"
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await client.saveTask(
                enterprise: enterprise, title: title, description: description,
                deadline: Int64(deadline.timeIntervalSince1970 * 1000),
                assignees: members.filter { assigned.contains($0.id) }, original: task
            )
            onSaved()
            dismiss()
        } catch EnterpriseError.conflict {
            errorKey = "dashboard_enterprise_tasks_conflict"
        } catch {
            errorKey = "dashboard_enterprise_tasks_save_error"
        }
    }
}
