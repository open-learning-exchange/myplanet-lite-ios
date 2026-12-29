import SwiftUI

struct CourseDetailView: View {
    let course: CourseDocument
    let client: CoursesAPIClient
    let offlineManifest: OfflineCourseManifest?
    let isOffline: Bool
    let initialStep: Int
    let loadPassedSteps: () async -> Set<Int>
    let loadCompletion: () async -> CourseContentCompletion
    let onContentCompleted: (String) -> Void
    let onProgress: (Int, Bool) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var currentIndex = 0
    @State private var selectedResource: CourseResource?
    @State private var selectedSurvey: EmbeddedCourseSurvey?
    @State private var completion = CourseContentCompletion()
    @State private var showRequiredContentAlert = false
    @State private var showPassExamAlert = false
    @State private var passedSteps = Set<Int>()
    @State private var preparedStep: PreparedCourseStep?
    @State private var isProgressLoaded = false

    init(
        course: CourseDocument,
        client: CoursesAPIClient,
        offlineManifest: OfflineCourseManifest?,
        isOffline: Bool,
        initialStep: Int = 0,
        loadPassedSteps: @escaping () async -> Set<Int> = { [] },
        loadCompletion: @escaping () async -> CourseContentCompletion = { CourseContentCompletion() },
        onContentCompleted: @escaping (String) -> Void = { _ in },
        onProgress: @escaping (Int, Bool) async -> Void
    ) {
        self.course = course
        self.client = client
        self.offlineManifest = offlineManifest
        self.isOffline = isOffline
        self.initialStep = initialStep
        self.loadPassedSteps = loadPassedSteps
        self.loadCompletion = loadCompletion
        self.onContentCompleted = onContentCompleted
        self.onProgress = onProgress
        _currentIndex = State(initialValue: min(max(initialStep, 0), max(course.steps.count - 1, 0)))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image("ic_close_24").resizable().renderingMode(.template).frame(width: 24, height: 24) }
                Spacer()
            }
            .padding(.horizontal, 22).padding(.top, 12)

            if course.steps.isEmpty {
                ContentUnavailableView("courses_no_steps", systemImage: "list.bullet.rectangle")
            } else {
                if let preparedStep, preparedStep.index == currentIndex {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(course.courseTitle).font(.system(size: 30, weight: .medium))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(String(format: String(localized: "courses_step_format"), currentIndex + 1, course.steps.count))
                                .font(.body).foregroundColor(.primary)
                            Text(step.stepTitle).font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                            if let content = preparedStep.content {
                                MarkdownPreservingLineBreaksText(content: content, font: .body, color: .primary, isLazy: true)
                            }
                            ForEach(step.resources) { resource in resourceRow(resource) }
                            if let survey = step.survey {
                                embeddedButton(title: "courses_step_survey", icon: "ic_course_step_survey_24") {
                                    selectedSurvey = EmbeddedCourseSurvey(
                                        document: preparedSurvey(survey, isExam: false),
                                        isExam: false,
                                        stepIndex: currentIndex
                                    )
                                }
                            }
                            if let exam = step.exam {
                                embeddedButton(title: "courses_step_exam", icon: "ic_course_step_exam_24") {
                                    selectedSurvey = EmbeddedCourseSurvey(
                                        document: preparedSurvey(exam, isExam: true),
                                        isExam: true,
                                        stepIndex: currentIndex
                                    )
                                }
                            }
                        }.padding(22)
                    }
                } else {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack {
                    Button("survey_response_previous") { currentIndex = max(currentIndex - 1, 0) }
                        .font(.body.weight(.medium)).disabled(currentIndex == 0).buttonStyle(.plain)
                    Spacer()
                    if !isProgressLoaded { ProgressView().padding(.trailing, 8) }
                    Button(currentIndex == course.steps.count - 1 ? "courses_finish" : "survey_response_next") {
                        if let pendingIndex {
                            currentIndex = pendingIndex
                            if isPassPending {
                                showPassExamAlert = true
                            } else {
                                showRequiredContentAlert = true
                            }
                            return
                        }
                        if currentIndex < course.steps.count - 1 {
                            let target = currentIndex + 2
                            currentIndex += 1
                            Task { await onProgress(target, passesOnOpen(target)) }
                        } else {
                            Task {
                                await onProgress(course.steps.count, passesOnOpen(course.steps.count))
                                dismiss()
                            }
                        }
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Color("button_primary"))
                        .disabled(!isProgressLoaded || preparedStep?.index != currentIndex)
                }.padding(.horizontal, 28).padding(.vertical, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .presentationBackground(Color(uiColor: .systemBackground))
        .task {
            if !isOffline { try? await client.recordVisit(course: course) }
        }
        .task(id: currentIndex) { await prepareStep(at: currentIndex) }
        .task {
            guard !course.steps.isEmpty else { return }
            passedSteps.formUnion(await loadPassedSteps())
            let loaded = await loadCompletion()
            completion.completed.formUnion(loaded.completed)
            completion.isVerified = loaded.isVerified
            currentIndex = CourseStepGating.reachableStepIndex(currentIndex, steps: course.steps, passedStepNumbers: passedSteps)
            if completion.isVerified, let firstPendingIndex { currentIndex = min(currentIndex, firstPendingIndex) }
            isProgressLoaded = true
            if currentIndex == 0 { await onProgress(1, passesOnOpen(1)) }
        }
        .alert("courses_pass_exam_title", isPresented: $showPassExamAlert) {
            Button("ok", role: .cancel) {}
        } message: {
            Text("courses_pass_exam_to_continue")
        }
        .alert("courses_required_content_title", isPresented: $showRequiredContentAlert) {
            Button("ok", role: .cancel) {}
        } message: {
            Text("courses_required_content_message")
        }
        .sheet(item: $selectedResource) { CourseResourceViewer(resource: $0, courseId: course.id, client: client, manifest: offlineManifest) }
        .fullScreenCover(item: $selectedSurvey) { item in
            SurveyResponseIntroView(
                survey: item.document, submissionSurvey: item.document,
                shouldSavePendingOnly: isOffline, serverHost: client.session.baseURL,
                authSessionCookie: client.session.sessionCookie,
                selectedTeamId: client.session.teamId, selectedTeamName: "",
                progressDraftKey: nil,
                onDraftSaved: {}
            )
            .submissionCompletionAction {
                let key = item.isExam
                    ? CourseContentKey.exam(in: course.steps, at: item.stepIndex)
                    : CourseContentKey.survey(in: course.steps, at: item.stepIndex)
                if let key {
                    completion.completed.insert(key)
                    onContentCompleted(key)
                }
                if item.isExam {
                    let stepNumber = item.stepIndex + 1
                    passedSteps.insert(stepNumber)
                    Task { await onProgress(stepNumber, true) }
                }
            }
        }
    }

    private func prepareStep(at index: Int) async {
        guard course.steps.indices.contains(index), preparedStep?.index != index else { return }
        var content: MarkdownContent?
        if let description = course.steps[index].description, !description.isEmpty {
            content = await Task.detached(priority: .userInitiated) { MarkdownContent(text: description) }.value
        }
        guard !Task.isCancelled else { return }
        preparedStep = PreparedCourseStep(index: index, content: content)
    }

    private var step: CourseStep { course.steps[currentIndex] }
    private var isPassPending: Bool {
        step.requiresPass && CourseStepGating.isExamPending(
            at: currentIndex, steps: course.steps, passedStepNumbers: passedSteps, completion: completion
        )
    }
    private var firstPendingIndex: Int? {
        CourseStepGating.firstPendingStepIndex(steps: course.steps, passedStepNumbers: passedSteps, completion: completion)
    }
    private var pendingIndex: Int? {
        if CourseStepGating.isStepPending(
            at: currentIndex, steps: course.steps, passedStepNumbers: passedSteps, completion: completion
        ) { return currentIndex }
        return currentIndex == course.steps.count - 1 ? firstPendingIndex : nil
    }
    private func passesOnOpen(_ stepNumber: Int) -> Bool {
        course.steps.indices.contains(stepNumber - 1) ? course.steps[stepNumber - 1].passesOnOpen : true
    }

    private func resourceRow(_ resource: CourseResource) -> some View {
        Button { selectedResource = resource } label: {
            HStack(spacing: 12) {
                Image(resourceIcon(resource.normalizedType)).resizable().renderingMode(.template).frame(width: 26, height: 26)
                VStack(alignment: .leading) {
                    Text(resource.filename ?? String(localized: "courses_resource")).fontWeight(.semibold)
                    Text(LocalizedStringKey("courses_resource_\(resource.normalizedType)"))
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer(); Image("ic_course_play_24").resizable().renderingMode(.template).frame(width: 24, height: 24)
            }.padding(12).background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func embeddedButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Image(icon).resizable().renderingMode(.template).frame(width: 26, height: 26); Text(LocalizedStringKey(title)).fontWeight(.semibold); Spacer(); Image(systemName: "chevron.right") }
                .padding(12).background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain)
    }

    private func resourceIcon(_ type: String) -> String {
        switch type {
        case "video": return "ic_course_step_video_24"
        case "audio": return "ic_course_step_audio_24"
        case "image": return "ic_course_step_image_24"
        case "pdf": return "ic_course_step_pdf_24"
        default: return "ic_course_step_pdf_24"
        }
    }

    private func preparedSurvey(_ source: SurveyDocument, isExam: Bool) -> SurveyDocument {
        let questions = source.questions.map { question in
            SurveyQuestion(
                id: question.id, body: question.body, type: question.type,
                choices: question.choices, correctChoice: question.correctChoice,
                correctChoices: question.correctChoices,
                hasOtherOption: question.hasOtherOption, scaleMax: question.scaleMax,
                scaleLabels: question.scaleLabels,
                marks: question.marks, isExam: isExam,
                isOptionalSurveyQuestion: question.isOptionalSurveyQuestion
            )
        }
        return SurveyDocument(
            id: source.id, rev: source.rev, name: source.name,
            description: source.description, teamId: source.teamId,
            sourceSurveyId: source.sourceSurveyId, courseId: course.id,
            passingPercentage: source.passingPercentage,
            teamShareAllowed: source.teamShareAllowed,
            createdDate: source.createdDate, languageCode: source.languageCode,
            questions: questions, wasTranslatedWithAI: source.wasTranslatedWithAI
        )
    }
}

private struct PreparedCourseStep {
    let index: Int
    let content: MarkdownContent?
}

private struct EmbeddedCourseSurvey: Identifiable {
    let document: SurveyDocument
    let isExam: Bool
    let stepIndex: Int
    var id: String { "\(document.id)|\(isExam)|\(stepIndex)" }
}
