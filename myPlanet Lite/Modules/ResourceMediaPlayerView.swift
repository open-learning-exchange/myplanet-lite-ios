import AVFoundation
import AVKit
import Combine
import SwiftUI

final class ResourceMediaPlayerModel: ObservableObject {
    static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]

    @Published private(set) var speed = ResourceProgressStore.playbackSpeed
    @Published private(set) var hasFailed = false
    let player: AVPlayer
    private let progressKey: String
    private var statusObserver: AnyCancellable?
    private var timeObserver: Any?
    private var isStarted = false

    init(url: URL, progressKey: String) {
        player = AVPlayer(url: url)
        self.progressKey = progressKey
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.defaultRate = speed
        statusObserver = player.currentItem?.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in self?.handle(status) }
    }

    func setSpeed(_ value: Float) {
        speed = value
        ResourceProgressStore.playbackSpeed = value
        player.defaultRate = value
        if player.timeControlStatus != .paused { player.rate = value }
    }

    func savePosition() {
        guard let item = player.currentItem, item.status == .readyToPlay, timeObserver != nil else { return }
        ResourceProgressStore.savePlaybackPosition(
            player.currentTime().seconds, duration: item.duration.seconds, for: progressKey
        )
    }

    func stop() {
        savePosition()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        statusObserver = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func handle(_ status: AVPlayerItem.Status) {
        switch status {
        case .readyToPlay: resume()
        case .failed: hasFailed = true
        default: break
        }
    }

    private func resume() {
        guard timeObserver == nil else { return }
        let position = ResourceProgressStore.playbackPosition(for: progressKey)
        guard position > 0 else {
            beginPlayback()
            return
        }
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600)) { [weak self] _ in
            Task { @MainActor [weak self] in self?.beginPlayback() }
        }
    }

    private func beginPlayback() {
        guard timeObserver == nil, statusObserver != nil else { return }
        let interval = CMTime(seconds: 5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.savePosition() }
        }
        player.play()
    }
}

private struct ResourcePlayerController: UIViewControllerRepresentable {
    let model: ResourceMediaPlayerModel

    func makeCoordinator() -> ResourceMediaPlayerModel { model }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = model.player
        controller.speeds = []
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ResourceMediaPlayerModel) {
        coordinator.stop()
    }
}

struct ResourceMediaPlayerView: View {
    @StateObject private var model: ResourceMediaPlayerModel
    @Environment(\.scenePhase) private var scenePhase

    init(item: ResourceViewerItem) {
        _model = StateObject(wrappedValue: ResourceMediaPlayerModel(url: item.url, progressKey: item.progressKey))
    }

    var body: some View {
        Group {
            if model.hasFailed {
                ContentUnavailableView(LocalizedStringKey("resources_media_error"), systemImage: "exclamationmark.triangle")
            } else {
                ResourcePlayerController(model: model)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Picker(LocalizedStringKey("resources_playback_speed"), selection: Binding(
                        get: { model.speed }, set: { model.setSpeed($0) }
                    )) {
                        ForEach(ResourceMediaPlayerModel.speeds, id: \.self) { Text(verbatim: label($0)).tag($0) }
                    }
                } label: {
                    Text(verbatim: label(model.speed)).font(.subheadline.weight(.semibold))
                }
                .accessibilityLabel(Text(LocalizedStringKey("resources_playback_speed")))
                .accessibilityValue(Text(verbatim: label(model.speed)))
            }
        }
        .onAppear { model.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.savePosition() }
        }
        .onDisappear { model.savePosition() }
    }

    private func label(_ speed: Float) -> String { "\(speed.formatted(.number.precision(.fractionLength(0...2))))×" }
}
