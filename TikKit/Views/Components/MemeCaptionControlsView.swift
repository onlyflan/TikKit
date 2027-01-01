import SwiftUI

struct MemeCaptionControlsView: View {
    @Binding var caption: MemeCaptionStyle
    @State private var showStyleOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Chữ meme (tuỳ chọn, kéo trên ảnh)...", text: $caption.text)
                    .textFieldStyle(.roundedBorder)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showStyleOptions.toggle()
                    }
                } label: {
                    Image(systemName: showStyleOptions ? "slider.horizontal.2.square.on.square" : "textformat")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Tuỳ chỉnh kiểu chữ meme")
            }

            if showStyleOptions || caption.hasAnyText {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Chữ phía trên (tuỳ chọn, kiểu Meme Trên/Dưới)...", text: $caption.topText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    HStack(spacing: 8) {
                        Text("Vị trí")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        positionPresetButton("Trên", y: 0.12)
                        positionPresetButton("Giữa", y: 0.50)
                        positionPresetButton("Dưới", y: 0.88)
                    }

                    HStack(spacing: 10) {
                        Text("Màu chữ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        ForEach(StickerBorderColor.allCases) { colorOption in
                            Button {
                                caption.color = colorOption
                            } label: {
                                Circle()
                                    .fill(Color(uiColor: colorOption.uiColor))
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle()
                                            .stroke(
                                                caption.color == colorOption ? Color.accentColor : Color.gray.opacity(0.5),
                                                lineWidth: caption.color == colorOption ? 2.5 : 1
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(colorOption.rawValue)
                        }
                    }

                    HStack {
                        Text("Nền chữ")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Nền chữ", selection: $caption.backgroundStyle) {
                            ForEach(MemeCaptionBackground.allCases) { bg in
                                Text(bg.rawValue).tag(bg)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 210)
                    }

                    HStack {
                        Text("Cỡ chữ: \(Int(caption.fontSizeScale * 100))%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 96, alignment: .leading)
                        Slider(value: $caption.fontSizeScale, in: 0.7...1.5, step: 0.05)
                    }

                    HStack(spacing: 14) {
                        Toggle("IN HOA", isOn: $caption.uppercase)
                            .font(.caption)
                        Toggle("Viền chữ", isOn: $caption.hasOutline)
                            .font(.caption)
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func positionPresetButton(_ title: String, y: CGFloat) -> some View {
        let isSelected = abs(caption.verticalPosition - y) < 0.08
        return Button(title) {
            withAnimation(.easeOut(duration: 0.15)) {
                caption.verticalPosition = y
            }
        }
        .font(.caption2.bold())
        .buttonStyle(.borderedProminent)
        .tint(isSelected ? Color.accentColor : Color.secondary.opacity(0.3))
        .foregroundStyle(isSelected ? .white : .primary)
        .controlSize(.mini)
    }
}

struct DraggableCaptionOverlay: View {
    @Binding var caption: MemeCaptionStyle
    let containerSize: CGSize

    var body: some View {
        if caption.hasAnyText && containerSize.height > 20 {
            let fontSize = max(14, min(containerSize.width, containerSize.height) * 0.095) * caption.fontSizeScale

            ZStack {
                if !caption.displayTopText.isEmpty {
                    let topY = 0.11 * containerSize.height
                    styledCaptionText(caption.displayTopText, fontSize: fontSize)
                        .position(x: containerSize.width / 2.0, y: topY)
                        .allowsHitTesting(false)
                }

                if !caption.displayText.isEmpty {
                    let yPos = max(0.08, min(0.92, caption.verticalPosition)) * containerSize.height
                    styledCaptionText(caption.displayText, fontSize: fontSize)
                        .position(x: containerSize.width / 2.0, y: yPos)
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let ratio = value.location.y / max(1, containerSize.height)
                                    caption.verticalPosition = max(0.08, min(0.92, ratio))
                                }
                        )
                }
            }
        }
    }

    private func styledCaptionText(_ text: String, fontSize: CGFloat) -> some View {
        let pillBackground: Color = {
            if let uiColor = caption.backgroundStyle.uiColor {
                return Color(uiColor: uiColor)
            }
            return Color.black.opacity(0.18)
        }()

        return Text(text)
            .font(.system(size: fontSize, weight: .black))
            .multilineTextAlignment(.center)
            .foregroundStyle(Color(uiColor: caption.color.uiColor))
            .shadow(
                color: caption.hasOutline ? Color(uiColor: caption.strokeUIColor) : .clear,
                radius: caption.hasOutline ? 1.8 : 0,
                x: 1,
                y: 1
            )
            .shadow(
                color: caption.hasOutline ? Color(uiColor: caption.strokeUIColor) : .clear,
                radius: caption.hasOutline ? 1.8 : 0,
                x: -1,
                y: -1
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(pillBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
