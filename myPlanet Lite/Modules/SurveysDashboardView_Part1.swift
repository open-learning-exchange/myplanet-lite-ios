import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension SurveysDashboardView {
    var items: [SurveyItem] {
        if isOffline {
            if selectedTab == .pending {
                return pendingDrafts.map(pendingSurveyItem(from:))
            }
            return allItems.filter { $0.isDownloaded }
        }
        if selectedTab == .pending {
            return pendingDrafts.map(pendingSurveyItem(from:))
        }
        return allItems.filter { $0.tab == selectedTab }
    }
    var visibleTabs: [SurveyTab] {
        isOffline ? [.team, .pending] : SurveyTab.allCases
    }
    func pendingSurveyItem(from draft: SurveyResponseDraft) -> SurveyItem {
        SurveyItem(
            id: draft.id,
            tab: .pending,
            survey: draft.survey,
            submissionSurvey: draft.submissionSurvey,
            isDownloaded: true,
            sourceServerHost: draft.serverHost,
            title: draft.survey.name.isEmpty ? "Sin titulo" : draft.survey.name,
            description: draft.survey.description?.trimmingCharacters(in: .whitespacesAndNewlines),
            metadata: draft.savedAt.formatted(date: .abbreviated, time: .shortened),
            status: .open
        )
    }
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Encuestas del equipo")
                    .font(.title2.weight(.semibold))
                    .foregroundColor(.black)

                Text("Explora las encuestas de tu equipo o las importadas de la comunidad.")
                    .font(.subheadline)
                    .foregroundColor(.gray)

                if selectedTeamId.isEmpty {
                    emptyState(message: "Selecciona un equipo por defecto para consultar encuestas.")
                } else {
                    Text(selectedTeamName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(Color("greenOleLogo"))

                    Picker("Surveys Source", selection: $selectedTab) {
                        ForEach(visibleTabs) { tab in
                            Text(isOffline && tab == .team ? "Descargadas" : tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if isLoading {
                        Spacer()
                        ProgressView()
                            .frame(maxWidth: .infinity)
                        Spacer()
                    } else if let errorMessage {
                        emptyState(message: errorMessage)
                    } else if items.isEmpty {
                        emptyState(message: "No hay encuestas disponibles en esta sección.")
                    } else {
                        ScrollView {
                            let currentItems = items

                            LazyVStack(alignment: .leading, spacing: 12) {
                                ForEach(currentItems) { item in
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(alignment: .top, spacing: 16) {
                                            Image(surveyIconName(for: item))
                                                .renderingMode(.template)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(width: 20, height: 20)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(item.title)
                                                    .font(.headline)
                                                    .foregroundColor(.black)
                                                if let description = item.description, !description.isEmpty {
                                                    MarkdownPreservingLineBreaksText(
                                                        text: description,
                                                        font: .subheadline,
                                                        color: .gray
                                                    )
                                                }
                                                Text(item.metadata)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(.gray)
                                            }

                                            Spacer(minLength: 0)
                                        }

                                        if !isOffline && selectedTab != .pending {
                                            HStack {
                                                Spacer()
                                                Button {
                                                    if item.isDownloaded {
                                                        deleteDownloadedSurvey(item)
                                                    } else {
                                                        downloadSurvey(item)
                                                    }
                                                } label: {
                                                    Image(systemName: item.isDownloaded ? "trash" : "arrow.down.to.line")
                                                        .font(.system(size: 14, weight: .semibold))
                                                        .foregroundColor(Color("button_primary"))
                                                        .frame(width: 52, height: 32)
                                                        .overlay(
                                                            Capsule()
                                                                .stroke(Color.gray.opacity(0.8), lineWidth: 1)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                    .padding()
                                    .background(Color.white)
                                    .cornerRadius(12)
                                    .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                                    )
                                    .onTapGesture {
                                        if selectedTab == .pending,
                                           let draft = pendingDrafts.first(where: { $0.id == item.id }) {
                                            selectedPendingDraft = PendingDraftSelection(draft: draft)
                                        } else {
                                            openedSurveyIDs.insert(item.id)
                                            selectedSurveyForResponse = SurveyResponseSelection(
                                                displaySurvey: item.survey,
                                                submissionSurvey: item.submissionSurvey,
                                                isDownloaded: item.isDownloaded,
                                                sourceServerHost: item.sourceServerHost
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        .refreshable {
                            await loadSurveys()
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)

        }
        .onAppear {
            pendingDrafts = SurveyResponseDraftStore.load()
            downloadedSurveys = SurveyDownloadedStore.load()
        }
        .onChange(of: isOffline) { _, offline in
            if offline && selectedTab == .imported {
                selectedTab = .team
            }
            pendingDrafts = SurveyResponseDraftStore.load()
            downloadedSurveys = SurveyDownloadedStore.load()
        }
        .task(id: "\(selectedTeamId)|\(appLanguage)|\(surveyTranslationsEnabled)|\(aiConsentAccepted)|\(isOffline)") {
            pendingDrafts = SurveyResponseDraftStore.load()
            downloadedSurveys = SurveyDownloadedStore.load()
            await loadSurveys()
        }
        .fullScreenCover(item: $selectedSurveyForResponse) { survey in
            SurveyResponseIntroView(
                survey: survey.displaySurvey,
                submissionSurvey: survey.submissionSurvey,
                shouldSavePendingOnly: survey.isDownloaded,
                serverHost: survey.sourceServerHost,
                authSessionCookie: authSessionCookie,
                selectedTeamId: selectedTeamId,
                selectedTeamName: selectedTeamName
            ) {
                pendingDrafts = SurveyResponseDraftStore.load()
                downloadedSurveys = SurveyDownloadedStore.load()
                selectedTab = .pending
                Task {
                    await loadSurveys()
                }
            }
        }
        .fullScreenCover(item: $selectedPendingDraft) { selection in
            SurveyPendingDraftSummaryView(
                draft: selection.draft,
                serverHost: selection.draft.serverHost.isEmpty ? serverHost : selection.draft.serverHost,
                authSessionCookie: authSessionCookie
            ) {
                pendingDrafts = SurveyResponseDraftStore.load()
            }
        }
    }
    func surveyIconName(for item: SurveyItem) -> String {
        if item.status == .finish {
            return SurveyStatus.finish.iconName
        }

        if openedSurveyIDs.contains(item.id) || item.status == .open {
            return SurveyStatus.open.iconName
        }

        return SurveyStatus.new.iconName
    }
    func emptyState(message: String) -> some View {
        VStack {
            Spacer()
            Text(message)
                .font(.subheadline)
                .foregroundColor(.gray)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            Spacer()
        }
    }
    func loadSurveys() async {
        guard !selectedTeamId.isEmpty else {
            allItems = []
            errorMessage = nil
            isLoading = false
            return
        }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        if isOffline {
            allItems = downloadedSurveys
                .filter { $0.teamId == selectedTeamId }
                .map { downloaded in
                    surveyItem(
                        from: downloaded.survey,
                        submissionSurvey: downloaded.submissionSurvey,
                        isDownloaded: true,
                        sourceServerHost: downloaded.serverHost.isEmpty ? serverHost : downloaded.serverHost,
                        completedCount: 0
                    )
                }
            return
        }

        do {
            let surveys = try await fetchTeamSurveys()
            let completionCounts = await fetchCompletionCounts(for: surveys)
            let translatedSurveys = await translateSurveysIfNeeded(surveys)
            var loadedItems = translatedSurveys.enumerated().map { index, translatedSurvey in
                let originalSurvey = surveys.indices.contains(index) ? surveys[index] : translatedSurvey
                return surveyItem(
                    from: translatedSurvey,
                    submissionSurvey: originalSurvey,
                    isDownloaded: downloadedSurveys.contains { $0.id == translatedSurvey.id && $0.teamId == selectedTeamId },
                    sourceServerHost: downloadedServerHost(for: translatedSurvey.id),
                    completedCount: completionCounts[translatedSurvey.id] ?? 0
                )
            }
            for downloaded in downloadedSurveys where downloaded.teamId == selectedTeamId {
                guard !loadedItems.contains(where: { $0.id == downloaded.id }) else { continue }
                loadedItems.append(surveyItem(
                    from: downloaded.survey,
                    submissionSurvey: downloaded.submissionSurvey,
                    isDownloaded: true,
                    sourceServerHost: downloaded.serverHost.isEmpty ? serverHost : downloaded.serverHost,
                    completedCount: completionCounts[downloaded.id] ?? 0
                ))
            }
            allItems = loadedItems
        } catch {
            allItems = downloadedSurveys
                .filter { $0.teamId == selectedTeamId }
                .map { downloaded in
                    surveyItem(
                        from: downloaded.survey,
                        submissionSurvey: downloaded.submissionSurvey,
                        isDownloaded: true,
                        sourceServerHost: downloaded.serverHost.isEmpty ? serverHost : downloaded.serverHost,
                        completedCount: 0
                    )
                }
            errorMessage = allItems.isEmpty ? "No se pudieron cargar las encuestas." : nil
        }
    }
    func downloadSurvey(_ item: SurveyItem) {
        SurveyDownloadedStore.save(SurveyDownloadedItem(
            survey: item.survey,
            submissionSurvey: item.submissionSurvey,
            teamId: selectedTeamId,
            teamName: selectedTeamName,
            serverHost: serverHost
        ))
        downloadedSurveys = SurveyDownloadedStore.load()
        allItems = allItems.map { existingItem in
            guard existingItem.id == item.id else { return existingItem }
            return SurveyItem(
                id: existingItem.id,
                tab: existingItem.tab,
                survey: existingItem.survey,
                submissionSurvey: existingItem.submissionSurvey,
                isDownloaded: true,
                sourceServerHost: serverHost,
                title: existingItem.title,
                description: existingItem.description,
                metadata: existingItem.metadata,
                status: existingItem.status
            )
        }
    }
    func downloadedServerHost(for surveyId: String) -> String {
        guard let downloaded = downloadedSurveys.first(where: { $0.id == surveyId && $0.teamId == selectedTeamId }),
              !downloaded.serverHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return serverHost
        }
        return downloaded.serverHost
    }
    func deleteDownloadedSurvey(_ item: SurveyItem) {
        SurveyDownloadedStore.remove(id: item.id, teamId: selectedTeamId)
        downloadedSurveys = SurveyDownloadedStore.load()
        Task {
            await loadSurveys()
        }
    }
    func fetchTeamSurveys() async throws -> [SurveyDocument] {
        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/exams/_find") else {
            throw URLError(.badURL)
        }

        let payload: [String: Any] = [
            "selector": [
                "type": "surveys",
                "teamId": selectedTeamId,
                "isArchived": ["$exists": false]
            ]
        ]
        let bodyData = try JSONSerialization.data(withJSONObject: payload)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        if !rememberedUsername.isEmpty, !rememberedPassword.isEmpty {
            let credentials = "\(rememberedUsername):\(rememberedPassword)"
            if let encoded = credentials.data(using: .utf8)?.base64EncodedString() {
                request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
            }
        }
        request.httpBody = bodyData

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        do {
            return try JSONDecoder().decode(SurveyFindResponse.self, from: data).docs
        } catch { throw error }
    }
    func fetchCompletionCounts(for surveys: [SurveyDocument]) async -> [String: Int] {
        var counts: [String: Int] = [:]
        await withTaskGroup(of: (String, Int).self) { group in
            for survey in surveys {
                group.addTask {
                    let count = await fetchCompletionCount(for: survey.id)
                    return (survey.id, count)
                }
            }

            for await (surveyId, count) in group {
                counts[surveyId] = count
            }
        }
        return counts
    }
}
