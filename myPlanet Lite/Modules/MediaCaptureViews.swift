import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import Combine

/// The camera, for Android's "Take photo" and "Record video" options in Resources.
struct CameraCaptureView: UIViewControllerRepresentable {
    let captureVideo: Bool
    /// The captured file: JPEG data for a photo, or a temporary movie file.
    let onCaptured: (_ data: Data?, _ movieURL: URL?) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [captureVideo ? UTType.movie.identifier : UTType.image.identifier]
        if captureVideo {
            // The camera's best 16:9 HD, like Android. `.typeMedium` recorded 480x360 (4:3): the
            // resolution slider had only 480p and horizontal videos got black bars on the sides.
            picker.videoQuality = .typeHigh
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCaptureView
        init(parent: CameraCaptureView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let movie = info[.mediaURL] as? URL {
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(movie.pathExtension.isEmpty ? "mov" : movie.pathExtension)")
                try? FileManager.default.copyItem(at: movie, to: copy)
                parent.onCaptured(nil, copy)
            } else if let image = info[.originalImage] as? UIImage {
                parent.onCaptured(image.jpegData(compressionQuality: 0.85), nil)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

/// Records audio for Android's "Record audio" option: record, stop, listen, then accept.
struct AudioRecorderView: View {
    let onAccepted: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = AudioRecorderModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()
                Text(Self.timeText(recorder.elapsed))
                    .font(.system(size: 44, weight: .light, design: .monospaced))
                Button {
                    if recorder.isRecording { recorder.stop() } else { recorder.start() }
                } label: {
                    Image(recorder.isRecording ? "ic_stop" : "ic_add_record_24")
                        .resizable().renderingMode(.template).scaledToFit()
                        .frame(width: 34, height: 34).foregroundColor(.white)
                        .frame(width: 84, height: 84)
                        .background(Circle().fill(recorder.isRecording ? Color.red : Color("button_primary")))
                }
                .disabled(recorder.permissionDenied)
                if recorder.fileURL != nil && !recorder.isRecording {
                    Button {
                        recorder.togglePlayback()
                    } label: {
                        Label {
                            Text(LocalizedStringKey("dashboard_resources_audio_preview"))
                        } icon: {
                            Image(systemName: recorder.isPlaying ? "stop.fill" : "play.fill")
                        }
                    }
                }
                if recorder.permissionDenied {
                    Text(LocalizedStringKey("resources_microphone_denied")).foregroundColor(.red).multilineTextAlignment(.center)
                }
                Spacer()
            }
            .padding()
            .navigationTitle(LocalizedStringKey("dashboard_resources_record_audio"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(LocalizedStringKey("dashboard_resources_record_audio_cancel")) {
                        recorder.discard()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey("dashboard_resources_record_audio_accept")) {
                        recorder.stop()
                        if let url = recorder.fileURL { onAccepted(url) }
                        dismiss()
                    }
                    .disabled(recorder.fileURL == nil || recorder.isRecording)
                }
            }
        }
        .onDisappear { recorder.stopPlayback() }
    }

    static func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

final class AudioRecorderModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published var isRecording = false
    @Published var isPlaying = false
    @Published var elapsed: TimeInterval = 0
    @Published var fileURL: URL?
    @Published var permissionDenied = false
    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?

    func start() {
        AVAudioApplication.requestRecordPermission { granted in
            Task { @MainActor in
                guard granted else { self.permissionDenied = true; return }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
        stopPlayback()
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("recording-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.record()
            self.recorder = recorder
            discardFile()
            fileURL = url
            isRecording = true
            elapsed = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.elapsed = self.recorder?.currentTime ?? 0
                }
            }
        } catch {
            isRecording = false
        }
    }

    func stop() {
        guard isRecording else { return }
        recorder?.stop()
        timer?.invalidate()
        timer = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func togglePlayback() {
        if isPlaying { stopPlayback(); return }
        guard let fileURL, let player = try? AVAudioPlayer(contentsOf: fileURL) else { return }
        player.delegate = self
        player.play()
        self.player = player
        isPlaying = true
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlaying = false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.isPlaying = false }
    }

    func discard() {
        stop()
        stopPlayback()
        discardFile()
    }

    private func discardFile() {
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil
    }
}
