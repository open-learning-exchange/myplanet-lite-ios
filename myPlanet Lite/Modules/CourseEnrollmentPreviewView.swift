import SwiftUI

struct CourseEnrollmentPreviewView: View {
    let course: CourseDocument
    let onEnroll: () async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var isEnrolling = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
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
                VStack(alignment: .leading, spacing: 18) {
                    if !course.description.isEmpty {
                        MarkdownPreservingLineBreaksText(text: course.description, font: .body, color: .primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    ForEach(course.steps) { step in
                        HStack(spacing: 14) {
                            stepContentIcons(step)
                            Text(step.stepTitle).font(.body).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }

            Button {
                Task {
                    isEnrolling = true
                    let success = await onEnroll()
                    isEnrolling = false
                    if success { dismiss() }
                }
            } label: {
                Group {
                    if isEnrolling { ProgressView().tint(.white) }
                    else { Text("courses_join").fontWeight(.semibold) }
                }
                .foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 52)
                .background(Color("button_primary"))
            }
            .buttonStyle(.plain).disabled(isEnrolling)
        }
        .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 26)
        .interactiveDismissDisabled(isEnrolling)
    }

    private func stepContentIcons(_ step: CourseStep) -> some View {
        let icons = contentIcons(for: step)
        return ZStack(alignment: .leading) {
            ForEach(Array(icons.enumerated()), id: \.offset) { index, icon in
                Group {
                    if icon.hasPrefix("system:") {
                        Image(systemName: String(icon.dropFirst("system:".count)))
                            .font(.system(size: 18, weight: .medium))
                    } else {
                        Image(icon).resizable().renderingMode(.template).scaledToFit()
                    }
                }
                .frame(width: 25, height: 25)
                .padding(4)
                .background(Color.white)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.gray.opacity(0.25), lineWidth: 1))
                .offset(x: CGFloat(index) * 17)
                .zIndex(Double(icons.count - index))
            }
        }
        .frame(width: max(25, CGFloat(icons.count - 1) * 17 + 25), height: 33, alignment: .leading)
    }

    private func contentIcons(for step: CourseStep) -> [String] {
        var icons: [String] = []
        for resource in step.resources {
            let icon: String
            switch resource.normalizedType {
            case "video": icon = "ic_course_step_video_24"
            case "audio": icon = "ic_course_step_audio_24"
            case "image": icon = "ic_course_step_image_24"
            case "pdf": icon = "ic_course_step_pdf_24"
            default: icon = "system:doc"
            }
            if !icons.contains(icon) { icons.append(icon) }
        }
        if step.survey != nil { icons.append("ic_course_step_survey_24") }
        if step.exam != nil { icons.append("ic_course_step_exam_24") }
        if icons.isEmpty { icons.append("system:doc.text") }
        return icons
    }
}
