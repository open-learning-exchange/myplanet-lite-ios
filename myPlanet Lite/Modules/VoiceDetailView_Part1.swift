import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

extension VoiceDetailView {
    var canEditPost: Bool {
        let currentUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? storedProfileUsername
            : username
        return !authSessionCookie.isEmpty &&
            !currentUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            post.isAuthored(by: currentUsername)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Main Post
                        mainPostSection

                        Divider()

                        // Comments Section
                        VStack(alignment: .leading, spacing: 16) {
                            Text(LocalizedStringKey("voices_comments_title"))
                                .font(.headline)
                                .foregroundColor(.black)
                                .padding(.horizontal, 24)

                            if isLoading && comments.isEmpty {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 20)
                            } else if comments.isEmpty {
                                Text(LocalizedStringKey("voices_no_comments"))
                                    .font(.subheadline)
                                    .foregroundColor(.gray)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 20)
                            } else {
                                LazyVStack(alignment: .leading, spacing: 20) {
                                    ForEach(comments) { comment in
                                        commentRow(for: comment)
                                            .padding(.horizontal, 24)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 20)
                }
            }
            .safeAreaInset(edge: .bottom) {
                commentComposer
                    .background(Color(.systemBackground))
            }
            .navigationTitle(LocalizedStringKey("voices_detail_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .foregroundColor(.black)
                    }
                }
            }
            .task {
                await fetchComments()
            }
            .sheet(item: $imageViewerContext) { context in
                ImageViewer(
                    imagePaths: context.imagePaths,
                    initialIndex: context.selectedIndex,
                    serverHost: serverHost,
                    authSessionCookie: authSessionCookie
                )
            }
            .sheet(item: $voiceToEdit) { voice in
                EditVoiceView(post: voice, baseURL: serverHost, sessionCookie: authSessionCookie) { updated in
                    onEdited(updated)
                    dismiss()
                }
            }
            .alert("No se pudo generar el texto", isPresented: Binding(
                get: { aiGenerationError != nil },
                set: { isPresented in
                    if !isPresented { aiGenerationError = nil }
                }
            )) {
                Button("OK", role: .cancel) { aiGenerationError = nil }
            } message: {
                Text(aiGenerationError ?? "")
            }
            .confirmationDialog(
                "delete_voice_confirm_title",
                isPresented: $showDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("delete", role: .destructive) {
                    Task { await deleteCurrentVoice() }
                }
                .disabled(isDeletingVoice)
                Button("cancel", role: .cancel) {}
            } message: {
                Text("delete_voice_confirm_message")
            }
            .alert("voice_delete_result_title", isPresented: Binding(
                get: { deletionErrorMessage != nil },
                set: { if !$0 { deletionErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { deletionErrorMessage = nil }
            } message: {
                Text(deletionErrorMessage ?? "")
            }
        }
    }
    var mainPostSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VoiceAvatarCircle(
                    voice: post,
                    size: 44,
                    serverHost: serverHost,
                    authSessionCookie: authSessionCookie
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(post.displayName)
                        .font(.headline)
                        .foregroundColor(.black)

                    HStack(spacing: 6) {
                        Text("@\(post.username)")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                        Text("•")
                            .foregroundColor(.gray)
                        Text(post.relativeTime())
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                }
                Spacer()
            }

            messageView(for: post)

            Divider()

            HStack(spacing: 12) {
                actionButton(icon: "ic_comment_24", count: comments.isEmpty ? post.commentCount : comments.count)
                if canEditPost {
                    barDivider
                    actionButton(icon: "ic_dashboard_edit_24") {
                        voiceToEdit = post
                    }
                }
                if canDeletePost {
                    barDivider
                    if isDeletingVoice {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                    } else {
                        actionButton(icon: "ic_dashboard_delete_24") {
                            showDeleteConfirmation = true
                        }
                    }
                }
                barDivider
                actionButton(icon: "ic_dashboard_share_24") {
                    onShare(post)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 24)
    }
    func commentRow(for comment: VoicePost) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                VoiceAvatarCircle(
                    voice: comment,
                    size: 32,
                    serverHost: serverHost,
                    authSessionCookie: authSessionCookie
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(comment.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.black)

                    HStack(spacing: 4) {
                        Text("@\(comment.username)")
                            .font(.caption)
                            .foregroundColor(.gray)
                        Text("•")
                            .foregroundColor(.gray)
                        Text(comment.relativeTime())
                            .font(.caption)
                            .foregroundColor(.gray)
                    }
                }
                Spacer()
            }

            messageView(for: comment)

            Divider()
                .opacity(0.5)
        }
        .padding(12)
        .background(Color.gray.opacity(0.05))
        .cornerRadius(12)
    }
    func commentFormatButton(icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundColor(.black)
        }
    }
    func normalizedCommentSelectionRange(in nsText: NSString) -> NSRange {
        let safeLocation = min(max(commentSelectedRange.location, 0), nsText.length)
        let safeLength = min(max(commentSelectedRange.length, 0), nsText.length - safeLocation)
        return NSRange(location: safeLocation, length: safeLength)
    }
    func commentSelectedLinesRange(in nsText: NSString) -> NSRange {
        let safeRange = normalizedCommentSelectionRange(in: nsText)
        let startLine = nsText.lineRange(for: NSRange(location: safeRange.location, length: 0))
        let endReference = safeRange.length > 0 ? max(safeRange.location, safeRange.location + safeRange.length - 1) : safeRange.location
        let endLine = nsText.lineRange(for: NSRange(location: min(endReference, nsText.length), length: 0))
        return NSRange(location: startLine.location, length: (endLine.location + endLine.length) - startLine.location)
    }
    func applyCommentFormatting(prefix: String, suffix: String) {
        let nsText = commentDraft as NSString
        let safeRange = normalizedCommentSelectionRange(in: nsText)

        if safeRange.length > 0 {
            let selectedText = nsText.substring(with: safeRange)
            let replacement = "\(prefix)\(selectedText)\(suffix)"
            commentDraft = nsText.replacingCharacters(in: safeRange, with: replacement)
            commentSelectedRange = NSRange(location: safeRange.location + replacement.count, length: 0)
        } else {
            let replacement = "\(prefix)\(suffix)"
            commentDraft = nsText.replacingCharacters(in: safeRange, with: replacement)
            let cursorOffset = suffix.isEmpty ? replacement.count : prefix.count
            commentSelectedRange = NSRange(location: safeRange.location + cursorOffset, length: 0)
        }
    }
    func stripCommentListPrefix(from line: String) -> String {
        if line.hasPrefix("- ") { return String(line.dropFirst(2)) }
        if line.hasPrefix("* ") { return String(line.dropFirst(2)) }
        if let match = line.range(of: #"^\d+\.\s"#, options: .regularExpression) {
            return String(line[match.upperBound...])
        }
        return line
    }
    func stripCommentQuotePrefix(from line: String) -> String {
        if line.hasPrefix("> ") { return String(line.dropFirst(2)) }
        if line.hasPrefix(">") { return String(line.dropFirst()) }
        return line
    }
    func applyCommentBulletedListFormatting() {
        let nsText = commentDraft as NSString
        let linesRange = commentSelectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" { lines.removeLast() }
        let updatedLines = lines.map { "- " + stripCommentListPrefix(from: $0) }
        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline { replacement += "\n" }
        commentDraft = nsText.replacingCharacters(in: linesRange, with: replacement)
        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        commentSelectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
    func applyCommentNumberedListFormatting() {
        let nsText = commentDraft as NSString
        let linesRange = commentSelectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" { lines.removeLast() }

        var startNumber = 1
        if linesRange.location > 0 {
            let previousLineRange = nsText.lineRange(for: NSRange(location: max(0, linesRange.location - 1), length: 0))
            let previousLine = nsText.substring(with: previousLineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if let match = previousLine.range(of: #"^(\d+)\.\s"#, options: .regularExpression),
               let value = Int(previousLine[match].replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)) {
                startNumber = value + 1
            }
        }

        let updatedLines = lines.enumerated().map { idx, line in "\(startNumber + idx). " + stripCommentListPrefix(from: line) }
        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline { replacement += "\n" }
        commentDraft = nsText.replacingCharacters(in: linesRange, with: replacement)
        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        commentSelectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
    func applyCommentQuoteFormatting() {
        let nsText = commentDraft as NSString
        let linesRange = commentSelectedLinesRange(in: nsText)
        let block = nsText.substring(with: linesRange)
        let hasTrailingNewline = block.hasSuffix("\n")
        var lines = block.components(separatedBy: "\n")
        if hasTrailingNewline, lines.last == "" { lines.removeLast() }
        let updatedLines = lines.map { "> " + stripCommentQuotePrefix(from: $0) }
        var replacement = updatedLines.joined(separator: "\n")
        if hasTrailingNewline { replacement += "\n" }
        commentDraft = nsText.replacingCharacters(in: linesRange, with: replacement)
        let replacementWithoutTrailingNewline = replacement.hasSuffix("\n") ? String(replacement.dropLast()) : replacement
        commentSelectedRange = NSRange(location: linesRange.location + replacementWithoutTrailingNewline.count, length: 0)
    }
    func applyCommentHeaderFormatting() {
        let nsText = commentDraft as NSString
        let safeRange = normalizedCommentSelectionRange(in: nsText)
        let lineRange = nsText.lineRange(for: NSRange(location: safeRange.location, length: 0))
        let lineText = nsText.substring(with: lineRange)

        let currentPrefix: String
        if lineText.hasPrefix("### ") { currentPrefix = "### " }
        else if lineText.hasPrefix("## ") { currentPrefix = "## " }
        else if lineText.hasPrefix("# ") { currentPrefix = "# " }
        else { currentPrefix = "" }

        let nextPrefix: String
        switch currentPrefix {
        case "": nextPrefix = "# "
        case "# ": nextPrefix = "## "
        case "## ": nextPrefix = "### "
        default: nextPrefix = "# "
        }

        let content = currentPrefix.isEmpty ? lineText : String(lineText.dropFirst(currentPrefix.count))
        let replacement = nextPrefix + content
        commentDraft = nsText.replacingCharacters(in: lineRange, with: replacement)

        let lineOffset = max(0, safeRange.location - lineRange.location)
        let newCursor = min(lineRange.location + nextPrefix.count + max(0, lineOffset - currentPrefix.count), lineRange.location + replacement.count)
        commentSelectedRange = NSRange(location: newCursor, length: 0)
    }
    func handleCommentAutoListInsertion(prefix: String, location: Int) {
        let nsText = commentDraft as NSString
        let safeLocation = min(max(location, 0), nsText.length)
        let replacement = "\n\(prefix)"
        commentDraft = nsText.replacingCharacters(in: NSRange(location: safeLocation, length: 0), with: replacement)
        commentSelectedRange = NSRange(location: safeLocation + replacement.count, length: 0)
    }
    func handleCommentAutoListExit(lineRange: NSRange) {
        let nsText = commentDraft as NSString
        let safeRange = NSRange(
            location: min(max(lineRange.location, 0), nsText.length),
            length: min(max(lineRange.length, 0), nsText.length - min(max(lineRange.location, 0), nsText.length))
        )
        let line = nsText.substring(with: safeRange)
        let lineWithoutNewline = line.hasSuffix("\n") ? String(line.dropLast()) : line

        let markerPattern = #"^(- |\* |\d+\. )$"#
        guard let markerRange = lineWithoutNewline.range(of: markerPattern, options: .regularExpression) else { return }

        let markerNsRange = NSRange(markerRange, in: lineWithoutNewline)
        let absoluteRange = NSRange(location: safeRange.location + markerNsRange.location, length: markerNsRange.length)
        commentDraft = nsText.replacingCharacters(in: absoluteRange, with: "")
        commentSelectedRange = NSRange(location: absoluteRange.location, length: 0)
    }
    var commentComposer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                commentFormatButton(icon: "ic_format_bold_24") { applyCommentFormatting(prefix: "**", suffix: "**") }
                commentFormatButton(icon: "ic_format_italic_24") { applyCommentFormatting(prefix: "*", suffix: "*") }
                commentFormatButton(icon: "ic_format_heading_24") { applyCommentHeaderFormatting() }
                commentFormatButton(icon: "ic_format_list_bulleted_24") { applyCommentBulletedListFormatting() }
                commentFormatButton(icon: "ic_format_list_numbered_24") { applyCommentNumberedListFormatting() }
                commentFormatButton(icon: "ic_format_quote_24") { applyCommentQuoteFormatting() }
                commentFormatButton(icon: "ic_insert_link_24") { applyCommentFormatting(prefix: "[", suffix: "](url)") }
                commentFormatButton(icon: "ic_insert_photo_24") { applyCommentFormatting(prefix: "![", suffix: "](image_url)") }
                if isGeneratingAIText {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                        .frame(width: 20, height: 20)
                } else {
                    commentFormatButton(icon: "ic_generate_ia") {
                        Task { await generateCommentTextWithAI() }
                    }
                    .disabled(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Spacer()
            }
            .frame(height: 28)

            HStack(spacing: 10) {
                MarkdownEditorTextView(
                    text: $commentDraft,
                    selectedRange: $commentSelectedRange,
                    onAutoListInsertion: handleCommentAutoListInsertion,
                    onAutoListExit: handleCommentAutoListExit
                )
                .disabled(isGeneratingAIText)
                .frame(minHeight: 44, maxHeight: 88)
                .padding(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                )

                Button {
                    Task {
                        await submitComment()
                    }
                } label: {
                    if isSubmittingComment {
                        ProgressView()
                            .progressViewStyle(.circular)
                    } else {
                        Image(systemName: "paperplane.fill")
                            .foregroundColor(.white)
                            .frame(width: 36, height: 36)
                            .background(Color("button_primary"))
                            .clipShape(Circle())
                    }
                }
                .disabled(isSubmittingComment || commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }
    @MainActor
    func submitComment() async {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmittingComment else { return }

        isSubmittingComment = true
        defer { isSubmittingComment = false }

        let baseHost = serverHost.hasSuffix("/") ? serverHost : "\(serverHost)/"
        guard let url = URL(string: "\(baseHost)db/news") else { return }

        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let createdOn = post.createdOn ?? ""
        let parentCode = planetParentCode
        let userId = "org.couchdb.user:\(username)"

        let payload: [String: Any] = [
            "docType": "message",
            "time": nowMs,
            "updatedDate": nowMs,
            "createdOn": createdOn,
            "parentCode": parentCode,
            "user": [
                "_id": userId,
                "userName": username,
                "name": username
            ],
            "viewIn": [["_id": "\(createdOn)@\(parentCode)", "section": "community"]],
            "messageType": "sync",
            "messagePlanetCode": createdOn,
            "message": trimmed,
            "images": [],
            "replyTo": post.id,
            "chat": false,
            "labels": [],
            PlanetAppIdentity.fieldName: PlanetAppIdentity.appId
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !authSessionCookie.isEmpty {
            request.setValue("AuthSession=\(authSessionCookie)", forHTTPHeaderField: "Cookie")
        }
        request.httpBody = bodyData

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                commentDraft = ""
                await fetchComments()
            }
        } catch {
        }
    }
}
