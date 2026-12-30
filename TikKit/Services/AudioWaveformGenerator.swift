import AVFoundation
import Foundation

enum AudioWaveformGenerator {
    static func generate(from url: URL, barCount: Int = 64) async -> [Float] {
        let count = max(16, barCount)
        return await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: url)
            guard let track = (try? await asset.loadTracks(withMediaType: .audio))?.first,
                  let reader = try? AVAssetReader(asset: asset) else {
                return Array(repeating: 0.2, count: count)
            }

            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
                AVNumberOfChannelsKey: 1
            ]

            let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else {
                return Array(repeating: 0.2, count: count)
            }
            reader.add(output)
            guard reader.startReading() else {
                return Array(repeating: 0.2, count: count)
            }

            var downsampled: [Float] = []
            var currentPeak: Float = 0
            var sampleCounter = 0
            let strideSize = 2048

            while let sampleBuffer = output.copyNextSampleBuffer() {
                if Task.isCancelled {
                    reader.cancelReading()
                    return []
                }
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
                    continue
                }
                let length = CMBlockBufferGetDataLength(blockBuffer)
                guard length > 0 else { continue }

                let floatCount = length / MemoryLayout<Float>.stride
                guard floatCount > 0 else { continue }
                var floats = [Float](repeating: 0, count: floatCount)
                let copyResult = floats.withUnsafeMutableBytes { ptr -> OSStatus in
                    guard let base = ptr.baseAddress else { return -1 }
                    return CMBlockBufferCopyDataBytes(
                        blockBuffer,
                        atOffset: 0,
                        dataLength: floatCount * MemoryLayout<Float>.stride,
                        destination: base
                    )
                }
                guard copyResult == kCMBlockBufferNoErr else { continue }

                for sample in floats {
                    let mag = abs(sample)
                    if mag.isFinite && mag > currentPeak {
                        currentPeak = mag
                    }
                    sampleCounter += 1
                    if sampleCounter >= strideSize {
                        downsampled.append(currentPeak)
                        currentPeak = 0
                        sampleCounter = 0
                    }
                }
            }
            if sampleCounter > 0 {
                downsampled.append(currentPeak)
            }

            guard !downsampled.isEmpty else {
                return Array(repeating: 0.2, count: count)
            }

            // Bucket downsampled peaks into exact barCount bars and normalize to 0.08...1.0
            var bars = [Float](repeating: 0, count: count)
            let chunkSize = Double(downsampled.count) / Double(count)
            for i in 0..<count {
                let start = Int(Double(i) * chunkSize)
                let end = min(downsampled.count, max(start + 1, Int(Double(i + 1) * chunkSize)))
                var sum: Float = 0
                for j in start..<end {
                    sum += downsampled[j]
                }
                bars[i] = sum / Float(max(1, end - start))
            }

            let maxVal = max(bars.max() ?? 1.0, 0.0001)
            return bars.map { val in
                let normalized = val / maxVal
                return min(1.0, max(0.08, normalized))
            }
        }.value
    }
}
