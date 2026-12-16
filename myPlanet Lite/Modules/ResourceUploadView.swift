import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable
import AVKit
import AVFoundation

enum ResourceUploadKind: String, CaseIterable, Identifiable {
    case pdf, image, video, audio
    /// Android's capture group: take a photo, record a video or record audio in the app.
    case takePhoto, takeVideo, recordAudio
    var id: String { rawValue }

    static let fileKinds: [ResourceUploadKind] = [.pdf, .image, .video, .audio]
    static let captureKinds: [ResourceUploadKind] = [.takePhoto, .takeVideo, .recordAudio]

    var titleKey: String {
        switch self {
        case .takePhoto: return "dashboard_resources_take_photo"
        case .takeVideo: return "dashboard_resources_take_video"
        case .recordAudio: return "dashboard_resources_record_audio"
        default: return "resources_add_\(rawValue)"
        }
    }

    var iconName: String {
        switch self {
        case .pdf: return "ic_course_step_pdf_24"
        case .image: return "ic_course_step_image_24"
        case .video: return "ic_course_step_video_24"
        case .audio: return "ic_course_step_audio_24"
        case .takePhoto: return "ic_add_photo_24"
        case .takeVideo: return "ic_add_video_24"
        case .recordAudio: return "ic_add_record_24"
        }
    }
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
    @State private var showCamera = false
    @State private var showRecorder = false
    @State private var picked: PickedFile?
    // Android's upload options: image resolution, video resolution/rotation/segment, audio
    // quality/segment.
    @State private var imagePercent = 90.0
    @State private var videoInfo: MediaProcessing.VideoInfo?
    @State private var videoHeights: [Int] = []
    @State private var videoHeightIndex = 0.0
    @State private var rotation = 0
    @State private var audioInfo: MediaProcessing.AudioInfo?
    @State private var bitrates: [Int] = []
    @State private var bitrateIndex = 0.0
    @State private var segmentStart = 0.0
    @State private var segmentEnd = 0.0
    @State private var player: AVPlayer?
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
                if picked != nil { mediaOptions }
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
        .fullScreenCover(isPresented: $showCamera) {
            CameraCaptureView(captureVideo: kind == .takeVideo) { data, movieURL in
                showCamera = false
                capture(data: data, movieURL: movieURL)
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showRecorder) {
            AudioRecorderView { url in
                setPicked(PickedFile(data: Data(), fileExtension: "m4a", mimeType: "audio/mp4",
                                     displayName: url.lastPathComponent, sourceURL: url))
            }
        }
        .onAppear {
            // The capture options open the camera or recorder right away, like Android.
            guard picked == nil, kind == .takePhoto || kind == .takeVideo || kind == .recordAudio else { return }
            Task {
                // Wait for this sheet to finish appearing before presenting the camera or recorder.
                try? await Task.sleep(for: .milliseconds(450))
                if kind == .recordAudio {
                    showRecorder = true
                } else if CameraCaptureView.isAvailable {
                    showCamera = true
                } else {
                    errorKey = "resources_camera_unavailable"
                }
            }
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
        case .takePhoto, .takeVideo:
            Button {
                if CameraCaptureView.isAvailable { showCamera = true } else { errorKey = "resources_camera_unavailable" }
            } label: { pickerLabel }
        case .recordAudio:
            Button { showRecorder = true } label: { pickerLabel }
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
            guard let movie = try? await item.loadTransferable(type: PickedMovie.self) else {
                errorKey = "resources_error_read_file"; return
            }
            setPicked(PickedFile(data: Data(), fileExtension: "mp4", mimeType: "video/mp4",
                                 displayName: movie.url.lastPathComponent, sourceURL: movie.url))
        } else {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                errorKey = "resources_error_read_file"; return
            }
            setPicked(PickedFile(data: Data(), fileExtension: "jpg", mimeType: "image/jpeg", displayName: "image.jpg", image: image))
        }
    }

    private func capture(data: Data?, movieURL: URL?) {
        if let movieURL {
            setPicked(PickedFile(data: Data(), fileExtension: "mp4", mimeType: "video/mp4",
                                 displayName: "video-\(Int(Date().timeIntervalSince1970)).mp4", sourceURL: movieURL))
        } else if let data, let image = UIImage(data: data) {
            setPicked(PickedFile(data: Data(), fileExtension: "jpg", mimeType: "image/jpeg",
                                 displayName: "photo-\(Int(Date().timeIntervalSince1970)).jpg", image: image))
        }
    }

    private func loadFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        if kind == .audio {
            // Audio is re-encoded at the chosen quality, so keep a readable copy of the file.
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext.isEmpty ? "m4a" : ext)")
            guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else { errorKey = "resources_error_read_file"; return }
            errorKey = nil
            setPicked(PickedFile(data: Data(), fileExtension: "m4a", mimeType: "audio/mp4",
                                 displayName: url.lastPathComponent, sourceURL: copy))
            return
        }
        guard let data = try? Data(contentsOf: url) else { errorKey = "resources_error_read_file"; return }
        let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? (kind == .pdf ? "application/pdf" : "audio/mpeg")
        errorKey = nil
        setPicked(PickedFile(data: data, fileExtension: ext.isEmpty ? (kind == .pdf ? "pdf" : "mp3") : ext,
                             mimeType: mime, displayName: url.lastPathComponent))
    }

    private func setPicked(_ file: PickedFile) {
        if let old = picked?.sourceURL, old != file.sourceURL { try? FileManager.default.removeItem(at: old) }
        picked = file
        if title.isEmpty {
            title = (file.displayName as NSString).deletingPathExtension
        }
        player?.pause()
        player = nil
        videoInfo = nil
        audioInfo = nil
        rotation = 0
        imagePercent = 90
        guard let url = file.sourceURL else { return }
        Task { await inspect(url, isVideo: file.mimeType.hasPrefix("video")) }
    }

    private func inspect(_ url: URL, isVideo: Bool) async {
        if isVideo {
            guard let info = await MediaProcessing.videoInfo(url) else { return }
            let short = min(info.width, info.height)
            videoHeights = MediaProcessing.allowedVideoHeights(sourceHeight: short)
            videoHeightIndex = Double(videoHeights.firstIndex(of: MediaProcessing.defaultVideoHeight(sourceHeight: short)) ?? 0)
            segmentStart = 0
            segmentEnd = info.duration
            videoInfo = info
        } else {
            guard let info = await MediaProcessing.audioInfo(url) else { return }
            bitrates = MediaProcessing.allowedAudioBitrates(source: info.bitrateKbps)
            bitrateIndex = Double(max(bitrates.count - 1, 0))
            segmentStart = 0
            segmentEnd = info.duration
            audioInfo = info
        }
        player = AVPlayer(url: url)
    }

    private var selectedHeight: Int { videoHeights.isEmpty ? 480 : videoHeights[min(Int(videoHeightIndex.rounded()), videoHeights.count - 1)] }
    private var selectedBitrate: Int { bitrates.isEmpty ? 128 : bitrates[min(Int(bitrateIndex.rounded()), bitrates.count - 1)] }

    @ViewBuilder private var mediaOptions: some View {
        if let image = picked?.image {
            Section {
                let size = MediaProcessing.pixelSize(image)
                let factor = imagePercent / 100
                Text(LocalizedStringKey("dashboard_resources_image_resolution"))
                Text(String(format: String(localized: "dashboard_resources_image_resolution_preview"),
                            Int(imagePercent.rounded()), Int((size.width * factor).rounded()), Int((size.height * factor).rounded())))
                    .font(.footnote).foregroundColor(.secondary)
                Slider(value: $imagePercent, in: 40...100, step: 1)
            }
        } else if let info = videoInfo {
            Section {
                if let player {
                    // Sized to the video's own shape (after rotation), so a horizontal video
                    // stays horizontal with no black bars.
                    let turned = rotation % 180 != 0
                    let ratio = info.height > 0 && info.width > 0
                        ? CGFloat(turned ? info.height : info.width) / CGFloat(turned ? info.width : info.height) : 16 / 9
                    VideoPlayer(player: player)
                        .aspectRatio(turned ? 1 / ratio : ratio, contentMode: .fit)
                        .rotationEffect(.degrees(Double(rotation)))
                        .aspectRatio(ratio, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 320)
                        .clipped()
                }
                HStack(spacing: 24) {
                    Spacer()
                    Button { rotation = (rotation + 90) % 360 } label: {
                        Image("ic_rotate_right").resizable().renderingMode(.template).frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(LocalizedStringKey("dashboard_resources_rotate_right")))
                    Button { rotation = (rotation + 270) % 360 } label: {
                        Image("ic_rotate_left").resizable().renderingMode(.template).frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(LocalizedStringKey("dashboard_resources_rotate_left")))
                    Spacer()
                }
                Text(LocalizedStringKey("dashboard_resources_video_resolution"))
                if videoHeights.count > 1 {
                    Slider(value: $videoHeightIndex, in: 0...Double(videoHeights.count - 1), step: 1)
                }
                Text(String(format: String(localized: "dashboard_resources_video_resolution_value"), selectedHeight))
                    .font(.footnote).foregroundColor(.secondary)
                segmentControls(duration: info.duration)
                Text(String(format: String(localized: "dashboard_resources_video_size_estimate"),
                            MediaProcessing.sizeText(MediaProcessing.estimateVideoBytes(info: info, height: selectedHeight, start: segmentStart, end: segmentEnd))))
                    .font(.footnote).foregroundColor(.secondary)
            }
        } else if let info = audioInfo {
            Section {
                Text(LocalizedStringKey("dashboard_resources_audio_quality"))
                if bitrates.count > 1 {
                    Slider(value: $bitrateIndex, in: 0...Double(bitrates.count - 1), step: 1)
                }
                Text(String(format: String(localized: "dashboard_resources_audio_quality_value"), selectedBitrate))
                    .font(.footnote).foregroundColor(.secondary)
                segmentControls(duration: info.duration)
                Button {
                    guard let player else { return }
                    if player.timeControlStatus == .playing {
                        player.pause()
                    } else {
                        player.seek(to: CMTime(seconds: segmentStart, preferredTimescale: 600))
                        player.play()
                    }
                } label: {
                    Label { Text(LocalizedStringKey("dashboard_resources_audio_preview")) } icon: { Image("ic_preview_play_stop_24") }
                }
                Text(String(format: String(localized: "dashboard_resources_audio_size_estimate"),
                            MediaProcessing.sizeText(MediaProcessing.estimateAudioBytes(bitrate: selectedBitrate, seconds: segmentEnd - segmentStart))))
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
    }

    /// Android's segment RangeSlider: one bar with a start and an end handle, in 2-second steps.
    @ViewBuilder private func segmentControls(duration: Double) -> some View {
        if duration > 2 {
            Text(LocalizedStringKey("dashboard_resources_video_segment_label"))
            HStack {
                Text(String(format: String(localized: "dashboard_resources_video_segment_start"), MediaProcessing.timeText(segmentStart)))
                Spacer()
                Text(String(format: String(localized: "dashboard_resources_video_segment_end"), MediaProcessing.timeText(segmentEnd)))
            }
            .font(.footnote)
            SegmentRangeSlider(lower: $segmentStart, upper: $segmentEnd, bounds: 0...duration, step: 2) { start in
                // Like Android, the preview jumps to the new start.
                player?.seek(to: CMTime(seconds: start, preferredTimescale: 600))
            }
            Text(String(format: String(localized: "dashboard_resources_video_segment_total"), MediaProcessing.timeText(segmentEnd - segmentStart)))
                .font(.footnote).foregroundColor(.secondary)
        }
    }

    /// Applies the chosen options and returns the bytes to upload.
    private func processedData(_ file: PickedFile) async throws -> Data {
        if let image = file.image {
            guard let data = MediaProcessing.resizedJPEG(image, percent: imagePercent) else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        guard let url = file.sourceURL else { return file.data }
        let output: URL
        if file.mimeType.hasPrefix("video") {
            let end = videoInfo == nil ? 0 : segmentEnd
            output = try await MediaProcessing.exportVideo(url, height: selectedHeight, rotation: rotation, start: segmentStart, end: end)
        } else {
            let end = audioInfo == nil ? 0 : segmentEnd
            output = try await MediaProcessing.exportAudio(url, bitrate: selectedBitrate, start: segmentStart, end: end)
        }
        defer { try? FileManager.default.removeItem(at: output) }
        return try Data(contentsOf: output)
    }

    @MainActor
    private func upload() async {
        guard let picked, !isUploading else { return }
        isUploading = true
        errorKey = nil
        defer { isUploading = false }
        player?.pause()
        do {
            let data: Data
            do {
                data = try await processedData(picked)
            } catch {
                errorKey = "resources_error_read_file"
                return
            }
            try await client.upload(
                ResourceUpload(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    language: language, isDownloadable: isDownloadable,
                    data: data, fileExtension: picked.fileExtension, mimeType: picked.mimeType
                ),
                addedBy: addedBy, planetCode: planetCode, teamId: teamId
            )
            if let source = picked.sourceURL { try? FileManager.default.removeItem(at: source) }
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
    /// Video or audio kept on disk until it is exported with the chosen options.
    var sourceURL: URL? = nil
    /// A photo, resized to the chosen resolution when it is uploaded.
    var image: UIImage? = nil
}

/// One bar with two handles to pick a start and an end, like Android's Material RangeSlider.
struct SegmentRangeSlider: View {
    @Binding var lower: Double
    @Binding var upper: Double
    let bounds: ClosedRange<Double>
    var step: Double = 2
    var onLowerChanged: (Double) -> Void = { _ in }
    var tint = Color("button_primary")
    private let thumb: CGFloat = 26

    var body: some View {
        GeometryReader { geometry in
            let track = max(geometry.size.width - thumb, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.gray.opacity(0.25))
                    .frame(height: 4)
                    .padding(.horizontal, thumb / 2)
                Capsule().fill(tint)
                    .frame(width: max(position(upper, track) - position(lower, track), 0), height: 4)
                    .offset(x: position(lower, track) + thumb / 2)
                handle
                    .offset(x: position(lower, track))
                    .gesture(drag(track) { value in
                        let newValue = min(value, max(upper - step, bounds.lowerBound))
                        if newValue != lower { lower = newValue; onLowerChanged(newValue) }
                    })
                    .accessibilityElement()
                    .accessibilityLabel(Text(String(format: String(localized: "dashboard_resources_video_segment_start"),
                                                    MediaProcessing.timeText(lower))))
                    .accessibilityAdjustableAction { direction in
                        let delta = direction == .increment ? step : -step
                        lower = min(max(lower + delta, bounds.lowerBound), max(upper - step, bounds.lowerBound))
                        onLowerChanged(lower)
                    }
                handle
                    .offset(x: position(upper, track))
                    .gesture(drag(track) { value in
                        upper = max(value, min(lower + step, bounds.upperBound))
                    })
                    .accessibilityElement()
                    .accessibilityLabel(Text(String(format: String(localized: "dashboard_resources_video_segment_end"),
                                                    MediaProcessing.timeText(upper))))
                    .accessibilityAdjustableAction { direction in
                        let delta = direction == .increment ? step : -step
                        upper = max(min(upper + delta, bounds.upperBound), min(lower + step, bounds.upperBound))
                    }
            }
            .frame(maxHeight: .infinity)
            .coordinateSpace(name: "segmentRange")
        }
        .frame(height: thumb + 8)
    }

    private var handle: some View {
        Circle()
            .fill(tint)
            .frame(width: thumb, height: thumb)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .contentShape(Rectangle().inset(by: -10))
    }

    private func position(_ value: Double, _ track: CGFloat) -> CGFloat {
        let span = bounds.upperBound - bounds.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat((value - bounds.lowerBound) / span) * track
    }

    /// The drag moves a handle to the touch, snapped to `step` (the end may stop at the last second).
    private func drag(_ track: CGFloat, update: @escaping (Double) -> Void) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("segmentRange")).onChanged { gesture in
            let fraction = min(max(Double((gesture.location.x - thumb / 2) / track), 0), 1)
            let raw = bounds.lowerBound + fraction * (bounds.upperBound - bounds.lowerBound)
            let snapped = (raw / step).rounded() * step
            update(min(max(snapped, bounds.lowerBound), bounds.upperBound))
        }
    }
}
