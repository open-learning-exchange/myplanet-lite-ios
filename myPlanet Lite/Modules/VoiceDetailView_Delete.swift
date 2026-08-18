import SwiftUI

extension VoiceDetailView {
    var canDeletePost: Bool {
        canEditPost && !post.id.isEmpty && !(post.rev?.isEmpty ?? true)
    }

    @MainActor
    func deleteCurrentVoice() async {
        guard !isDeletingVoice, canDeletePost else { return }
        isDeletingVoice = true
        defer { isDeletingVoice = false }
        do {
            _ = try await VoiceDeletionCoordinator.shared.delete(
                document: post.originalDocument,
                baseURL: serverHost,
                sessionCookie: authSessionCookie,
                client: VoiceDeletionClient()
            )
            onDelete(post)
            dismiss()
        } catch {
            deletionErrorMessage = error.localizedDescription
        }
    }
}
