import AppKit
import SwiftUI

enum MainPanelTab: String, CaseIterable, Identifiable {
    case hub = "智能体中枢"
    case antigravityFinder = "Antigravity 访达"

    var id: String { rawValue }
}

struct MainPanelView: View {
    @ObservedObject var monitor: AgentMonitorService
    @ObservedObject var finderService: AntigravityFinderService
    @Binding var appearancePreference: AppearancePreference
    @Binding var isPinnedToDesktop: Bool
    @Binding var isLiteArcMode: Bool
    let isPanelVisible: Bool
    let onSwitchAgentCompleted: () -> Void
    let onQuitApp: () -> Void

    @Environment(\.colorScheme) private var systemColorScheme
    @State private var selectedTab: MainPanelTab = .hub
    @State private var showSettingsSheet: Bool = false
    @State private var pointerLocation: CGPoint? = nil
    @State private var rippleImpulse = RippleImpulse()

    private var effectiveIsDark: Bool {
        switch appearancePreference {
        case .system:
            return systemColorScheme == .dark
        case .light:
            return false
        case .dark:
            return true
        }
    }

    private var theme: LiquidTheme {
        LiquidTheme(isDark: effectiveIsDark)
    }

    var body: some View {
        Group {
            if isLiteArcMode {
                LiteFourIconArcPodView(
                    monitor: monitor,
                    theme: theme,
                    isPinnedToDesktop: $isPinnedToDesktop,
                    isLiteArcMode: $isLiteArcMode,
                    onSwitchAgentCompleted: onSwitchAgentCompleted
                )
            } else {
                fullPanelBody
            }
        }
        .preferredColorScheme(appearancePreference.colorScheme)
    }

    // MARK: - Full Airbnb × Soft Lavender Panel

    private var fullPanelBody: some View {
        ZStack {
            VisualEffectBlur(
                material: effectiveIsDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                state: .active
            )

            MetalMosaicRippleView(
                isDark: effectiveIsDark,
                isPanelVisible: isPanelVisible,
                activeAgentIntensity: monitor.activeTaskCount > 0 ? 0.85 : 0.22,
                pointerLocation: pointerLocation,
                impulse: rippleImpulse
            )

            WindowDragHandleView()

            VStack(spacing: 10) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 13)

                LiquidSegmentedPicker(
                    theme: theme,
                    options: MainPanelTab.allCases,
                    selection: $selectedTab
                ) { tab in
                    switch tab {
                    case .hub:
                        return ("智能体中枢", "sparkles", monitor.agents.count)
                    case .antigravityFinder:
                        return ("Antigravity 访达", "folder", finderService.clipboardDetectedURL != nil ? 1 : nil)
                    }
                }
                .padding(.horizontal, 16)

                Group {
                    switch selectedTab {
                    case .hub:
                        AgentHubTabView(
                            monitor: monitor,
                            theme: theme,
                            onOpenAntigravityFinder: {
                                triggerRipple(at: SIMD2<Float>(0.72, 0.16))
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                    selectedTab = .antigravityFinder
                                }
                            },
                            onTriggerRipple: { origin in
                                triggerRipple(at: origin)
                            },
                            onSwitchDismissPanel: onSwitchAgentCompleted
                        )
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading).combined(with: .opacity),
                            removal: .opacity
                        ))

                    case .antigravityFinder:
                        AntigravityFinderTabView(
                            finderService: finderService,
                            theme: theme,
                            onTriggerRipple: { origin in
                                triggerRipple(at: origin)
                            }
                        )
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Clean Airbnb Inline Settings Drawer Overlay (houses Refresh Interval & Alert Threshold Sliders!)
            if showSettingsSheet {
                settingsOverlayLayer
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .frame(width: 416, height: 596)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    isPinnedToDesktop ? AnyShapeStyle(theme.accentPeriwinkle.opacity(0.60)) : AnyShapeStyle(theme.hairline),
                    lineWidth: isPinnedToDesktop ? 1.3 : 1.0
                )
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                pointerLocation = pt
            case .ended:
                pointerLocation = nil
            }
        }
        .onChange(of: monitor.recentCompletionPulse) { _, _ in
            triggerRipple(at: SIMD2<Float>(0.5, 0.35))
        }
    }

    private var headerBar: some View {
        ZStack {
            WindowDragHandleView()
                .frame(height: 34)

            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [theme.accentPeriwinkle, theme.accentIris],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 29, height: 29)

                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Switch AI Pro")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                        .lineLimit(1)

                    Text(isPinnedToDesktop ? "最上层常驻 · 任意拖动" : "可拖动 · ⌃⌥Space")
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(isPinnedToDesktop ? theme.accentDeepIris : theme.mutedInk)
                        .lineLimit(1)
                }
                .allowsHitTesting(false)

                Spacer(minLength: 4)

                // 1. Always-On-Top Pin Button
                Button {
                    triggerRipple(at: SIMD2<Float>(0.68, 0.08))
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.76)) {
                        isPinnedToDesktop.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isPinnedToDesktop ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .rotationEffect(.degrees(isPinnedToDesktop ? 0 : 35))
                        Text(isPinnedToDesktop ? "已置顶" : "置顶")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(isPinnedToDesktop ? .white : theme.primaryInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background {
                        Capsule(style: .continuous)
                            .fill(isPinnedToDesktop ? theme.accentIris : theme.circleButtonFill)
                    }
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.94))
                .help(isPinnedToDesktop ? "已固定在所有任务最上层（点击取消）" : "固定在所有任务最上层，切换应用不收起")

                // 2. Lite 4-Icon Arc Mode Button
                Button {
                    if !isPinnedToDesktop {
                        isPinnedToDesktop = true
                    }
                    isLiteArcMode = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "ellipsis.rectangle")
                            .font(.system(size: 10, weight: .medium))
                        Text("Lite")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(theme.primaryInk)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(theme.circleButtonFill))
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.94))
                .help("切换为只显示 4 个核心图标的圆弧形 Lite 悬浮窗")

                // 3. Appearance Mode Cycle
                Button {
                    triggerRipple(at: SIMD2<Float>(0.86, 0.08))
                    let all = AppearancePreference.allCases
                    if let idx = all.firstIndex(of: appearancePreference) {
                        appearancePreference = all[(idx + 1) % all.count]
                    }
                } label: {
                    Image(systemName: appearancePreference.symbolName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.primaryInk)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(theme.circleButtonFill))
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.92))
                .help("外观模式：\(appearancePreference.rawValue)")

                // 4. Settings Button (Houses Refresh Interval, Alert Slider, & Quit)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                        showSettingsSheet.toggle()
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(showSettingsSheet ? .white : theme.primaryInk)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(showSettingsSheet ? theme.accentIris : theme.circleButtonFill))
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.92))
                .help("偏好设置（采样间隔、内存预警线与退出）")
            }
        }
    }

    // MARK: - Inline Settings Sheet Overlay

    private var settingsOverlayLayer: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(theme.isDark ? 0.35 : 0.14)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                        showSettingsSheet = false
                    }
                }

            LiquidGlassSurface(theme: theme, cornerRadius: 20, interactive: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("偏好设置")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.primaryInk)
                        Spacer()
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                showSettingsSheet = false
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.secondaryInk)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(theme.circleButtonFill))
                        }
                        .buttonStyle(LiquidPressButtonStyle())
                    }

                    // 1. Refresh Interval Wake-Slider
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("状态采样刷新间隔")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                            Spacer()
                            Text(String(format: "%.1f 秒", monitor.refreshInterval))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(theme.accentDeepIris)
                        }
                        WakeBarLiquidSlider(
                            theme: theme,
                            value: $monitor.refreshInterval,
                            range: 1.0...8.0,
                            accentColor: theme.accentIris
                        )
                    }

                    // 2. Memory Alert Threshold Wake-Slider
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("内存高亮预警阈值")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                            Spacer()
                            Text("\(Int(monitor.memoryAlertThresholdRatio * 100))%")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(theme.accentAlert)
                        }
                        WakeBarLiquidSlider(
                            theme: theme,
                            value: $monitor.memoryAlertThresholdRatio,
                            range: 0.50...0.95,
                            accentColor: theme.accentAlert
                        )
                    }

                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)

                    // 3. Notifications & Quick Actions
                    Toggle(isOn: $monitor.notificationsEnabled) {
                        Text("Agent 任务完成时发送系统通知")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(theme.primaryInk)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    HStack(spacing: 8) {
                        Button {
                            monitor.refreshNow()
                            finderService.reloadAll()
                            withAnimation { showSettingsSheet = false }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11))
                                Text("立即刷新")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(theme.primaryInk)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(theme.circleButtonFill))
                        }
                        .buttonStyle(LiquidPressButtonStyle())

                        Button {
                            onQuitApp()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "power")
                                    .font(.system(size: 11))
                                Text("退出应用")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .foregroundStyle(theme.accentAlert)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(theme.accentAlert.opacity(0.12)))
                        }
                        .buttonStyle(LiquidPressButtonStyle())
                    }
                }
                .padding(16)
            }
            .padding(.horizontal, 16)
            .padding(.top, 52)
        }
    }

    private func triggerRipple(at origin: SIMD2<Float>) {
        rippleImpulse.normalizedOrigin = origin
        rippleImpulse.triggerToken &+= 1
    }
}

// MARK: - Lite Mode: 4-Icon Curved Arc Pod (`只显示四个图标的圆弧形小窗`)

struct LiteFourIconArcPodView: View {
    @ObservedObject var monitor: AgentMonitorService
    let theme: LiquidTheme
    @Binding var isPinnedToDesktop: Bool
    @Binding var isLiteArcMode: Bool
    let onSwitchAgentCompleted: () -> Void

    @State private var hoveredAgent: RunningAgent? = nil

    private var topFourAgents: [RunningAgent] {
        Array(monitor.agents.prefix(4))
    }

    private func arcMetrics(index: Int, count: Int) -> (yOffset: CGFloat, angle: Double) {
        guard count > 1 else { return (-1.5, 0) }
        let normalized = (Double(index) / Double(count - 1)) * 2.0 - 1.0
        let y = CGFloat(normalized * normalized * 5.0 - 3.2)
        let deg = normalized * 3.2
        return (y, deg)
    }

    var body: some View {
        let podShape = CurvedArcPodShape(archLift: 8.5)

        ZStack {
            VisualEffectBlur(
                material: theme.isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                state: .active
            )
            .clipShape(podShape)

            podShape
                .fill(theme.stageBackground)

            WindowDragHandleView()
                .clipShape(podShape)

            HStack(spacing: 8) {
                VStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(theme.mutedInk.opacity(0.45))
                            .frame(width: 3, height: 3)
                    }
                }
                .padding(.leading, 12)
                .offset(y: 2)
                .allowsHitTesting(false)

                HStack(spacing: 9) {
                    ForEach(Array(topFourAgents.enumerated()), id: \.element.id) { idx, agent in
                        let hovered = (hoveredAgent?.id == agent.id)
                        let metrics = arcMetrics(index: idx, count: topFourAgents.count)

                        Button {
                            monitor.switchToAgent(agent)
                            onSwitchAgentCompleted()
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(hovered ? theme.accentSoftWash : theme.glassWellFill.opacity(0.75))
                                    .frame(width: 40, height: 40)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(
                                                hovered ? theme.accentPeriwinkle : theme.hairline,
                                                lineWidth: 1.0
                                            )
                                    }

                                AgentIconBadgeView(
                                    agent: agent,
                                    image: monitor.icon(for: agent),
                                    size: 29,
                                    theme: theme
                                )
                            }
                            .rotationEffect(.degrees(metrics.angle))
                            .offset(y: metrics.yOffset + (hovered ? -3.0 : 0.0))
                            .scaleEffect(hovered ? 1.10 : 1.0)
                            .animation(.interpolatingSpring(stiffness: 380, damping: 22), value: hovered)
                        }
                        .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.90))
                        .help(agentTooltip(agent))
                        .onHover { inside in
                            withAnimation(.easeOut(duration: 0.14)) {
                                if inside {
                                    hoveredAgent = agent
                                } else if hoveredAgent?.id == agent.id {
                                    hoveredAgent = nil
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                Button {
                    isLiteArcMode = false
                } label: {
                    ZStack {
                        Circle()
                            .fill(theme.circleButtonFill)
                            .frame(width: 26, height: 26)
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.primaryInk)
                    }
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.90))
                .padding(.trailing, 10)
                .offset(y: 2)
                .help("展开完整面板")
            }

            if let hovered = hoveredAgent {
                VStack {
                    Spacer()
                    Text(hovered.state.isExecuting ? "\(hovered.name) · 执行中" : "\(hovered.name) · \(hovered.formattedMemory)")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(theme.glassFillElevated.opacity(0.92)))
                        .padding(.bottom, 3)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: 256, height: 78)
        .overlay {
            podShape
                .stroke(
                    isPinnedToDesktop ? theme.accentPeriwinkle.opacity(0.55) : theme.hairline,
                    lineWidth: 1.1
                )
                .allowsHitTesting(false)
        }
    }

    private func agentTooltip(_ agent: RunningAgent) -> String {
        if let task = agent.state.taskTitle {
            return "\(agent.name) — \(task) (\(agent.formattedMemory))"
        }
        return "\(agent.name) — 内存 \(agent.formattedMemory)"
    }
}
