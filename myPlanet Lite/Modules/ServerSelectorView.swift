import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

struct ServerSelectorView: View {
    @Binding var selectedServerHost: String
    let customServers: [CustomServer]
    let onAddServerTap: () -> Void
    let onClearServersTap: () -> Void
    @State private var lastSelectedHost: String
    @State private var showClearServersConfirmation = false

    init(
        selectedServerHost: Binding<String>,
        customServers: [CustomServer],
        onAddServerTap: @escaping () -> Void,
        onClearServersTap: @escaping () -> Void
    ) {
        _selectedServerHost = selectedServerHost
        self.customServers = customServers
        self.onAddServerTap = onAddServerTap
        self.onClearServersTap = onClearServersTap
        _lastSelectedHost = State(initialValue: selectedServerHost.wrappedValue)
    }

    var body: some View {
        let combinedServers = ServerOption.defaultServers
            + customServers.map { ServerOption(host: $0.host, displayName: $0.name, flag: $0.flag) }
            + [ServerOption(host: ServerOption.clearServersHost, displayName: "clear_servers", flag: nil)]
            + [ServerOption(host: ServerOption.addServerHost, displayName: "add_server", flag: nil)]

        Picker(
            selection: $selectedServerHost,
            label: serverLabel(for: selectedServerHost)
        ) {
            ForEach(combinedServers) { server in
                serverRow(for: server)
                .tag(server.host)
            }
        }
        .pickerStyle(.menu)
        .tint(.black)
        .environment(\.colorScheme, .light)
        .onChange(of: selectedServerHost) { _, newValue in
            if newValue == ServerOption.clearServersHost {
                selectedServerHost = lastSelectedHost
                showClearServersConfirmation = true
            } else if newValue == ServerOption.addServerHost {
                selectedServerHost = lastSelectedHost
                onAddServerTap()
            } else {
                lastSelectedHost = newValue
            }
        }
        .alert("clear_servers_title", isPresented: $showClearServersConfirmation) {
            Button("cancel", role: .cancel) {}
            Button("clear_servers_confirm", role: .destructive) {
                onClearServersTap()
            }
        } message: {
            Text("clear_servers_message")
        }
    }

    @ViewBuilder
    private func serverLabel(for host: String) -> some View {
        let combinedServers = ServerOption.defaultServers
            + customServers.map { ServerOption(host: $0.host, displayName: $0.name, flag: $0.flag) }
            + [ServerOption(host: ServerOption.clearServersHost, displayName: "clear_servers", flag: nil)]
            + [ServerOption(host: ServerOption.addServerHost, displayName: "add_server", flag: nil)]
        if let server = combinedServers.first(where: { $0.host == host }) {
            serverRow(for: server)
        } else {
            Text("Select")
                .foregroundColor(.black)
        }
    }

    @ViewBuilder
    private func serverRow(for server: ServerOption) -> some View {
        if let flag = server.flag {
            Text(flag + " - " + server.displayName)
                .foregroundStyle(.black)
        } else {
            Text(LocalizedStringKey(server.displayName))
                .foregroundStyle(.black)
        }
    }
}
