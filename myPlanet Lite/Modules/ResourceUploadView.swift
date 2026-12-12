import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable

enum ResourceUploadKind: String, CaseIterable, Identifiable {
    case pdf, image, video, audio
    var id: String { rawValue }
    var titleKey: String { "resources_add_\(rawValue)" }
}

/// A video picked from Photos, copied to a temporary file because videos can be too large to load
/// into memory through `Data`.
private struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("resource-upload", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent("\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Picks a file and asks for its details (title, description, language, downloadable) before
/// uploading it, like Android's upload form.
struct ResourceUploadView: View {
    let kind: ResourceUploadKind
    let client: ResourcesAPIClient
    let addedBy: String
    let planetCode: String
    let teamId: String?
    let onUploaded: () -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("app_language") private var appLanguage = "en"
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var picked: PickedFile?
    @State private var title = ""
    @State private var description = ""
    @State private var language = "English"
    @State private var isDownloadable = true
    @State private var isUploading = false
    @State private var isPreparing = false
    @State private var errorKey: String?

    /// Language names as Planet stores them, and the app language each one matches.
    private static let languages = ["English", "Spanish", "French", "Portuguese", "Arabic", "Somali", "Nepali", "Hindi"]
    private static let languageByCode = [
        "en": "English", "es": "Spanish", "fr": "French", "pt": "Portuguese",
        "ar": "Arabic", "so": "Somali", "ne": "Nepali", "hi": "Hindi"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    filePicker
                    if let picked {
                        Text(picked.displayName).font(.footnote).foregroundColor(.secondary)
                    }
                }
                Section {
                    TextField(LocalizedStringKey("resources_field_title"), text: $title)
                    TextField(LocalizedStringKey("resources_field_description"), text: $description, axis: .vertical)
                        .lineLimit(3...8)
                    Picker(LocalizedStringKey("resources_field_language"), selection: $language) {
                        ForEach(Self.languages, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle(LocalizedStringKey("resources_field_downloadable"), isOn: $isDownloadable)
                }
                if let errorKey {
                    Section { Text(LocalizedStringKey(errorKey)).foregroundColor(.red) }
                }
            }
            .navigationTitle(LocalizedStringKey(kind.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("cancel")) { dismiss() }.disabled(isUploading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isUploading {
                        ProgressView()
                    } else {
                        Button(LocalizedStringKey("resources_upload_action")) { Task { await upload() } }
                            .disabled(picked == nil || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .interactiveDismissDisabled(isUploading)
        }
        .onAppear {
            language = Self.languageByCode[appLanguage] ?? "English"
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhotoItem(item) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: importerTypes) { result in
            if case .success(let url) = result { loadFile(url) } else { errorKey = "resources_error_read_file" }
        }
    }

    @ViewBuilder private var filePicker: some View {
        switch kind {
        case .image, .video:
            PhotosPicker(selection: $photoItem, matching: kind == .image ? PHPickerFilter.images : PHPickerFilter.videos) { pickerLabel }
        case .pdf, .audio:
            Button { showFileImporter = true } label: { pickerLabel }
        }
    }

    private var pickerLabel: some View {
        HStack {
            Image(systemName: picked == nil ? "plus.circle" : "checkmark.circle.fill")
            Text(LocalizedStringKey(kind.titleKey))
            Spacer()
            if isPreparing { ProgressView() }
        }
    }

    private var importerTypes: [UTType] { kind == .pdf ? [.pdf] : [.audio] }

    private func loadPhotoItem(_ item: PhotosPickerItem) async {
        isPreparing = true
        defer { isPreparing = false }
        errorKey = nil
        if kind == .video {
            guard let movie = try? await item.loadTransferable(type: PickedMovie.self),
                  let data = try? Data(contentsOf: movie.url) else {
                errorKey = "resources_error_read_file"; return
            }
            let ext = movie.url.pathExtension.isEmpty ? "mp4" : movie.url.pathExtension.lowercased()
            let type = UTType(filenameExtension: ext)
            setPicked(PickedFile(data: data, fileExtension: ext,
                                 mimeType: type?.preferredMIMEType ?? "video/mp4",
                                 displayName: movie.url.lastPathComponent))
            try? FileManager.default.removeItem(at: movie.url)
        } else {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                errorKey = "resources_error_read_file"; return
            }
            setPicked(PickedFile(data: jpeg, fileExtension: "jpg", mimeType: "image/jpeg", displayName: "image.jpg"))
        }
    }

    private func loadFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { errorKey = "resources_error_read_file"; return }
        let ext = url.pathExtension.lowercased()
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? (kind == .pdf ? "application/pdf" : "audio/mpeg")
        errorKey = nil
        setPicked(PickedFile(data: data, fileExtension: ext.isEmpty ? (kind == .pdf ? "pdf" : "mp3") : ext,
                             mimeType: mime, displayName: url.lastPathComponent))
    }

    private func setPicked(_ file: PickedFile) {
        picked = file
        if title.isEmpty {
            title = (file.displayName as NSString).deletingPathExtension
        }
    }

    @MainActor
    private func upload() async {
        guard let picked, !isUploading else { return }
        isUploading = true
        errorKey = nil
        defer { isUploading = false }
        do {
            try await client.upload(
                ResourceUpload(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    language: language, isDownloadable: isDownloadable,
                    data: picked.data, fileExtension: picked.fileExtension, mimeType: picked.mimeType
                ),
                addedBy: addedBy, planetCode: planetCode, teamId: teamId
            )
            onUploaded()
            dismiss()
        } catch {
            errorKey = (error as? ResourcesAPIError)?.errorDescription ?? "resources_error_generic"
        }
    }
}

private struct PickedFile {
    let data: Data
    let fileExtension: String
    let mimeType: String
    let displayName: String
}
