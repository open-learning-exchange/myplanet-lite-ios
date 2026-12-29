import SwiftUI

struct ResourceRatingView: View {
    let titleKey: String
    let itemTitle: String
    let current: ResourceRating?
    let onSubmit: (Int, String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var rate: Int
    @State private var comment: String
    @State private var isSaving = false
    @State private var hasFailed = false

    init(
        titleKey: String, itemTitle: String, current: ResourceRating?,
        onSubmit: @escaping (Int, String) async -> Bool
    ) {
        self.titleKey = titleKey
        self.itemTitle = itemTitle
        self.current = current
        self.onSubmit = onSubmit
        _rate = State(initialValue: current?.ownRate ?? 0)
        _comment = State(initialValue: current?.ownComment ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(itemTitle).font(.headline)
                    HStack(spacing: 8) {
                        ForEach(1...5, id: \.self) { value in
                            Button { rate = value } label: {
                                Image(systemName: value <= rate ? "star.fill" : "star")
                                    .font(.title).foregroundColor(Color("button_primary"))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(verbatim: "\(value)"))
                            .accessibilityAddTraits(value == rate ? .isSelected : [])
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                Section {
                    TextField(LocalizedStringKey("resources_rate_comment"), text: $comment, axis: .vertical).lineLimit(2...5)
                }
                if hasFailed {
                    Text(LocalizedStringKey("resources_rate_error")).foregroundColor(.red)
                }
            }
            .navigationTitle(Text(LocalizedStringKey(titleKey)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("cancel")) { dismiss() }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(LocalizedStringKey("resources_rate_submit"), action: submit).disabled(rate == 0)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(isSaving)
    }

    private func submit() {
        isSaving = true
        hasFailed = false
        Task {
            let isSaved = await onSubmit(rate, comment.trimmingCharacters(in: .whitespacesAndNewlines))
            isSaving = false
            if isSaved { dismiss() } else { hasFailed = true }
        }
    }
}
