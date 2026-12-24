import SwiftUI

struct ResourceFilterBar: View {
    @Binding var isShelfOnly: Bool
    @Binding var subject: String?
    @Binding var level: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { isShelfOnly.toggle() } label: {
                    capsule(isActive: isShelfOnly) {
                        Image(systemName: isShelfOnly ? "bookmark.fill" : "bookmark")
                        Text(LocalizedStringKey("resources_my_library"))
                    }
                }
                .accessibilityAddTraits(isShelfOnly ? .isSelected : [])
                menu(
                    selection: $subject, values: ResourceCatalog.subjects, labelKey: "resources_filter_subject_label",
                    allKey: "resources_filter_subject_all", key: ResourceCatalog.subjectKey
                )
                menu(
                    selection: $level, values: ResourceCatalog.levels, labelKey: "resources_filter_level_label",
                    allKey: "resources_filter_level_all", key: ResourceCatalog.levelKey
                )
            }
        }
    }

    private func menu(selection: Binding<String?>, values: [String], labelKey: String, allKey: String,
                      key: @escaping (String) -> String) -> some View {
        Menu {
            Picker(LocalizedStringKey(labelKey), selection: selection) {
                Text(LocalizedStringKey(allKey)).tag(String?.none)
                ForEach(values, id: \.self) { Text(LocalizedStringKey(key($0))).tag(String?.some($0)) }
            }
        } label: {
            capsule(isActive: selection.wrappedValue != nil) {
                Text(LocalizedStringKey(selection.wrappedValue.map(key) ?? labelKey))
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .accessibilityLabel(Text(LocalizedStringKey(labelKey)))
        .accessibilityValue(Text(LocalizedStringKey(selection.wrappedValue.map(key) ?? allKey)))
    }

    private func capsule<Content: View>(isActive: Bool, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6, content: content)
            .font(.subheadline)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundColor(isActive ? .white : .primary)
            .background(isActive ? Color("button_primary") : Color.gray.opacity(0.12))
            .clipShape(Capsule())
    }
}
