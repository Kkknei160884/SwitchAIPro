import AppKit
import Combine
import SwiftUI

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let state: NSVisualEffectView.State

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.isEmphasized = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

/// Native AppKit drag region (`window.performDrag(with:)`) so dragging works 100% reliably
/// in BOTH Full Panel mode and Lite 4-Icon Arc Pod mode!
struct WindowDragHandleView: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggableNSView {
        DraggableNSView()
    }

    func updateNSView(_ nsView: DraggableNSView, context: Context) {}

    final class DraggableNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// LGBTQ 6-Color Pride Rainbow Swirling Aura around App Icons during active task execution!
struct PrideRainbowOrbitHalo: View {
    let cornerRadius: CGFloat
    let lineWidth: CGFloat
    let glowRadius: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let angleDegrees = (t * 95.0).truncatingRemainder(dividingBy: 360.0)
            let breathe = 0.82 + 0.18 * sin(t * 3.2)

            let gradient = AngularGradient(
                gradient: Gradient(colors: LiquidTheme.prideRainbowColors),
                center: .center,
                angle: .degrees(angleDegrees)
            )

            ZStack {
                // Soft outer Pride rainbow bloom aura ("萦绕感")
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(gradient, lineWidth: lineWidth * 1.65)
                    .blur(radius: glowRadius)
                    .opacity(0.68 * breathe)

                // Crisp 6-color Pride silk ribbon border
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(gradient, lineWidth: lineWidth)
            }
            .allowsHitTesting(false)
        }
    }
}

/// Curved Arch Pod Shape (`圆弧形小窗`) for Lite 4-Icon Mode:
/// Full stadium rounded caps on left/right with a graceful upward arch silhouette!
struct CurvedArcPodShape: Shape {
    var archLift: CGFloat = 8.0

    func path(in rect: CGRect) -> Path {
        let r = min(rect.height * 0.46, 30.0)
        let leftCenterX = rect.minX + r
        let rightCenterX = rect.maxX - r
        let midY = rect.midY + archLift * 0.25

        var path = Path()
        // Start at top-left after cap
        path.move(to: CGPoint(x: leftCenterX, y: midY - r))

        // Top arch curve (curves gracefully upward in the middle)
        path.addQuadCurve(
            to: CGPoint(x: rightCenterX, y: midY - r),
            control: CGPoint(x: rect.midX, y: midY - r - archLift)
        )

        // Right semicircular cap
        path.addArc(
            center: CGPoint(x: rightCenterX, y: midY),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: false
        )

        // Bottom inner arch curve (matching parallel gentle arch!)
        path.addQuadCurve(
            to: CGPoint(x: leftCenterX, y: midY + r),
            control: CGPoint(x: rect.midX, y: midY + r - archLift * 0.82)
        )

        // Left semicircular cap
        path.addArc(
            center: CGPoint(x: leftCenterX, y: midY),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(270),
            clockwise: false
        )

        path.closeSubpath()
        return path
    }
}

/// Airbnb-inspired Clean Surface Card: pure surface + crisp 1pt hairline + single-tier gentle shadow lift.
struct LiquidGlassSurface<Content: View>: View {
    let theme: LiquidTheme
    var cornerRadius: CGFloat = 16
    var tintColor: Color? = nil
    var interactive: Bool = false
    @ViewBuilder var content: () -> Content

    @State private var hoverPoint: CGPoint? = nil
    @State private var isHovering: Bool = false

    var body: some View {
        content()
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)

                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(isHovering && interactive ? theme.glassFillElevated : theme.glassFill)

                    if let tintColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tintColor.opacity(theme.isDark ? 0.06 : 0.04))
                    }

                    if let pt = hoverPoint {
                        GeometryReader { _ in
                            RadialGradient(
                                colors: [
                                    theme.accentPeriwinkle.opacity(theme.isDark ? 0.09 : 0.07),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 2,
                                endRadius: 110
                            )
                            .frame(width: 220, height: 220)
                            .position(x: pt.x, y: pt.y)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .allowsHitTesting(false)
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHovering && interactive
                            ? AnyShapeStyle(theme.accentPeriwinkle.opacity(theme.isDark ? 0.38 : 0.55))
                            : AnyShapeStyle(theme.hairline),
                        lineWidth: 1.0
                    )
            }
            .shadow(
                color: theme.cardShadowColor,
                radius: isHovering && interactive ? 10 : 5,
                x: 0,
                y: isHovering && interactive ? 4 : 2
            )
            .offset(y: isHovering && interactive ? -1.0 : 0)
            .animation(.interpolatingSpring(stiffness: 340, damping: 26), value: isHovering)
            .onContinuousHover { phase in
                guard interactive else { return }
                switch phase {
                case .active(let loc):
                    hoverPoint = loc
                    if !isHovering { isHovering = true }
                case .ended:
                    hoverPoint = nil
                    isHovering = false
                }
            }
    }
}

struct LiquidPressButtonStyle: ButtonStyle {
    var scaleOnPress: CGFloat = 0.965

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scaleOnPress : 1.0)
            .animation(
                configuration.isPressed
                    ? .interpolatingSpring(stiffness: 420, damping: 29)
                    : .interpolatingSpring(stiffness: 250, damping: 24),
                value: configuration.isPressed
            )
    }
}

/// Airbnb Pill Segmented Switcher (`{rounded.full}` pill container with crisp white floating pill)
struct LiquidSegmentedPicker<Option: Identifiable & Equatable>: View {
    let theme: LiquidTheme
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> (title: String, icon: String?, badge: Int?)

    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { item in
                let info = label(item)
                let isSelected = (item == selection)

                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.76)) {
                        selection = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = info.icon {
                            Image(systemName: icon)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(isSelected ? theme.accentIris : theme.mutedInk)
                        }
                        Text(info.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        if let badge = info.badge, badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(isSelected ? .white : theme.secondaryInk)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule().fill(isSelected ? theme.accentIris : theme.hairline)
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? theme.primaryInk : theme.mutedInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 8)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(theme.glassFillElevated)
                                .overlay {
                                    Capsule(style: .continuous)
                                        .strokeBorder(theme.hairline, lineWidth: 1.0)
                                }
                                .shadow(color: theme.cardShadowColor, radius: 4, x: 0, y: 2)
                                .matchedGeometryEffect(id: "airbnbActivePill", in: pillNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.97))
            }
        }
        .padding(4)
        .background {
            Capsule(style: .continuous)
                .fill(theme.glassWellFill)
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(theme.hairline, lineWidth: 0.8)
                }
        }
    }
}

struct WakeBarLiquidSlider: View {
    let theme: LiquidTheme
    @Binding var value: Double
    let range: ClosedRange<Double>
    let accentColor: Color

    private let barCount = 32
    @State private var barEnergies: [Double] = Array(repeating: 0, count: 32)
    @State private var isDragging: Bool = false
    @State private var lastNormalized: Double? = nil
    @State private var lastDragTimestamp: TimeInterval = CACurrentMediaTime()

    private let decayTimer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    private var normalizedValue: Double {
        let span = max(range.upperBound - range.lowerBound, 0.0001)
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let height = geo.size.height
            let thumbX = CGFloat(normalizedValue) * (width - 24) + 12

            ZStack(alignment: .leading) {
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<barCount, id: \.self) { idx in
                        let barPos = Double(idx) / Double(barCount - 1)
                        let isFilled = barPos <= normalizedValue
                        let energy = barEnergies[idx]
                        let barHeight = 6.5 + energy * 11.5

                        Capsule(style: .continuous)
                            .fill(
                                isFilled
                                    ? accentColor.opacity(0.68 + energy * 0.32)
                                    : theme.mutedInk.opacity(0.18 + energy * 0.30)
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: barHeight)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: height)

                // Airbnb clean circular/pill white knob with soft border
                Circle()
                    .fill(Color.white)
                    .overlay {
                        Circle()
                            .strokeBorder(accentColor.opacity(isDragging ? 0.85 : 0.45), lineWidth: isDragging ? 2.0 : 1.2)
                    }
                    .shadow(color: Color.black.opacity(0.14), radius: isDragging ? 6 : 3, x: 0, y: 2)
                    .frame(width: isDragging ? 20 : 17, height: isDragging ? 20 : 17)
                    .position(x: thumbX, y: height * 0.5)
                    .animation(.interpolatingSpring(stiffness: 380, damping: 24), value: isDragging)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { isDragging = true }
                        let norm = min(max(Double((drag.location.x - 10) / max(width - 20, 1)), 0), 1)
                        let now = CACurrentMediaTime()
                        let dt = max(now - lastDragTimestamp, 0.004)
                        lastDragTimestamp = now

                        if let prev = lastNormalized {
                            let speed = abs(norm - prev) / dt
                            let push = min(1.0, (1.0 - exp(-speed / 1.8)) * 0.95 + 0.25)
                            let minIdx = Int(min(prev, norm) * Double(barCount - 1))
                            let maxIdx = Int(max(prev, norm) * Double(barCount - 1))
                            for i in max(0, minIdx - 1)...min(barCount - 1, maxIdx + 1) {
                                let distFactor = i >= minIdx && i <= maxIdx ? 1.0 : 0.55
                                barEnergies[i] = max(barEnergies[i], push * distFactor)
                            }
                        } else {
                            let idx = Int(norm * Double(barCount - 1))
                            if idx >= 0 && idx < barCount {
                                barEnergies[idx] = 0.85
                            }
                        }

                        lastNormalized = norm
                        value = range.lowerBound + norm * (range.upperBound - range.lowerBound)
                    }
                    .onEnded { _ in
                        isDragging = false
                        lastNormalized = nil
                    }
            )
        }
        .frame(height: 24)
        .onReceive(decayTimer) { _ in
            for i in 0..<barCount where barEnergies[i] > 0.005 {
                barEnergies[i] *= exp(-0.016 * 6.5)
                if barEnergies[i] <= 0.005 { barEnergies[i] = 0 }
            }
        }
    }
}

struct RollingMemoryValueView: View {
    let bytes: UInt64
    var valueFontSize: CGFloat = 20
    var unitFontSize: CGFloat = 11.5
    let primaryColor: Color
    let secondaryColor: Color

    var body: some View {
        let parts = MemoryFormatter.numberAndUnit(bytes: bytes)
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(String(format: "%.\(parts.decimals)f", parts.value))
                .font(.system(size: valueFontSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(primaryColor)
                .contentTransition(.numericText(value: parts.value))
                .animation(.spring(response: 0.42, dampingFraction: 0.8), value: parts.value)

            Text(parts.unit)
                .font(.system(size: unitFontSize, weight: .medium, design: .rounded))
                .foregroundStyle(secondaryColor)
        }
    }
}
