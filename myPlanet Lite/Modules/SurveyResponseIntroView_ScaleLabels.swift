import SwiftUI

extension SurveyResponseIntroView {
    func labelledRatingScaleInput(_ question: SurveyQuestion, key: String) -> some View {
        let maximumRating = surveyScaleMaximum(question.scaleMax)
        let labels = question.visibleScaleLabels(maximumRating: maximumRating)

        return VStack(alignment: .leading, spacing: 14) {
            if maximumRating == 9 {
                VStack(spacing: 12) {
                    ForEach(0..<3, id: \.self) { row in
                        HStack(spacing: 12) {
                            ForEach(1...3, id: \.self) { column in
                                let rating = row * 3 + column
                                labelledRatingButton(rating, label: labels[rating - 1], maximumRating: maximumRating, key: key) {
                                    VStack(spacing: 4) {
                                        Text("\(rating)")
                                            .font(.system(size: 16, weight: .semibold))
                                        if !labels[rating - 1].isEmpty {
                                            Text(labels[rating - 1])
                                                .font(.system(size: 12))
                                                .multilineTextAlignment(.center)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    ForEach(1...maximumRating, id: \.self) { rating in
                        labelledRatingButton(rating, label: labels[rating - 1], maximumRating: maximumRating, key: key) {
                            HStack(spacing: 12) {
                                Text("\(rating)")
                                    .font(.system(size: 16, weight: .semibold))
                                    .frame(minWidth: 24)
                                Text(labels[rating - 1])
                                    .font(.system(size: 16))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }

            questionValidationMessage(for: key)
        }
    }

    func labelledRatingButton<Content: View>(
        _ rating: Int,
        label: String,
        maximumRating: Int,
        key: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isSelected = ratingAnswers[key] == rating

        return Button {
            ratingAnswers[key] = rating
            questionValidationErrors[key] = nil
        } label: {
            content()
                .foregroundColor(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
                .frame(minHeight: maximumRating == 9 ? 68 : 52, maxHeight: .infinity)
                .background(ratingScaleColor(for: rating, maximumRating: maximumRating))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            isSelected ? Color("button_primary") : Color.clear,
                            lineWidth: 3
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.isEmpty ? "\(rating)" : "\(rating), \(label)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
