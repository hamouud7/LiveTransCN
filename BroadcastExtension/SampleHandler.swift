import ReplayKit
import CoreMedia

/// ReplayKit Broadcast Upload Extension entry point.
/// Captures ONLY `.audioApp` (the livestream audio coming from Douyin, TikTok, Bilibili, WeChat, etc.),
/// completely ignoring video frames and the user's microphone to preserve privacy and stay far below
/// iOS's strict ~50 MB memory cap for broadcast extensions.
final class SampleHandler: RPBroadcastSampleHandler {
    private var streamClient: LiveStreamClient?
    private var pcmConverter: PCMConverter?

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let settings = SharedStore.shared.loadSettings()
        SharedStore.shared.clearLiveSegments()

        let client = LiveStreamClient(settings: settings)
        let converter = PCMConverter(targetSampleRate: client.requiredSampleRate, chunkDurationMs: 100)

        self.streamClient = client
        self.pcmConverter = converter
        client.start(settings: settings)
    }

    override func broadcastPaused() {
        pcmConverter?.reset()
    }

    override func broadcastResumed() {
        pcmConverter?.reset()
    }

    override func broadcastFinished() {
        streamClient?.stop()
        streamClient = nil
        pcmConverter?.reset()
        pcmConverter = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        // Ignore `.video` and `.audioMic` completely to save RAM & avoid picking up ambient noise.
        guard sampleBufferType == .audioApp else { return }

        autoreleasepool {
            guard let converter = pcmConverter, let client = streamClient else { return }
            let chunks = converter.process(sampleBuffer: sampleBuffer)
            for chunk in chunks {
                client.sendAudioChunk(chunk)
            }
        }
    }
}
