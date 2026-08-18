import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct AddServerView: View {
    private static let excludedRegionCodes: Set<String> = ["CN", "IL", "PS", "EZ", "QO"]
    private static let regionIdentifiers = Locale.Region.isoRegions.map { $0.identifier }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var selectedFlag = "🇬🇹"
    @State private var serverName = ""
    @State private var serverHost = ""
    @State private var showServerHostError = false
    let onAdd: (CustomServer) -> Void
    private var flagOptions: [FlagOption] {
        var options: [FlagOption] = []
        for code in AddServerView.regionIdentifiers {
            if AddServerView.excludedRegionCodes.contains(code) {
                continue
            }
            if !AddServerView.isAlpha2RegionCode(code) {
                continue
            }
            guard let name = locale.localizedString(forRegionCode: code) else {
                continue
            }
            options.append(
                FlagOption(
                    code: code,
                    name: name,
                    emoji: AddServerView.flagEmoji(for: code)
                )
            )
        }
        return options.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("select_flag")) {
                    Picker("select_flag", selection: $selectedFlag) {
                        ForEach(flagOptions) { option in
                            Text(option.emoji + " " + option.name)
                                .tag(option.emoji)
                        }
                    }
                }

                Section(header: Text("server_name")) {
                    TextField("server_name", text: $serverName)
                        .textInputAutocapitalization(.words)
                }

                Section(header: Text("server_host")) {
                    TextField("server_host", text: $serverHost)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if showServerHostError {
                        Text(LocalizedStringKey("server_host_error"))
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("add_server_title")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("add_to_list") {
                        let trimmedHost = serverHost.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedName = serverName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !isValidServerHost(trimmedHost) {
                            showServerHostError = true
                            return
                        }

                        showServerHostError = false
                        let newServer = CustomServer(
                            flag: selectedFlag,
                            name: trimmedName,
                            host: trimmedHost
                        )
                        onAdd(newServer)
                        dismiss()
                    }
                    .disabled(serverName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || serverHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private static func isAlpha2RegionCode(_ code: String) -> Bool {
        code.range(of: "^[A-Z]{2}$", options: .regularExpression) != nil
    }

    static func flagEmoji(for regionCode: String) -> String {
        let base: UInt32 = 127397
        return regionCode
            .uppercased()
            .unicodeScalars
            .compactMap { UnicodeScalar(base + $0.value) }
            .map { String($0) }
            .joined()
    }

    private func isValidServerHost(_ host: String) -> Bool {
        if host.hasPrefix("http://") || host.hasPrefix("https://") {
            return true
        }

        let ipPattern = #"^\d{1,3}(\.\d{1,3}){3}(:\d{1,5})?$"#
        if host.range(of: ipPattern, options: .regularExpression) != nil {
            return true
        }

        return false
    }
}
