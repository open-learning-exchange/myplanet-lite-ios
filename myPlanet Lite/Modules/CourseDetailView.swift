import SwiftUI

struct CourseDetailView: View {
    let course: CourseDocument
    let client: CoursesAPIClient
    let offlineManifest: OfflineCourseManifest?
    let isOffline: Bool
    let initialStep: Int
    let onProgress: (Int) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var currentIndex = 0
    @State private var selectedResource: CourseResource?
    @State private var selectedSurvey: EmbeddedCourseSurvey?
    @State private var completedRequiredSteps = Set<Int>()
    @State private var showRequiredContentAlert = false

    init(
        course: CourseDocument,
        client: CoursesAPIClient,
        offlineManifest: OfflineCourseManifest?,
        isOffline: Bool,
        initialStep: Int = 0,
        onProgress: @escaping (Int) async -> Void
    ) {
        self.course = course
        self.client = client
        self.offlineManifest = offlineManifest
        self.isOffline = isOffline
        self.initialStep = initialStep
        self.onProgress = onProgress
        _currentIndex = State(initialValue: min(max(initialStep, 0), max(course.steps.count - 1, 0)))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image("ic_close").resizable().renderingMode(.template).frame(width: 24, height: 24) }
                Spacer()
            }
            .padding(.horizontal, 22).padding(.top, 12)

            if course.steps.isEmpty {
                ContentUnavailableView("courses_no_steps", systemImage: "list.bullet.rectangle")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(course.courseTitle).font(.system(size: 30, weight: .medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(String(format: String(localized: "courses_step_format"), currentIndex + 1, course.steps.count))
                            .font(.body).foregroundColor(.primary)
                        Text(step.stepTitle).font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        if let description = step.description, !description.isEmpty {
                            MarkdownPreservingLineBreaksText(text: description, font: .body, color: .primary)
                        }
                        ForEach(step.resources) { resource in resourceRow(resource) }
                        if let survey = step.survey {
                            embeddedButton(title: "courses_step_survey", icon: "ic_course_step_survey") {
                                selectedSurvey = EmbeddedCourseSurvey(
                                    document: preparedSurvey(survey, isExam: false),
                                    isExam: false,
                                    stepIndex: currentIndex
                                )
                            }
                        }
                        if let exam = step.exam {
                            embeddedButton(title: "courses_step_exam", icon: "ic_course_step_exam") {
                                selectedSurvey = EmbeddedCourseSurvey(
                                    document: preparedSurvey(exam, isExam: true),
                                    isExam: true,
                                    stepIndex: currentIndex
                                )
                            }
                        }
                    }.padding(22)
                }
                HStack {
                    Button("survey_response_previous") { currentIndex = max(currentIndex - 1, 0) }
                        .font(.body.weight(.medium)).disabled(currentIndex == 0).buttonStyle(.plain)
                    Spacer()
                    Button(currentIndex == course.steps.count - 1 ? "courses_finish" : "survey_response_next") {
                        guard !hasPendingRequiredContent else {
                            showRequiredContentAlert = true
                            return
                        }
                        Task {
                            let completedStep = currentIndex + 1
                            await onProgress(completedStep)
                            if currentIndex < course.steps.count - 1 { currentIndex += 1 } else { dismiss() }
                        }
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Color("button_primary"))
                }.padding(.horizontal, 28).padding(.vertical, 18)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .presentationBackground(Color(uiColor: .systemBackground))
        .task {
            if !isOffline { try? await client.recordVisit(course: course) }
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
                completedRequiredSteps.insert(item.stepIndex)
            }
        }
    }

    private var step: CourseStep { course.steps[currentIndex] }
    private var hasPendingRequiredContent: Bool {
        let hasExam = !(step.exam?.questions.isEmpty ?? true)
        let hasSurvey = !(step.survey?.questions.isEmpty ?? true)
        return (hasExam || hasSurvey) && !completedRequiredSteps.contains(currentIndex)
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
                Spacer(); Image("ic_course_play").resizable().renderingMode(.template).frame(width: 24, height: 24)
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
        case "video": return "ic_course_step_video"
        case "audio": return "ic_course_step_audio"
        case "image": return "ic_course_step_image"
        case "pdf": return "ic_course_step_pdf"
        default: return "ic_course_step_pdf"
        }
    }

    private func preparedSurvey(_ source: SurveyDocument, isExam: Bool) -> SurveyDocument {
        let questions = source.questions.map { question in
            SurveyQuestion(
                id: question.id, body: question.body, type: question.type,
                choices: question.choices, correctChoice: question.correctChoice,
                correctChoices: question.correctChoices,
                hasOtherOption: question.hasOtherOption, scaleMax: question.scaleMax,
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

private struct EmbeddedCourseSurvey: Identifiable {
    let document: SurveyDocument
    let isExam: Bool
    let stepIndex: Int
    var id: String { "\(document.id)|\(isExam)|\(stepIndex)" }
}
