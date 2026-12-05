import AppKit
import SwiftUI

struct AgentIconBadgeView: View {
    let agent: RunningAgent
    let image: NSImage?
    let size: CGFloat
    let theme: LiquidTheme

    var body: some View {
        let iconRadius = size * 0.25

        ZStack(alignment: .bottomTrailing) {
            ZStack {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: size, height: size)
                        .clipShape(RoundedRectangle(cornerRadius: iconRadius, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: iconRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    theme.accentPeriwinkle,
                                    theme.accentIris
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: size, height: size)
                        .overlay {
                            Image(systemName: agent.symbolFallback.trimmingCharacters(in: .whitespaces))
                                .font(.system(size: size * 0.44, weight: .medium))
                                .foregroundStyle(.white)
                        }
                }

                // LGBTQ 6-Color Pride Rainbow Swirling Edge Halo when task is actively executing!
                if agent.state.isExecuting {
                    PrideRainbowOrbitHalo(
                        cornerRadius: iconRadius + 2.5,
                        lineWidth: max(2.0, size * 0.062),
                        glowRadius: max(3.2, size * 0.11)
                    )
                    .frame(width: size + 5, height: size + 5)
                }
            }

            switch agent.state {
            case .running:
                EmptyView()
            case .completed:
                ZStack {
                    Circle()
                        .fill(theme.accentMint)
                        .frame(width: 12, height: 12)
                    Image(systemName: "checkmark")
                        .font(.system(size: 6.8, weight: .black))
                        .foregroundStyle(.white)
                }
                .overlay(Circle().stroke(Color.white, lineWidth: 1.2))
                .offset(x: 2.5, y: 2.5)
            case .idle:
                Circle()
                    .fill(theme.accentPeriwinkle.opacity(0.80))
                    .frame(width: 6.5, height: 6.5)
                    .overlay(Circle().stroke(theme.isDark ? Color(hex: 0x1F1F29) : Color.white, lineWidth: 1.2))
                    .offset(x: 1.5, y: 1.5)
            }
        }
    }
}

struct AgentHubTabView: View {
    @ObservedObject var monitor: AgentMonitorService
    let theme: LiquidTheme
    let onOpenAntigravityFinder: () -> Void
    let onTriggerRipple: (SIMD2<Float>) -> Void
    let onSwitchDismissPanel: () -> Void

    @State private var hoveredIdleAgent: RunningAgent? = nil

    private var activeOrCompletedAgents: [RunningAgent] {
        monitor.agents.filter { $0.state.isExecuting || $0.state.isCompleted }
    }

    private var idleAgents: [RunningAgent] {
        monitor.agents.filter { !$0.state.isExecuting && !$0.state.isCompleted }
    }

    /// Dynamic proportional density: automatically tightens vertical spacing, icon scale, and grid columns
    /// when many agents are active so everything fits cleanly at a single glance without scrolling!
    private var densityLevel: Int {
        let activeLoad = activeOrCompletedAgents.count
        let idleRows = (idleAgents.count + 3) / 4
        if activeLoad >= 4 || (activeLoad >= 3 && idleRows >= 2) || monitor.agents.count >= 9 {
            return 2 // Ultra-compact proportional fit
        } else if activeLoad >= 2 || monitor.agents.count >= 6 {
            return 1 // Balanced compact fit
        } else {
            return 0 // Spacious Airbnb default
        }
    }

    private var sectionSpacing: CGFloat {
        switch densityLevel {
        case 2: return 8
        case 1: return 10
        default: return 12
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: sectionSpacing) {
                memoryDashboardCard

                if !activeOrCompletedAgents.isEmpty {
                    activeTasksSection
                }

                runningIdleAgentsSection
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: densityLevel)
        }
    }

    // MARK: - 1. Memory Telemetry Card (Dynamically Scaled)

    private var memoryDashboardCard: some View {
        let ratio = monitor.memory.usageRatio
        let aiRatio = monitor.memory.aiShareOfTotal
        let isOverAlert = ratio >= monitor.memoryAlertThresholdRatio
        let isDense = densityLevel >= 1

        return LiquidGlassSurface(theme: theme, cornerRadius: 17, interactive: true) {
            VStack(alignment: .leading, spacing: isDense ? 8 : 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("本地统一内存")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.mutedInk)

                        RollingMemoryValueView(
                            bytes: monitor.memory.usedBytes,
                            valueFontSize: isDense ? 19.5 : 21.5,
                            unitFontSize: 11.5,
                            primaryColor: theme.primaryInk,
                            secondaryColor: theme.mutedInk
                        )

                        Text("总计 \(MemoryFormatter.format(bytes: monitor.memory.totalBytes)) · 已用 \(Int(ratio * 100))%")
                            .font(.system(size: 10.5, weight: .regular, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(theme.mutedInk)
                            .contentTransition(.numericText(value: ratio))
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(theme.accentIris)
                                .frame(width: 6, height: 6)
                            Text("AI 智能体总计")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.mutedInk)
                        }

                        RollingMemoryValueView(
                            bytes: monitor.memory.aiTotalBytes,
                            valueFontSize: isDense ? 17.5 : 19,
                            unitFontSize: 11,
                            primaryColor: theme.accentIris,
                            secondaryColor: theme.mutedInk
                        )

                        Text("\(monitor.agents.count) 个在线智能体")
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(theme.mutedInk)
                    }
                }

                GeometryReader { geo in
                    let w = geo.size.width
                    let usedW = max(8, w * CGFloat(ratio))
                    let aiW = min(usedW, max(4, w * CGFloat(aiRatio)))
                    let alertX = w * CGFloat(monitor.memoryAlertThresholdRatio)

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(theme.glassWellFill)
                            .frame(height: 7)

                        Capsule(style: .continuous)
                            .fill(
                                (isOverAlert ? theme.accentAlert : theme.accentPeriwinkle)
                                    .opacity(theme.isDark ? 0.30 : 0.28)
                            )
                            .frame(width: usedW, height: 7)
                            .animation(.spring(response: 0.5, dampingFraction: 0.82), value: ratio)

                        if monitor.memory.aiTotalBytes > 0 {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accentIris, theme.accentPeriwinkle],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: aiW, height: 7)
                                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: aiRatio)
                        }

                        RoundedRectangle(cornerRadius: 1)
                            .fill(theme.primaryInk.opacity(0.32))
                            .frame(width: 2, height: 11)
                            .offset(x: min(max(alertX - 1, 0), w - 2))
                    }
                }
                .frame(height: 10)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, isDense ? 10.5 : 13)
        }
    }

    // MARK: - 2. Executing & Just-Completed Agent Cards (Adaptive Scale)

    private var activeTasksSection: some View {
        let isUltraDense = (densityLevel >= 2)
        let cardGap: CGFloat = isUltraDense ? 5.5 : 7

        return VStack(alignment: .leading, spacing: 6.5) {
            HStack {
                Text("正在执行与近期完成")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
                Spacer()
                if monitor.completedTaskCount > 0 {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            monitor.clearAllCompleted()
                        }
                    } label: {
                        Text("清除已完成")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.accentDeepIris)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("彩虹光环代表执行中")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.mutedInk)
                }
            }
            .padding(.horizontal, 2)

            VStack(spacing: cardGap) {
                ForEach(activeOrCompletedAgents) { agent in
                    activeAgentCard(agent)
                }
            }
        }
    }

    private func activeAgentCard(_ agent: RunningAgent) -> some View {
        let isDone = agent.state.isCompleted
        let iconSize: CGFloat = densityLevel >= 2 ? 31 : (densityLevel == 1 ? 34 : 37)
        let vPad: CGFloat = densityLevel >= 2 ? 7.5 : (densityLevel == 1 ? 9 : 10.5)

        return Button {
            onTriggerRipple(SIMD2<Float>(0.5, 0.42))
            monitor.switchToAgent(agent)
            onSwitchDismissPanel()
        } label: {
            LiquidGlassSurface(
                theme: theme,
                cornerRadius: 15,
                interactive: true
            ) {
                HStack(spacing: 11) {
                    AgentIconBadgeView(
                        agent: agent,
                        image: monitor.icon(for: agent),
                        size: iconSize,
                        theme: theme
                    )

                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(agent.name)
                                .font(.system(size: densityLevel >= 2 ? 12.5 : 13, weight: .semibold))
                                .foregroundStyle(theme.primaryInk)

                            Text(agent.kind.rawValue)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(theme.secondaryInk)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(theme.glassWellFill))

                            if isDone {
                                Text("已完成")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(theme.accentMint))
                            }
                        }

                        if let task = agent.state.taskTitle {
                            Text(task)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(theme.secondaryInk)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    VStack(alignment: .trailing, spacing: 4) {
                        RollingMemoryValueView(
                            bytes: agent.memoryBytes,
                            valueFontSize: 12,
                            unitFontSize: 9.5,
                            primaryColor: theme.primaryInk,
                            secondaryColor: theme.mutedInk
                        )

                        HStack(spacing: 5) {
                            if agent.isAntigravity {
                                Button {
                                    onTriggerRipple(SIMD2<Float>(0.78, 0.42))
                                    onOpenAntigravityFinder()
                                } label: {
                                    HStack(spacing: 2.5) {
                                        Image(systemName: "folder.fill")
                                            .font(.system(size: 8.5))
                                        Text(".gemini")
                                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    }
                                    .foregroundStyle(theme.accentDeepIris)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(theme.accentSoftWash))
                                }
                                .buttonStyle(LiquidPressButtonStyle())
                            }

                            if isDone {
                                Button {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        monitor.clearCompletedState(for: agent.id)
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.mutedInk.opacity(0.75))
                                }
                                .buttonStyle(.plain)
                                .help("忽略此完成状态")
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(theme.mutedInk)
                            }
                        }
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, vPad)
            }
        }
        .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.98))
    }

    // MARK: - 3. Running Idle Agents Section (Auto-Scales 4 -> 5 Columns!)

    private var runningIdleAgentsSection: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            HStack {
                Text("已启动待命 (\(idleAgents.count))")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)

                Spacer()

                if let hovered = hoveredIdleAgent {
                    Text("\(hovered.name) · \(hovered.formattedMemory)")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.accentDeepIris)
                        .transition(.opacity)
                } else if !idleAgents.isEmpty {
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                            monitor.showCompactIconsOnlyForIdle.toggle()
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: monitor.showCompactIconsOnlyForIdle ? "square.grid.2x2" : "list.bullet")
                                .font(.system(size: 9.5))
                            Text(monitor.showCompactIconsOnlyForIdle ? "图标墙" : "列表视图")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(theme.secondaryInk)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.circleButtonFill))
                    }
                    .buttonStyle(LiquidPressButtonStyle())
                }
            }
            .padding(.horizontal, 2)

            if monitor.agents.isEmpty {
                LiquidGlassSurface(theme: theme, cornerRadius: 16, interactive: false) {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在扫描本地 AI 智能体…")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryInk)
                        Spacer()
                    }
                    .padding(14)
                }
            } else if !idleAgents.isEmpty {
                if monitor.showCompactIconsOnlyForIdle {
                    VStack(spacing: 6) {
                        ForEach(idleAgents) { agent in
                            compactIdleRow(agent)
                        }
                    }
                } else {
                    idleIconMatrixCard
                }
            }
        }
    }

    private var idleIconMatrixCard: some View {
        let useFiveCols = idleAgents.count >= 5 || densityLevel >= 2
        let colCount = useFiveCols ? 5 : 4
        let boxSize: CGFloat = useFiveCols ? 42 : 46
        let iconSize: CGFloat = useFiveCols ? 29 : 32

        return LiquidGlassSurface(theme: theme, cornerRadius: 17, interactive: false) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: colCount),
                spacing: useFiveCols ? 9 : 11
            ) {
                ForEach(idleAgents) { agent in
                    let isHovered = (hoveredIdleAgent?.id == agent.id)
                    Button {
                        onTriggerRipple(SIMD2<Float>(0.5, 0.65))
                        monitor.switchToAgent(agent)
                        onSwitchDismissPanel()
                    } label: {
                        VStack(spacing: 4.5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(isHovered ? theme.accentSoftWash : theme.glassWellFill)
                                    .frame(width: boxSize, height: boxSize)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(
                                                isHovered ? theme.accentPeriwinkle.opacity(0.65) : theme.hairline,
                                                lineWidth: 1.0
                                            )
                                    }

                                AgentIconBadgeView(
                                    agent: agent,
                                    image: monitor.icon(for: agent),
                                    size: iconSize,
                                    theme: theme
                                )
                            }
                            .scaleEffect(isHovered ? 1.06 : 1.0)
                            .animation(.interpolatingSpring(stiffness: 350, damping: 24), value: isHovered)

                            Text(agent.name)
                                .font(.system(size: useFiveCols ? 10 : 10.5, weight: isHovered ? .semibold : .regular))
                                .foregroundStyle(isHovered ? theme.primaryInk : theme.secondaryInk)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.94))
                    .onHover { inside in
                        withAnimation(.easeOut(duration: 0.14)) {
                            if inside {
                                hoveredIdleAgent = agent
                            } else if hoveredIdleAgent?.id == agent.id {
                                hoveredIdleAgent = nil
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, densityLevel >= 1 ? 10.5 : 12.5)
        }
    }

    private func compactIdleRow(_ agent: RunningAgent) -> some View {
        Button {
            onTriggerRipple(SIMD2<Float>(0.5, 0.68))
            monitor.switchToAgent(agent)
            onSwitchDismissPanel()
        } label: {
            LiquidGlassSurface(theme: theme, cornerRadius: 13, interactive: true) {
                HStack(spacing: 10) {
                    AgentIconBadgeView(
                        agent: agent,
                        image: monitor.icon(for: agent),
                        size: 26,
                        theme: theme
                    )
                    Text(agent.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.primaryInk)
                    Text(agent.kind.rawValue)
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(theme.mutedInk)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(theme.glassWellFill))
                    Spacer()
                    if agent.isAntigravity {
                        Button {
                            onOpenAntigravityFinder()
                        } label: {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.accentIris)
                        }
                        .buttonStyle(LiquidPressButtonStyle())
                    }
                    RollingMemoryValueView(
                        bytes: agent.memoryBytes,
                        valueFontSize: 11.5,
                        unitFontSize: 9.5,
                        primaryColor: theme.secondaryInk,
                        secondaryColor: theme.mutedInk
                    )
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7.5)
            }
        }
        .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.985))
    }
}
