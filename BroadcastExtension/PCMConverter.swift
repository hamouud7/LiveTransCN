import Foundation
import CoreMedia
import AudioToolbox

/// Ultra-lightweight streaming converter for ReplayKit Broadcast Upload Extension.
/// Converts `.audioApp` CMSampleBuffers (Float32 or Int16, mono/stereo, 44.1/48kHz,
/// interleaved or planar) into fixed 100ms chunks of mono little-endian Int16 PCM.
/// Keeps memory usage minimal (well under ReplayKit's ~50 MB extension limit).
final class PCMConverter {
    let targetSampleRate: Double
    private let chunkFrameCount: Int
    private var chunkBuffer: [Int16] = []
    private var resampleCursor: Double = 0

    // Lightweight local energy VAD to trigger fast turn finalization on pauses.
    private var speechActive = false
    private var silentFrameCount = 0
    private let silenceThresholdRMS: Float = 0.008
    private let silenceTriggerFrames: Int

    struct OutputChunk {
        let pcmData: Data
        let isSpeechStart: Bool
        let isSilenceEnd: Bool
        let rms: Float
    }

    init(targetSampleRate: Double = 16_000, chunkDurationMs: Double = 100) {
        self.targetSampleRate = targetSampleRate
        self.chunkFrameCount = max(320, Int((targetSampleRate * chunkDurationMs) / 1000.0))
        self.silenceTriggerFrames = Int(targetSampleRate * 0.65) // ~650ms pause -> finalize faster
        self.chunkBuffer.reserveCapacity(chunkFrameCount * 2)
    }

    func reset() {
        chunkBuffer.removeAll(keepingCapacity: true)
        resampleCursor = 0
        speechActive = false
        silentFrameCount = 0
    }

    func process(sampleBuffer: CMSampleBuffer) -> [OutputChunk] {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return []
        }

        let asbd = asbdPtr.pointee
        guard asbd.mFormatID == kAudioFormatLinearPCM else { return [] }

        let inputSampleRate = asbd.mSampleRate
        let channels = Int(max(1, asbd.mChannelsPerFrame))
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let isBigEndian = (asbd.mFormatFlags & kAudioFormatFlagIsBigEndian) != 0
        let bitsPerChannel = Int(asbd.mBitsPerChannel)

        guard inputSampleRate > 0, (bitsPerChannel == 16 || bitsPerChannel == 32) else {
            return []
        }

        let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numFrames > 0 else { return [] }

        // Extract AudioBufferList safely without retaining sample buffer memory.
        // Note: Use separate variables for `bufferListSize` and `bufferListSizeNeededOut`
        // to satisfy Swift's exclusive access rules (SE-0176).
        let allocatedSize = MemoryLayout<AudioBufferList>.size + max(0, channels - 1) * MemoryLayout<AudioBuffer>.size
        var sizeNeeded = 0
        let rawListPtr = UnsafeMutableRawPointer.allocate(
            byteCount: allocatedSize,
            alignment: max(16, MemoryLayout<AudioBufferList>.alignment)
        )
        defer { rawListPtr.deallocate() }
        let audioBufferList = rawListPtr.assumingMemoryBound(to: AudioBufferList.self)

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &sizeNeeded,
            bufferListOut: audioBufferList,
            bufferListSize: allocatedSize,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return [] }

        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
        guard !buffers.isEmpty else { return [] }

        // Downmix to mono Float32 samples in [-1, 1]
        var mono = [Float](repeating: 0, count: numFrames)

        if isNonInterleaved {
            let activeChannels = min(channels, buffers.count)
            let invChannels = 1.0 / Float(max(1, activeChannels))
            for ch in 0..<activeChannels {
                guard let dataPtr = buffers[ch].mData else { continue }
                if isFloat && bitsPerChannel == 32 {
                    let samples = dataPtr.assumingMemoryBound(to: UInt32.self)
                    let totalSamples = Int(buffers[ch].mDataByteSize) / 4
                    let count = min(numFrames, totalSamples)
                    for i in 0..<count {
                        let bits = isBigEndian ? UInt32(bigEndian: samples[i]) : UInt32(littleEndian: samples[i])
                        mono[i] += Float(bitPattern: bits) * invChannels
                    }
                } else if bitsPerChannel == 16 {
                    let samples = dataPtr.assumingMemoryBound(to: Int16.self)
                    let totalSamples = Int(buffers[ch].mDataByteSize) / 2
                    let count = min(numFrames, totalSamples)
                    for i in 0..<count {
                        let raw = isBigEndian ? Int16(bigEndian: samples[i]) : Int16(littleEndian: samples[i])
                        mono[i] += (Float(raw) / 32768.0) * invChannels
                    }
                }
            }
        } else {
            guard let dataPtr = buffers[0].mData else { return [] }
            let invChannels = 1.0 / Float(channels)
            if isFloat && bitsPerChannel == 32 {
                let samples = dataPtr.assumingMemoryBound(to: UInt32.self)
                let totalSamples = Int(buffers[0].mDataByteSize) / 4
                for i in 0..<numFrames {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        let idx = i * channels + ch
                        guard idx < totalSamples else { break }
                        let bits = isBigEndian ? UInt32(bigEndian: samples[idx]) : UInt32(littleEndian: samples[idx])
                        sum += Float(bitPattern: bits)
                    }
                    mono[i] = sum * invChannels
                }
            } else if bitsPerChannel == 16 {
                let samples = dataPtr.assumingMemoryBound(to: Int16.self)
                let totalSamples = Int(buffers[0].mDataByteSize) / 2
                for i in 0..<numFrames {
                    var sum: Float = 0
                    for ch in 0..<channels {
                        let idx = i * channels + ch
                        guard idx < totalSamples else { break }
                        let raw = isBigEndian ? Int16(bigEndian: samples[idx]) : Int16(littleEndian: samples[idx])
                        sum += Float(raw) / 32768.0
                    }
                    mono[i] = sum * invChannels
                }
            }
        }

        // Linear resample to targetSampleRate
        let ratio = inputSampleRate / targetSampleRate
        var pos = resampleCursor
        while pos < Double(numFrames) {
            let idx0 = Int(pos)
            let frac = Float(pos - Double(idx0))
            let s0 = mono[idx0]
            let s1 = (idx0 + 1 < numFrames) ? mono[idx0 + 1] : s0
            let sample = max(-1.0, min(1.0, s0 + (s1 - s0) * frac))
            let int16 = Int16((sample * 32767.0).rounded())
            chunkBuffer.append(int16)
            pos += ratio
        }
        resampleCursor = pos - Double(numFrames)

        // Emit fixed-size chunks
        var outputs: [OutputChunk] = []
        while chunkBuffer.count >= chunkFrameCount {
            let slice = Array(chunkBuffer.prefix(chunkFrameCount))
            chunkBuffer.removeFirst(chunkFrameCount)

            var sumSq: Float = 0
            for s in slice {
                let f = Float(s) / 32768.0
                sumSq += f * f
            }
            let rms = sqrt(sumSq / Float(slice.count))

            var isSpeechStart = false
            var isSilenceEnd = false
            if rms >= silenceThresholdRMS {
                if !speechActive {
                    isSpeechStart = true
                }
                speechActive = true
                silentFrameCount = 0
            } else if speechActive {
                silentFrameCount += slice.count
                if silentFrameCount >= silenceTriggerFrames {
                    speechActive = false
                    silentFrameCount = 0
                    isSilenceEnd = true
                }
            }

            let pcmData = slice.withUnsafeBufferPointer { bufferPtr -> Data in
                guard let base = bufferPtr.baseAddress else { return Data() }
                return Data(bytes: base, count: bufferPtr.count * MemoryLayout<Int16>.size)
            }
            outputs.append(OutputChunk(
                pcmData: pcmData,
                isSpeechStart: isSpeechStart,
                isSilenceEnd: isSilenceEnd,
                rms: rms
            ))
        }

        return outputs
    }
}
