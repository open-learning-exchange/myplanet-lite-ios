import Foundation
import AVFoundation
import UIKit
import CoreMedia

/// Resolution, quality and trimming for uploaded resources, with the same choices as Android's
/// upload dialogs (`DashboardResourcesMediaUtils`).
enum MediaProcessing {
    // MARK: Images

    /// Android scales images to 40–100 % of their size (90 % by default) and saves JPEG at 90.
    static func resizedJPEG(_ image: UIImage, percent: Double) -> Data? {
        let factor = min(max(percent / 100, 0.4), 1)
        let size = CGSize(width: max(1, (image.size.width * factor).rounded()),
                          height: max(1, (image.size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: 0.9)
    }

    static func pixelSize(_ image: UIImage) -> CGSize {
        CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    }

    // MARK: Video

    struct VideoInfo {
        let duration: Double
        /// Size as displayed, after the recorded orientation.
        let width: Int
        let height: Int
        let fileSize: Int64
    }

    static func videoInfo(_ url: URL) async -> VideoInfo? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let loaded = try? await track.load(.naturalSize, .preferredTransform),
              let duration = try? await asset.load(.duration) else { return nil }
        let oriented = CGRect(origin: .zero, size: loaded.0).applying(loaded.1)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        return VideoInfo(duration: duration.seconds, width: Int(abs(oriented.width)), height: Int(abs(oriented.height)), fileSize: size)
    }

    static func allowedVideoHeights(sourceHeight: Int) -> [Int] {
        switch sourceHeight {
        case 1080...: return [480, 576, 720, 1080]
        case 720...: return [480, 576, 720]
        case 576...: return [480, 576]
        default: return [480]
        }
    }

    static func defaultVideoHeight(sourceHeight: Int) -> Int {
        switch sourceHeight {
        case 720...: return 720
        case 576...: return 576
        default: return 480
        }
    }

    static func estimateVideoBytes(info: VideoInfo, height: Int, start: Double, end: Double) -> Int64 {
        let durationFactor = info.duration > 0 ? min(max((end - start) / info.duration, 0), 1) : 1
        let shortSide = Double(min(info.width, info.height))
        let ratio = shortSide > 0 && Double(height) < shortSide ? Double(height) / shortSide : 1
        return max(Int64(Double(info.fileSize) * ratio * ratio * durationFactor * 0.95), 64 * 1024)
    }

    /// Exports the chosen segment as MP4, rotated by `rotation` degrees (a multiple of 90) and
    /// scaled so its short side is `height` (never upscaled).
    static func exportVideo(_ url: URL, height: Int, rotation: Int, start: Double, end: Double) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (natural, preferred) = try await track.load(.naturalSize, .preferredTransform)
        let frameRate = try await track.load(.nominalFrameRate)
        let duration = try await asset.load(.duration)

        let radians = CGFloat(rotation) * .pi / 180
        var transform = preferred.concatenating(CGAffineTransform(rotationAngle: radians))
        let rotated = CGRect(origin: .zero, size: natural).applying(transform)
        let shortSide = min(abs(rotated.width), abs(rotated.height))
        let scale = shortSide > CGFloat(height) ? CGFloat(height) / shortSide : 1
        transform = transform.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let bounds = CGRect(origin: .zero, size: natural).applying(transform)
        transform = transform.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded() * 2) }

        var layerConfiguration = AVVideoCompositionLayerInstruction.Configuration(assetTrack: track)
        layerConfiguration.setTransform(transform, at: .zero)
        let instruction = AVVideoCompositionInstruction(configuration: .init(
            backgroundColor: nil,
            enablePostProcessing: true,
            layerInstructions: [AVVideoCompositionLayerInstruction(configuration: layerConfiguration)],
            requiredSourceSampleDataTrackIDs: [],
            timeRange: CMTimeRange(start: .zero, duration: duration)
        ))
        var configuration = try await AVVideoComposition.Configuration(for: asset, prototypeInstruction: nil)
        configuration.instructions = [instruction]
        configuration.renderSize = CGSize(width: even(bounds.width), height: even(bounds.height))
        configuration.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate > 0 ? frameRate.rounded() : 30))
        let composition = AVVideoComposition(configuration: configuration)

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        session.videoComposition = composition
        session.timeRange = range(start: start, end: end, duration: duration)
        session.shouldOptimizeForNetworkUse = true
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("video-\(UUID().uuidString).mp4")
        try await session.export(to: output, as: .mp4)
        return output
    }

    // MARK: Audio

    static let audioBitrates = [96, 128, 192, 320]

    struct AudioInfo {
        let duration: Double
        let bitrateKbps: Int?
    }

    static func audioInfo(_ url: URL) async -> AudioInfo? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration), duration.seconds > 0 else { return nil }
        var bitrate: Int?
        if let track = try? await asset.loadTracks(withMediaType: .audio).first,
           let rate = try? await track.load(.estimatedDataRate), rate > 0 {
            bitrate = Int(rate / 1000)
        }
        return AudioInfo(duration: duration.seconds, bitrateKbps: bitrate)
    }

    /// Android offers the bitrates up to the source's (96 kbps always), highest by default.
    static func allowedAudioBitrates(source: Int?) -> [Int] {
        let limit = source ?? 320
        return audioBitrates.filter { $0 <= limit || $0 == 96 }
    }

    static func estimateAudioBytes(bitrate: Int, seconds: Double) -> Int64 {
        max(Int64(Double(bitrate) * 1000 * seconds / 8 * 1.05), 1024)
    }

    /// Re-encodes the chosen segment as AAC (.m4a) at `bitrate` kbps, like Android's transcoder.
    static func exportAudio(_ url: URL, bitrate: Int, start: Double, end: Double) async throws -> URL {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw CocoaError(.fileReadCorruptFile) }
        let duration = try await asset.load(.duration)
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = range(start: start, end: end, duration: duration)
        let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2
        ])
        reader.add(readerOutput)

        let output = FileManager.default.temporaryDirectory.appendingPathComponent("audio-\(UUID().uuidString).m4a")
        let writer = try AVAssetWriter(outputURL: output, fileType: .m4a)
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: bitrate * 1000
        ])
        writerInput.expectsMediaDataInRealTime = false
        writer.add(writerInput)

        guard reader.startReading(), writer.startWriting() else {
            throw reader.error ?? writer.error ?? CocoaError(.fileWriteUnknown)
        }
        writer.startSession(atSourceTime: reader.timeRange.start)
        let box = AudioPump(reader: reader, output: readerOutput, input: writerInput)
        await box.run()
        if reader.status == .failed { writer.cancelWriting(); throw reader.error ?? CocoaError(.fileReadUnknown) }
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return output
    }

    private static func range(start: Double, end: Double, duration: CMTime) -> CMTimeRange {
        let total = duration.seconds
        let from = min(max(start, 0), total)
        let to = end > from ? min(end, total) : total
        return CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                           end: CMTime(seconds: to, preferredTimescale: 600))
    }

    static func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Copies decoded audio into the writer on a background queue.
private nonisolated final class AudioPump: @unchecked Sendable {
    let reader: AVAssetReader
    let output: AVAssetReaderTrackOutput
    let input: AVAssetWriterInput
    private let queue = DispatchQueue(label: "resource-audio-export")
    private var continuation: CheckedContinuation<Void, Never>?

    init(reader: AVAssetReader, output: AVAssetReaderTrackOutput, input: AVAssetWriterInput) {
        self.reader = reader; self.output = output; self.input = input
    }

    func run() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.sync { self.continuation = continuation }
            input.requestMediaDataWhenReady(on: queue) { [self] in
                pump()
            }
        }
    }

    /// Runs on `queue` only.
    private func pump() {
        while input.isReadyForMoreMediaData {
            if let buffer = output.copyNextSampleBuffer() {
                input.append(buffer)
            } else {
                input.markAsFinished()
                continuation?.resume()
                continuation = nil
                return
            }
        }
    }
}
