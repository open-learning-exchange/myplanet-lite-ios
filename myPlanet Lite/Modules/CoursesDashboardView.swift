import SwiftUI

struct CoursesDashboardView: View {
    let session: CoursesSession
    let isOffline: Bool
    let tabs: [CourseDashboardTab]
    @StateObject private var model: CoursesDashboardViewModel
    @State private var selectedCourse: CourseLaunchSelection?
    @State private var overviewCourse: CourseDocument?
    @State private var previewCourse: CourseDocument?
    @State private var ratingSelection: CourseRatingSelection?
    @State private var ratingMessageKey: String?
    @State private var showFilters = false
    @State private var searchText = ""

    init(session: CoursesSession, isOffline: Bool, tabs: [CourseDashboardTab] = [.mine, .all]) {
        self.session = session; self.isOffline = isOffline; self.tabs = tabs
        _model = StateObject(wrappedValue: CoursesDashboardViewModel(session: session, isOffline: isOffline))
    }

    private var displayedCourses: [CourseDocument] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return model.visibleCourses }
        return model.visibleCourses.filter {
            $0.courseTitle.localizedCaseInsensitiveContains(query)
                || $0.description.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            tabBar
            VStack(alignment: .leading, spacing: 3) {
                Text("courses_learning_prompt").font(.title2.weight(.semibold))
                Text("courses_search_subtitle").font(.subheadline).foregroundColor(.secondary)
            }
            searchBar
            categoryChips

            if isOffline && model.selectedTab == .all {
                state("courses_all_offline", image: "wifi.slash")
            } else if model.isLoading && displayedCourses.isEmpty {
                Spacer(); ProgressView().frame(maxWidth: .infinity); Spacer()
            } else if let error = model.errorKey, displayedCourses.isEmpty {
                state(error, image: "exclamationmark.triangle")
            } else if displayedCourses.isEmpty {
                state(searchText.isEmpty ? "courses_empty" : "courses_search_empty", image: "book.closed")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible())], spacing: 22) {
                        ForEach(displayedCourses) { course in
                            courseCard(course)
                                .onAppear { Task { await model.loadNextPageIfNeeded(course: course) } }
                        }
                    }
                    .padding(.horizontal, 2).padding(.bottom, 16)
                    if model.isLoadingPage { ProgressView().padding() }
                }
                .refreshable { await model.load() }
            }
        }
        .padding(.horizontal, 24).padding(.top, 10)
        .task(id: isOffline) { await model.load() }
        .sheet(isPresented: $showFilters) { filterSheet }
        .sheet(item: $ratingSelection) { selection in
            ResourceRatingView(
                titleKey: "courses_rate_title", itemTitle: selection.course.courseTitle, current: selection.current
            ) { rate, comment in
                await model.rate(selection.course, rate: rate, comment: comment)
            }
        }
        .alert(
            Text(LocalizedStringKey(ratingMessageKey ?? "")),
            isPresented: Binding(get: { ratingMessageKey != nil }, set: { if !$0 { ratingMessageKey = nil } })
        ) {
            Button(LocalizedStringKey("close"), role: .cancel) { ratingMessageKey = nil }
        }
        .sheet(item: $previewCourse) { course in
            CourseEnrollmentPreviewView(course: course) {
                await model.setEnrollment(course, enrolled: true)
            }
            .presentationDetents([.fraction(0.62), .large])
            .presentationDragIndicator(.hidden)
        }
        .sheet(item: $overviewCourse) { course in
            CourseOverviewView(
                course: course,
                client: model.repository.client,
                manifest: model.offline.first { $0.id == course.id },
                completedStep: model.completedStep(for: course),
                canLeave: !isOffline
            ) {
                await model.setEnrollment(course, enrolled: false)
            } onContinue: { index in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    selectedCourse = CourseLaunchSelection(course: course, initialStep: index)
                }
            }
            .presentationDetents([.fraction(0.78), .large])
            .presentationDragIndicator(.hidden)
        }
        .fullScreenCover(item: $selectedCourse) { course in
            CourseDetailView(
                course: course.course, client: model.repository.client,
                offlineManifest: model.offline.first { $0.id == course.course.id },
                isOffline: isOffline,
                initialStep: course.initialStep,
                loadPassedSteps: { await model.passedSteps(for: course.course) },
                loadCompletion: { await model.contentCompletion(for: course.course, isOffline: isOffline) },
                onContentCompleted: { model.markContentCompleted($0, course: course.course) },
                onProgress: { step, passed in await model.saveProgress(course: course.course, step: step, passed: passed) }
            )
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button { withAnimation(.easeInOut(duration: 0.2)) { model.selectedTab = tab } } label: {
                    VStack(spacing: 10) {
                        Text(LocalizedStringKey(tab.titleKey))
                            .font(.subheadline).foregroundColor(model.selectedTab == tab ? Color("button_primary") : .primary)
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Capsule().fill(model.selectedTab == tab ? Color("button_primary") : .clear).frame(width: 70, height: 3)
                    }.frame(maxWidth: .infinity)
                }.buttonStyle(.plain)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            TextField("courses_search", text: $searchText)
                .textInputAutocapitalization(.never)
            Button { showFilters = true } label: {
                Image("ic_filter_24").resizable().renderingMode(.template)
                    .frame(width: 24, height: 24).foregroundColor(Color("button_primary"))
                    .frame(width: 40, height: 40)
            }.disabled(isOffline || model.tags.isEmpty)
        }
        .padding(.leading, 14).padding(.trailing, 5).frame(height: 54)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.gray.opacity(0.75)))
    }

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                chip(title: String(localized: "courses_filter_all"), selected: model.selectedTagId == nil) { model.selectTag(nil) }
                ForEach(model.tags) { tag in
                    chip(title: tag.name, selected: model.selectedTagId == tag.id) { model.selectTag(tag.id) }
                }
            }
        }
    }

    private func chip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline).lineLimit(1).padding(.horizontal, 16).frame(height: 40)
                .background(selected ? Color("button_primary").opacity(0.16) : Color.white)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.clear : Color.gray.opacity(0.75)))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func courseCard(_ course: CourseDocument) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                CourseCoverView(course: course, client: model.repository.client, offlineManifest: model.offline.first { $0.id == course.id })
                    .frame(height: 145)
                actionButton(course).padding(8)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(course.courseTitle.isEmpty ? String(localized: "courses_untitled") : course.courseTitle)
                    .font(.headline).foregroundColor(.primary).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Text(String(format: String(localized: course.steps.count == 1 ? "courses_steps_singular" : "courses_steps_plural"), course.steps.count))
                    Spacer(minLength: 4)
                    if model.selectedTab == .mine {
                        ratingButton(course)
                    } else if let rating = model.averageRating(for: course) {
                        Text(verbatim: "\(rating.formatted(.number.precision(.fractionLength(1)))) ★")
                    }
                }
                .font(.subheadline).foregroundColor(.secondary)
                if model.selectedTab == .mine, let percentage = model.percentage(for: course) {
                    Text(String(format: String(localized: "courses_progress_format"), percentage))
                        .font(.subheadline).foregroundColor(.secondary)
                    ProgressView(value: Double(percentage), total: 100).tint(Color("button_primary"))
                }
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: model.selectedTab == .mine ? 145 : 105, alignment: .topLeading)
            .background(Color(red: 0.96, green: 0.92, blue: 0.98))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.gray.opacity(0.3)))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 2).contentShape(Rectangle())
        .onTapGesture {
            if isOffline || model.mine.contains(where: { $0.id == course.id }) {
                overviewCourse = course
            } else {
                previewCourse = course
            }
        }
    }

    private func ratingButton(_ course: CourseDocument) -> some View {
        let average = model.averageRating(for: course)?.formatted(.number.precision(.fractionLength(1)))
        return Button { openRating(course) } label: {
            Group {
                if model.ratingLoadingID == course.id {
                    ProgressView()
                } else if let average {
                    Text(verbatim: "\(average) ★")
                } else {
                    Image(systemName: "star").foregroundColor(Color("button_primary"))
                }
            }
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -12)
        .accessibilityLabel(Text(LocalizedStringKey("courses_rate_action")))
        .accessibilityValue(Text(verbatim: average ?? ""))
    }

    private func openRating(_ course: CourseDocument) {
        guard !isOffline else {
            ratingMessageKey = "resources_requires_connection"
            return
        }
        Task {
            do {
                let current = try await model.ownRating(for: course)
                ratingSelection = CourseRatingSelection(course: course, current: current)
            } catch is CancellationError {
                return
            } catch {
                ratingMessageKey = "courses_rate_load_error"
            }
        }
    }

    @ViewBuilder private func actionButton(_ course: CourseDocument) -> some View {
        if model.actionCourseIDs.contains(course.id) {
            ProgressView().frame(width: 38, height: 38).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 9))
        } else if model.selectedTab == .all || (model.selectedTab == .team && !model.mine.contains { $0.id == course.id }) {
            Button { Task { await model.setEnrollment(course, enrolled: true) } } label: { actionIcon("plus") }.disabled(isOffline)
        } else {
            Button { Task { await model.toggleDownload(course) } } label: {
                actionIcon(model.offline.contains { $0.id == course.id } ? "trash" : "arrow.down.to.line")
            }
        }
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
            .frame(width: 38, height: 38).background(Color("button_primary")).clipShape(RoundedRectangle(cornerRadius: 9))
    }

    private var filterSheet: some View {
        NavigationStack {
            List {
                Button("courses_filter_all") { model.selectTag(nil); showFilters = false }
                ForEach(model.tags) { tag in
                    Button { model.selectTag(tag.id); showFilters = false } label: {
                        HStack { Text(tag.name); Spacer(); if model.selectedTagId == tag.id { Image("ic_course_check_24").resizable().frame(width: 22, height: 22) } }
                    }
                }
            }.navigationTitle("courses_filter_title")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button { showFilters = false } label: { Image("ic_close_24").resizable().frame(width: 22, height: 22) } } }
        }
    }

    private func state(_ key: String, image: String) -> some View {
        VStack(spacing: 12) { Spacer(); Image(systemName: image).font(.largeTitle); Text(LocalizedStringKey(key)).multilineTextAlignment(.center); Spacer() }
            .foregroundColor(.secondary).frame(maxWidth: .infinity)
    }
}

private struct CourseRatingSelection: Identifiable {
    let course: CourseDocument
    let current: ResourceRating?
    var id: String { course.id }
}

private struct CourseLaunchSelection: Identifiable {
    let course: CourseDocument
    let initialStep: Int
    var id: String { "\(course.id)|\(initialStep)" }
}
