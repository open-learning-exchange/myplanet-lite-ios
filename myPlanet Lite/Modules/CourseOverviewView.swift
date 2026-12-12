import SwiftUI

struct CourseOverviewView: View {
    let course: CourseDocument
    let client: CoursesAPIClient
    let manifest: OfflineCourseManifest?
    let completedStep: Int
    let canLeave: Bool
    let onLeave: () async -> Bool
    let onContinue: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showLeaveConfirmation = false
    @State private var isLeaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Text(String(format: String(localized: "courses_all_lessons_title"), course.courseTitle))
                    .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button { dismiss() } label: {
                    Image("ic_close_24").resizable().renderingMode(.template).frame(width: 22, height: 22)
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    CourseCoverView(course: course, client: client, offlineManifest: manifest)
                        .frame(height: 105).clipShape(Rectangle())

                    if !course.description.isEmpty {
                        MarkdownPreservingLineBreaksText(text: course.description, font: .body, color: .primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    ForEach(Array(course.steps.enumerated()), id: \.element.id) { index, step in
                        HStack(spacing: 12) {
                            if index < completedStep {
                                Image("ic_course_check_24").resizable().frame(width: 24, height: 24)
                            } else {
                                Color.clear.frame(width: 24, height: 24)
                            }
                            CourseStepIconsView(step: step)
                            Text(step.stepTitle).font(.body).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }

            HStack(spacing: 10) {
                if canLeave {
                    Button { showLeaveConfirmation = true } label: {
                        Text("courses_leave").fontWeight(.semibold).foregroundColor(.white)
                            .frame(maxWidth: .infinity).frame(height: 52).background(Color.red.opacity(0.78))
                    }.buttonStyle(.plain).disabled(isLeaving)
                }
                Button {
                    let index = min(max(completedStep - 1, 0), max(course.steps.count - 1, 0))
                    dismiss()
                    onContinue(index)
                } label: {
                    Text("courses_go_to_course").fontWeight(.semibold).foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 52).background(Color("button_primary"))
                }.buttonStyle(.plain).disabled(course.steps.isEmpty || isLeaving)
            }
        }
        .padding(.horizontal, 28).padding(.top, 20).padding(.bottom, 26)
        .confirmationDialog("courses_leave_confirmation", isPresented: $showLeaveConfirmation) {
            Button("courses_leave", role: .destructive) {
                Task {
                    isLeaving = true
                    if await onLeave() { dismiss() }
                    isLeaving = false
                }
            }
            Button("cancel", role: .cancel) {}
        }
        .interactiveDismissDisabled(isLeaving)
    }
}

struct CourseStepIconsView: View {
    let step: CourseStep
    var body: some View {
        let icons = contentIcons
        ZStack(alignment: .leading) {
            ForEach(Array(icons.enumerated()), id: \.offset) { index, icon in
                Group {
                    if icon.hasPrefix("system:") {
                        Image(systemName: String(icon.dropFirst(7))).font(.system(size: 18, weight: .medium))
                    } else {
                        Image(icon).resizable().renderingMode(.template).scaledToFit()
                    }
                }
                .frame(width: 24, height: 24).offset(x: CGFloat(index) * 20)
            }
        }.frame(width: max(24, CGFloat(icons.count - 1) * 20 + 24), height: 28, alignment: .leading)
    }

    private var contentIcons: [String] {
        var values: [String] = []
        for resource in step.resources {
            let icon: String
            switch resource.normalizedType {
            case "video": icon = "ic_course_step_video_24"
            case "audio": icon = "ic_course_step_audio_24"
            case "image": icon = "ic_course_step_image_24"
            case "pdf": icon = "ic_course_step_pdf_24"
            default: icon = "system:doc"
            }
            if !values.contains(icon) { values.append(icon) }
        }
        if step.survey != nil { values.append("ic_course_step_survey_24") }
        if step.exam != nil { values.append("ic_course_step_exam_24") }
        if values.isEmpty { values.append("system:doc.text") }
        return values
    }
}
