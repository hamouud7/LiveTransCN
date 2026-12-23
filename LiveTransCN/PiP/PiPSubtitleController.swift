import Foundation
import Combine
import AVKit
import AVFoundation
import CoreMedia
import UIKit

/// Controls the floating Picture-in-Picture (PiP) subtitle window so Egyptian Arabic
/// translations float on top of Douyin, TikTok, Bilibili, WeChat, or any livestream app.
///
/// iOS Background Note:
/// Uses an in-memory silent audio loop (`AVAudioSessionCategoryPlayback` with `.mixWithOthers`)
/// so the main app remains alive while in PiP mode without muting or interrupting the livestream's audio.
final class PiPSubtitleController: NSObject, ObservableObject {
    @Published var isPiPActive = false
    @Published var isPiPPossible = false

    let displayLayer = AVSampleBufferDisplayLayer()

    private let renderer = SubtitleFrameRenderer()
    private var pipController: AVPictureInPictureController?
    private var silentPlayer: AVAudioPlayer?
    private var refreshTimer: Timer?

    private var lastArabic = ""
    private var lastChinese: String?
    private var lastStatus: String?
    private var lastListening = false
    private var settings: AppSettings = .default

    override init() {
        super.init()
        configureDisplayLayer()
        configurePiP()
    }

    private func configureDisplayLayer() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.clear.cgColor
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )
        if let timebase {
            CMTimebaseSetTime(timebase, time: .zero)
            CMTimebaseSetRate(timebase, rate: 1.0)
            displayLayer.controlTimebase = timebase
        }
    }

    private func configurePiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.pipController = controller
        self.isPiPPossible = true
        pushFrame()
    }

    func update(
        arabic: String,
        chinese: String?,
        statusText: String?,
        isListening: Bool,
        settings: AppSettings
    ) {
        self.lastArabic = arabic
        self.lastChinese = chinese
        self.lastStatus = statusText
        self.lastListening = isListening
        self.settings = settings
        pushFrame()
    }

    func startPiP() {
        activateSilentKeepAliveAudio()
        pushFrame()
        startKeepAliveFramePump()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.pipController?.startPictureInPicture()
        }
    }

    func stopPiP() {
        pipController?.stopPictureInPicture()
        stopKeepAliveFramePump()
        deactivateSilentAudio()
    }

    func togglePiP() {
        if isPiPActive {
            stopPiP()
        } else {
            startPiP()
        }
    }

    private func pushFrame() {
        guard let sampleBuffer = renderer.makeSampleBuffer(
            arabicText: lastArabic,
            chineseText: lastChinese,
            statusText: lastStatus,
            isListening: lastListening,
            fontSize: CGFloat(settings.pipFontSize),
            backgroundOpacity: CGFloat(settings.pipBackgroundOpacity),
            showChineseLine: settings.pipShowChineseLine
        ) else {
            return
        }

        if #available(iOS 17.0, *) {
            if displayLayer.sampleBufferRenderer.status == .failed {
                displayLayer.sampleBufferRenderer.flush()
            }
            displayLayer.sampleBufferRenderer.enqueue(sampleBuffer)
        } else {
            if displayLayer.status == .failed {
                displayLayer.flush()
            }
            displayLayer.enqueue(sampleBuffer)
        }
        pipController?.invalidatePlaybackState()
    }

    private func startKeepAliveFramePump() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.pushFrame()
        }
    }

    private func stopKeepAliveFramePump() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    // MARK: - Silent mix-with-others audio keep-alive

    private func activateSilentKeepAliveAudio() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if silentPlayer == nil {
                let wav = Self.makeSilentWAV(durationSeconds: 2.0, sampleRate: 8_000)
                let player = try AVAudioPlayer(data: wav)
                player.numberOfLoops = -1
                player.volume = 0.0
                player.prepareToPlay()
                self.silentPlayer = player
            }
            silentPlayer?.play()
        } catch {
            // Non-fatal: PiP still works while app is active even if audio session fails.
        }
    }

    private func deactivateSilentAudio() {
        silentPlayer?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private static func makeSilentWAV(durationSeconds: Double, sampleRate: UInt32) -> Data {
        let numSamples = Int(Double(sampleRate) * durationSeconds)
        let dataSize = UInt32(numSamples * 2)
        var data = Data(capacity: 44 + Int(dataSize))

        func appendASCII(_ str: String) {
            data.append(contentsOf: str.utf8)
        }
        func appendLE32(_ value: UInt32) {
            var le = value.littleEndian
            data.append(Data(bytes: &le, count: 4))
        }
        func appendLE16(_ value: UInt16) {
            var le = value.littleEndian
            data.append(Data(bytes: &le, count: 2))
        }

        appendASCII("RIFF")
        appendLE32(36 + dataSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE32(16)
        appendLE16(1) // PCM
        appendLE16(1) // mono
        appendLE32(sampleRate)
        appendLE32(sampleRate * 2)
        appendLE16(2)
        appendLE16(16)
        appendASCII("data")
        appendLE32(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }
}

extension PiPSubtitleController: AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isPiPActive = true
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async {
            self.isPiPActive = false
            self.stopKeepAliveFramePump()
            self.deactivateSilentAudio()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

extension PiPSubtitleController: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        if playing {
            pushFrame()
        }
    }

    func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {
        pushFrame()
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
