import AVFoundation
import SwiftUI
import UIKit

enum FilmstripThumbnailGenerator {
    static func generate(
        for videoURL: URL,
        duration: Double,
        count: Int = 10
    ) async -> [UIImage] {
        let safeDuration = max(0.2, duration)
        let targetCount = max(3, count)

        return await Task.detached(priority: .utility) {
            let asset = AVURLAsset(url: videoURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 120, height: 180)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.15, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.15, preferredTimescale: 600)

            var images: [UIImage] = []
            images.reserveCapacity(targetCount)

            for index in 0..<targetCount {
                if Task.isCancelled { return [] }
                let ratio = targetCount > 1 ? Double(index) / Double(targetCount - 1) : 0
                let seconds = min(safeDuration, max(0, ratio * safeDuration))
                let time = CMTime(seconds: seconds, preferredTimescale: 600)
                if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                    images.append(UIImage(cgImage: cgImage))
                }
            }
            return images
        }.value
    }
}

struct FilmstripRangeTrimmerView: View {
    let videoURL: URL
    let duration: Double
    @Binding var startTime: Double
    @Binding var endTime: Double
    let minDuration: Double
    let maxDuration: Double
    var playheadTime: Double? = nil
    var onSeek: ((Double) -> Void)? = nil

    @State private var thumbnails: [UIImage] = []
    @State private var dragStartAnchor: Double?
    @State private var dragEndAnchor: Double?
    @State private var lastHapticBucket: Int = -1

    private let stripHeight: CGFloat = 54
    private let handleWidth: CGFloat = 14

    private var safeDuration: Double {
        max(0.5, duration)
    }

    var body: some View {
        GeometryReader { geo in
            let usableWidth = max(1, geo.size.width - handleWidth * 2)
            let startX = handleWidth + CGFloat(clampedRatio(startTime)) * usableWidth
            let endX = handleWidth + CGFloat(clampedRatio(endTime)) * usableWidth

            ZStack(alignment: .leading) {
                // Thumbnail strip background
                HStack(spacing: 0) {
                    if thumbnails.isEmpty {
                        Color.secondary.opacity(0.18)
                    } else {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: stripHeight)
                                .clipped()
                        }
                    }
                }
                .frame(height: stripHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Dimmed excluded regions
                Color.black.opacity(0.55)
                    .frame(width: max(0, startX), height: stripHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Color.black.opacity(0.55)
                    .frame(width: max(0, geo.size.width - endX), height: stripHeight)
                    .offset(x: endX)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                // Playhead indicator
                if let playheadTime, playheadTime >= startTime, playheadTime <= endTime {
                    let playX = handleWidth + CGFloat(clampedRatio(playheadTime)) * usableWidth
                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2, height: stripHeight - 4)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .offset(x: playX - 1)
                }

                // Selected frame border
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: 2.5)
                    .frame(width: max(handleWidth * 2, endX - startX + handleWidth * 2), height: stripHeight)
                    .offset(x: startX - handleWidth)
                    .allowsHitTesting(false)

                // Start handle
                trimHandle(isLeft: true)
                    .offset(x: startX - handleWidth)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragStartAnchor == nil { dragStartAnchor = startTime }
                                let deltaSeconds = Double(value.translation.width / usableWidth) * safeDuration
                                let rawStart = (dragStartAnchor ?? startTime) + deltaSeconds
                                let maxAllowedStart = max(0, endTime - minDuration)
                                let minAllowedStart = max(0, endTime - maxDuration)
                                let updated = min(maxAllowedStart, max(minAllowedStart, rawStart))
                                startTime = updated
                                triggerLightHaptic(for: updated)
                                onSeek?(updated)
                            }
                            .onEnded { _ in
                                dragStartAnchor = nil
                            }
                    )

                // End handle
                trimHandle(isLeft: false)
                    .offset(x: endX)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragEndAnchor == nil { dragEndAnchor = endTime }
                                let deltaSeconds = Double(value.translation.width / usableWidth) * safeDuration
                                let rawEnd = (dragEndAnchor ?? endTime) + deltaSeconds
                                let minAllowedEnd = min(safeDuration, startTime + minDuration)
                                let maxAllowedEnd = min(safeDuration, startTime + maxDuration)
                                let updated = max(minAllowedEnd, min(maxAllowedEnd, rawEnd))
                                endTime = updated
                                triggerLightHaptic(for: updated)
                                onSeek?(updated)
                            }
                            .onEnded { _ in
                                dragEndAnchor = nil
                            }
                    )
            }
        }
        .frame(height: stripHeight)
        .task(id: videoURL) {
            thumbnails = await FilmstripThumbnailGenerator.generate(for: videoURL, duration: safeDuration, count: 10)
        }
    }

    private func trimHandle(isLeft: Bool) -> some View {
        ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: isLeft ? 8 : 0,
                bottomLeadingRadius: isLeft ? 8 : 0,
                bottomTrailingRadius: isLeft ? 0 : 8,
                topTrailingRadius: isLeft ? 0 : 8
            )
            .fill(Color.accentColor)
            .frame(width: handleWidth, height: stripHeight)

            Capsule()
                .fill(Color.white.opacity(0.95))
                .frame(width: 3, height: 22)
        }
        .contentShape(Rectangle().inset(by: -8))
    }

    private func clampedRatio(_ seconds: Double) -> Double {
        min(1.0, max(0.0, seconds / safeDuration))
    }

    private func triggerLightHaptic(for seconds: Double) {
        let bucket = Int((seconds * 2.0).rounded())
        if bucket != lastHapticBucket {
            lastHapticBucket = bucket
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }
}

struct FilmstripScrubberView: View {
    let videoURL: URL
    let duration: Double
    @Binding var selectedTime: Double
    let onScrub: (Double) -> Void

    @State private var thumbnails: [UIImage] = []
    @State private var lastHapticBucket: Int = -1

    private let stripHeight: CGFloat = 50

    private var safeDuration: Double {
        max(0.1, duration)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let ratio = min(1.0, max(0.0, selectedTime / safeDuration))
            let playheadX = CGFloat(ratio) * width

            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if thumbnails.isEmpty {
                        Color.secondary.opacity(0.18)
                    } else {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, image in
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: stripHeight)
                                .clipped()
                        }
                    }
                }
                .frame(height: stripHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                )

                // Playhead needle
                VStack(spacing: 0) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 10, height: 10)
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: 3, height: stripHeight - 2)
                }
                .offset(x: min(max(0, playheadX - 5), max(0, width - 10)), y: -4)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clampedX = min(max(0, value.location.x), width)
                        let newSeconds = Double(clampedX / width) * safeDuration
                        selectedTime = newSeconds
                        let bucket = Int((newSeconds * 4.0).rounded())
                        if bucket != lastHapticBucket {
                            lastHapticBucket = bucket
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        onScrub(newSeconds)
                    }
            )
        }
        .frame(height: stripHeight)
        .task(id: videoURL) {
            thumbnails = await FilmstripThumbnailGenerator.generate(for: videoURL, duration: safeDuration, count: 10)
        }
    }
}
