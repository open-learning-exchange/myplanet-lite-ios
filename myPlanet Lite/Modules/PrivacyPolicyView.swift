import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(LocalizedStringKey("privacy_title"))
                        .font(.title2)
                        .fontWeight(.bold)

                    policySection(title: "privacy_intro_title", body: "privacy_intro_body")
                    policySection(title: "privacy_definitions_title", body: "privacy_definitions_body")
                    policySection(title: "privacy_collect_title", body: "privacy_collect_body")
                    policySection(title: "privacy_use_title", body: "privacy_use_body")
                    policySection(title: "privacy_retention_title", body: "privacy_retention_body")
                    policySection(title: "privacy_transfer_title", body: "privacy_transfer_body")
                    policySection(title: "privacy_disclosure_title", body: "privacy_disclosure_body")
                    policySection(title: "privacy_security_title", body: "privacy_security_body")
                    policySection(title: "privacy_children_title", body: "privacy_children_body")
                    policySection(title: "privacy_links_title", body: "privacy_links_body")
                    policySection(title: "privacy_updates_title", body: "privacy_updates_body")
                    policySection(title: "privacy_contact_title", body: "privacy_contact_body")
                }
                .padding(24)
            }
            .navigationTitle(LocalizedStringKey("privacy_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("OK") {
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func policySection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(LocalizedStringKey(title))
                .font(.headline)
                .fontWeight(.bold)
            Text(LocalizedStringKey(body))
                .font(.body)
        }
    }
}
