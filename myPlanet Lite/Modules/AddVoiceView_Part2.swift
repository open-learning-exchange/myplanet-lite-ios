import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension AddVoiceView {
    func applyHeaderFormatting() {
        let nsText = messageText as NSString
        let safeLocation = min(max(selectedRange.location, 0), nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: safeLocation, length: 0))
        let lineText = nsText.substring(with: lineRange)

        let currentPrefix: String
        if lineText.hasPrefix("### ") {
            currentPrefix = "### "
        } else if lineText.hasPrefix("## ") {
            currentPrefix = "## "
        } else if lineText.hasPrefix("# ") {
            currentPrefix = "# "
        } else {
            currentPrefix = ""
        }

        let newPrefix: String
        switch currentPrefix {
        case "":
            newPrefix = "# "
        case "# ":
            newPrefix = "## "
        default:
            newPrefix = "### "
        }

        let contentWithoutPrefix = String(lineText.dropFirst(currentPrefix.count))
        let updatedLineText = newPrefix + contentWithoutPrefix
        messageText = nsText.replacingCharacters(in: lineRange, with: updatedLineText)

        let delta = newPrefix.count - currentPrefix.count
        let newCursorLocation = min(max(0, safeLocation + delta), messageText.count)
        selectedRange = NSRange(location: newCursorLocation, length: 0)
    }
    func handleAutoListInsertion(prefix: String, location: Int) {
        let nsText = messageText as NSString
        let safeLocation = min(max(location, 0), nsText.length)
        let insertion = "\n\(prefix)"
        messageText = nsText.replacingCharacters(in: NSRange(location: safeLocation, length: 0), with: insertion)
        selectedRange = NSRange(location: safeLocation + insertion.count, length: 0)
    }
    func handleAutoListExit(lineRange: NSRange) {
        let nsText = messageText as NSString
        let safeLocation = min(max(lineRange.location, 0), nsText.length)
        let safeLength = min(max(lineRange.length, 0), nsText.length - safeLocation)
        let safeRange = NSRange(location: safeLocation, length: safeLength)

        let rawLine = nsText.substring(with: safeRange)
        let lineWithoutNewline = rawLine.replacingOccurrences(of: "\n", with: "")

        let markerToRemove: String?
        let trimmedLine = lineWithoutNewline.trimmingCharacters(in: .whitespaces)
        if trimmedLine == "-" {
            markerToRemove = "- "
        } else if trimmedLine == "*" {
            markerToRemove = "* "
        } else if let _ = trimmedLine.range(of: #"^\d+\.$"#, options: .regularExpression) {
            markerToRemove = lineWithoutNewline.trimmingCharacters(in: .whitespaces) + " "
        } else {
            markerToRemove = nil
        }

        guard let marker = markerToRemove,
              let markerRange = lineWithoutNewline.range(of: marker) else {
            return
        }

        let markerNsRange = NSRange(markerRange, in: lineWithoutNewline)
        let absoluteRange = NSRange(location: safeRange.location + markerNsRange.location, length: markerNsRange.length)
        messageText = nsText.replacingCharacters(in: absoluteRange, with: "")
        selectedRange = NSRange(location: absoluteRange.location, length: 0)
    }
    func previewKind(for rawLine: String) -> PreviewLineKind {
        if rawLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .empty
        }

        let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

        if trimmed.hasPrefix("### ") {
            return .h3(String(trimmed.dropFirst(4)))
        }
        if trimmed.hasPrefix("## ") {
            return .h2(String(trimmed.dropFirst(3)))
        }
        if trimmed.hasPrefix("# ") {
            return .h1(String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
            return .bullet(String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("> ") {
            return .quote(String(trimmed.dropFirst(2)))
        }
        if trimmed == ">" {
            return .quote("")
        }

        if let dotIndex = trimmed.firstIndex(of: ".") {
            let numberPart = trimmed[..<dotIndex]
            let contentStart = trimmed.index(after: dotIndex)
            if numberPart.allSatisfy(\.isNumber), contentStart < trimmed.endIndex, trimmed[contentStart] == " " {
                let content = String(trimmed[trimmed.index(after: contentStart)...])
                return .numbered(number: String(numberPart), content: content)
            }
        }

        return .plain(rawLine)
    }
    @ViewBuilder
    func previewLineView(_ rawLine: String) -> some View {
        switch previewKind(for: rawLine) {
        case .empty:
            Text(" ")
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .h1(content):
            Text(VoiceUIHelper.markdownText(from: content))
                .font(.title3)
                .fontWeight(.bold)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .h2(content):
            Text(VoiceUIHelper.markdownText(from: content))
                .font(.headline)
                .fontWeight(.bold)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .h3(content):
            Text(VoiceUIHelper.markdownText(from: content))
                .font(.subheadline)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, alignment: .leading)
        case let .bullet(content):
            HStack(alignment: .top, spacing: 8) {
                Text("•")
                Text(VoiceUIHelper.markdownText(from: content))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case let .numbered(number, content):
            HStack(alignment: .top, spacing: 8) {
                Text("\(number).")
                Text(VoiceUIHelper.markdownText(from: content))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case let .quote(content):
            HStack(alignment: .top, spacing: 10) {
                Rectangle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 3)
                Text(VoiceUIHelper.markdownText(from: content))
                    .italic()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case let .plain(content):
            Text(VoiceUIHelper.markdownText(from: content))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    var previewContentView: some View {
        let lines = messageText.components(separatedBy: "\n")
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                previewLineView(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    var publishButton: some View {
        Button {
            Task {
                await handlePublishVoice()
            }
        } label: {
            HStack(spacing: 8) {
                if isPublishing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                }
                Text(LocalizedStringKey("voices_add_publish_button"))
                    .font(.headline)
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(canPublishVoice ? Color("button_primary") : Color.gray.opacity(0.5))
            .cornerRadius(12)
        }
        .disabled(!canPublishVoice)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                    Text(LocalizedStringKey("voices_add_subtitle"))
                        .font(.headline)
                        .foregroundColor(.black)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(LocalizedStringKey("voices_add_editor_hint"))
                            .font(.subheadline)
                            .foregroundColor(.gray)

                        MarkdownEditorTextView(
                            text: $messageText,
                            selectedRange: $selectedRange,
                            onAutoListInsertion: handleAutoListInsertion,
                            onAutoListExit: handleAutoListExit
                        )
                            .disabled(isGeneratingAIText)
                            .frame(minHeight: 150)
                            .padding(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                            )
                    }

                    // Options Bar
                    HStack(spacing: 15) {
                        formatButton(icon: "ic_format_bold_24") {
                            applyFormatting(prefix: "**", suffix: "**")
                        }
                        formatButton(icon: "ic_format_italic_24") {
                            applyFormatting(prefix: "*", suffix: "*")
                        }
                        formatButton(icon: "ic_format_heading_24") {
                            applyHeaderFormatting()
                        }
                        formatButton(icon: "ic_format_list_bulleted_24") {
                            applyBulletedListFormatting()
                        }
                        formatButton(icon: "ic_format_list_numbered_24") {
                            applyNumberedListFormatting()
                        }
                        formatButton(icon: "ic_format_quote_24") {
                            applyQuoteFormatting()
                        }
                        formatButton(icon: "ic_insert_link_24") {
                            presentLinkSheet()
                        }
                        PhotosPicker(selection: $selectedPhotoItems, maxSelectionCount: 10, matching: .images) {
                            Image("ic_insert_photo_24")
                                .resizable()
                                .renderingMode(.template)
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                                .foregroundColor(.black)
                        }
                        if isGeneratingAIText {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                                .frame(width: 24, height: 24)
                        } else {
                            formatButton(icon: "ic_generate_ia") {
                                Task { await generateVoiceTextWithAI() }
                            }
                            .disabled(messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Spacer()
                    }
                    .frame(height: 40)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(LocalizedStringKey("voices_add_preview_header"))
                                .font(.headline)
                                .foregroundColor(.black)

                            Spacer()
                        }

                        Divider()

                        if messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(LocalizedStringKey("voices_add_preview_empty"))
                                .font(.subheadline)
                                .foregroundColor(.gray)
                                .italic()
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 20)
                        } else {
                            VoiceMarkdownPreview(markdown: messageText)
                                .foregroundColor(.black)
                        }
                    }

                    if !selectedPostImages.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(LocalizedStringKey("voices_add_images_header"))
                                .font(.headline)
                                .foregroundColor(.black)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(selectedPostImages) { item in
                                        ZStack(alignment: .topTrailing) {
                                            Image(uiImage: item.image)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 90, height: 90)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))

                                            HStack(spacing: 6) {
                                                Button {
                                                    previewingPostImage = item
                                                } label: {
                                                    Image("icon_image_view")
                                                        .resizable()
                                                        .renderingMode(.template)
                                                        .scaledToFit()
                                                        .frame(width: 14, height: 14)
                                                        .padding(6)
                                                        .foregroundColor(.white)
                                                        .background(Color.black.opacity(0.65))
                                                        .clipShape(Circle())
                                                }

                                                Button {
                                                    removeSelectedPhoto(id: item.id)
                                                } label: {
                                                    Image(systemName: "trash.fill")
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundColor(.white)
                                                        .frame(width: 26, height: 26)
                                                        .background(Color.black.opacity(0.65))
                                                        .clipShape(Circle())
                                                }
                                            }
                                            .padding(6)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                    .padding(24)
                    .padding(.bottom, 100)
                }
            }
            .safeAreaInset(edge: .bottom) {
                publishButton
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
                    .background(Color(.systemBackground))
            }
            .navigationTitle(LocalizedStringKey("voices_add_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(LocalizedStringKey("cancel")) {
                        dismiss()
                    }
                    .foregroundColor(.black)
                }
            }
            .sheet(isPresented: $isShowingLinkSheet) {
                NavigationStack {
                    Form {
                        Section {
                            TextField("Texto del enlace", text: $linkTitleInput)
                            TextField("https://ejemplo.com", text: $linkURLInput)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                        } header: {
                            Text("Insertar enlace")
                        }
                    }
                    .navigationTitle("Agregar URL")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancelar") {
                                isShowingLinkSheet = false
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Agregar") {
                                applyLinkFromSheet()
                            }
                            .disabled(linkURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .sheet(item: $previewingPostImage) { item in
                NavigationStack {
                    Color.black
                        .ignoresSafeArea()
                        .overlay {
                            Image(uiImage: item.image)
                                .resizable()
                                .scaledToFit()
                                .padding()
                        }
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button(LocalizedStringKey("cancel")) {
                                    previewingPostImage = nil
                                }
                                .foregroundColor(.white)
                            }
                        }
                }
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                Task {
                    await loadSelectedPhotos(from: newItems)
                }
            }
            .alert("No se pudo publicar", isPresented: Binding(
                get: { publishErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        publishErrorMessage = nil
                    }
                }
            )) {
                Button("OK", role: .cancel) {
                    publishErrorMessage = nil
                }
            } message: {
                Text(publishErrorMessage ?? "")
            }
        }
    }
}
