import SwiftUI

/// The feedback form; `screen` becomes the feedback's `url`, as on Android.
struct FeedbackView: View {
    let writer: PlanetDocumentWriter
    let screen: String
    let planetCode: String
    let parentCode: String
    @Environment(\.dismiss) private var dismiss
    @State private var type = "question"
    @State private var urgent = false
    @State private var message = ""
    @State private var isSending = false
    @State private var errorKey: String?
    @State private var sent = false

    var body: some View {
        NavigationStack {
            Form {
                Section(LocalizedStringKey("feedback_type_label")) {
                    Picker(LocalizedStringKey("feedback_type_label"), selection: $type) {
                        ForEach(FeedbackClient.types, id: \.self) { Text(LocalizedStringKey("feedback_type_\($0)")).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle(LocalizedStringKey("feedback_urgent_label"), isOn: $urgent)
                }
                Section {
                    TextField(LocalizedStringKey("feedback_message_hint"), text: $message, axis: .vertical)
                        .lineLimit(4...10)
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey("feedback_dialog_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(LocalizedStringKey("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending { ProgressView() } else {
                        Button(LocalizedStringKey("feedback_send")) { Task { await send() } }
                    }
                }
            }
            .alert(Text(LocalizedStringKey("feedback_sent")), isPresented: $sent) {
                Button(LocalizedStringKey("close")) { dismiss() }
            }
        }
    }

    @MainActor
    private func send() async {
        guard !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorKey = "feedback_message_required"; return
        }
        isSending = true; errorKey = nil
        defer { isSending = false }
        do {
            try await FeedbackClient.submit(
                writer: writer, type: type, urgent: urgent, message: message,
                screen: screen, planetCode: planetCode, parentCode: parentCode
            )
            sent = true
        } catch {
            errorKey = "feedback_send_failed"
        }
    }
}
