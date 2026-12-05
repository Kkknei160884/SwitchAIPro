import AppKit
import SwiftUI

struct AntigravityFinderTabView: View {
    @ObservedObject var finderService: AntigravityFinderService
    let theme: LiquidTheme
    let onTriggerRipple: (SIMD2<Float>) -> Void

    @FocusState private var isOmnibarFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            airbnbPillOmnibarAndStrip
                .padding(.horizontal, 16)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    if let clipURL = finderService.clipboardDetectedURL {
                        clipboardCompactBanner(url: clipURL)
                    }

                    if !finderService.filteredProjectGroups.isEmpty {
                        projectMatchedSection
                    }

                    if !finderService.filteredStandaloneConversations.isEmpty {
                        standaloneConversationsSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = finderService.feedbackToast {
                Text(toast)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background {
                        Capsule(style: .continuous)
                            .fill(Color(hex: 0x222222, opacity: 0.92))
                    }
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: finderService.feedbackToast)
        .onAppear {
            finderService.reloadAll()
        }
    }

    // MARK: - 1. Airbnb Signature Pill Search Bar + Search Orb

    private var airbnbPillOmnibarAndStrip: some View {
        VStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: finderService.queryLooksLikePath ? "link" : "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(finderService.queryLooksLikePath ? theme.accentIris : theme.mutedInk)
                    .padding(.leading, 6)

                TextField("搜索项目与会话，或粘贴 .gemini 路径…", text: $finderService.searchOrPathQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.primaryInk)
                    .focused($isOmnibarFocused)
                    .onSubmit {
                        if finderService.queryLooksLikePath {
                            onTriggerRipple(SIMD2<Float>(0.85, 0.18))
                            finderService.jumpToCustomInput()
                        }
                    }

                if !finderService.searchOrPathQuery.isEmpty {
                    Button {
                        finderService.searchOrPathQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.mutedInk)
                    }
                    .buttonStyle(.plain)
                }

                // Airbnb circular action orb on the right of the pill bar!
                Button {
                    if finderService.queryLooksLikePath {
                        onTriggerRipple(SIMD2<Float>(0.88, 0.18))
                        finderService.jumpToCustomInput()
                    } else {
                        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity")
                        finderService.openInFinder(root)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(theme.accentIris)
                            .frame(width: 28, height: 28)
                        Image(systemName: finderService.queryLooksLikePath ? "arrow.up.right" : "folder.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.92))
                .help(finderService.queryLooksLikePath ? "在访达中打开输入的隐藏路径" : "在访达中打开 Antigravity 主目录")
            }
            .padding(.leading, 8)
            .padding(.trailing, 5)
            .padding(.vertical, 5)
            .background {
                Capsule(style: .continuous)
                    .fill(theme.glassFillElevated)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isOmnibarFocused ? theme.primaryInk.opacity(0.45) : theme.hairline,
                                lineWidth: isOmnibarFocused ? 1.4 : 1.0
                            )
                    }
                    .shadow(color: theme.cardShadowColor, radius: 5, x: 0, y: 2)
            }

            // Clean category pill strip
            HStack(spacing: 6) {
                ForEach(finderService.shortcuts) { item in
                    Button {
                        onTriggerRipple(SIMD2<Float>(0.5, 0.24))
                        finderService.openInFinder(item.url)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(theme.accentDeepIris)
                            Text(item.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.primaryInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background {
                            Capsule(style: .continuous)
                                .fill(theme.glassFill)
                                .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 1.0))
                        }
                    }
                    .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.96))
                }

                Button {
                    finderService.toggleFinderHiddenFiles()
                } label: {
                    Image(systemName: finderService.finderShowsHiddenFiles ? "eye.fill" : "eye.slash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(finderService.finderShowsHiddenFiles ? theme.accentDeepIris : theme.mutedInk)
                        .frame(width: 28, height: 27)
                        .background {
                            Circle()
                                .fill(theme.circleButtonFill)
                        }
                }
                .buttonStyle(LiquidPressButtonStyle())
                .help(finderService.finderShowsHiddenFiles ? "访达已显示隐藏文件（点击关闭）" : "切换访达显示隐藏点文件")
            }
        }
    }

    private func clipboardCompactBanner(url: URL) -> some View {
        Button {
            onTriggerRipple(SIMD2<Float>(0.5, 0.30))
            finderService.openInFinder(url)
        } label: {
            LiquidGlassSurface(theme: theme, cornerRadius: 14, interactive: true) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.accentDeepIris)
                    Text("剪贴板：\(url.lastPathComponent)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.primaryInk)
                        .lineLimit(1)
                    Spacer()
                    Text("访达定位")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.accentDeepIris)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.mutedInk)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8.5)
            }
        }
        .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.985))
    }

    // MARK: - 2. Project <-> Conversation Matched Cards

    private var projectMatchedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("项目与关联会话")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primaryInk)
                Spacer()
                Text("\(finderService.filteredProjectGroups.count) 个项目")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.mutedInk)
            }
            .padding(.horizontal, 2)

            VStack(spacing: 8) {
                ForEach(finderService.filteredProjectGroups) { group in
                    projectGroupCard(group)
                }
            }
        }
    }

    private func projectGroupCard(_ group: AntigravityProjectGroup) -> some View {
        LiquidGlassSurface(theme: theme, cornerRadius: 16, interactive: true) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(theme.accentSoftWash)
                            .frame(width: 28, height: 28)
                        Image(systemName: "folder.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.accentDeepIris)
                    }

                    Text(group.projectName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryInk)
                        .lineLimit(1)

                    if group.hasRunningConversation {
                        Circle()
                            .fill(theme.accentIris)
                            .frame(width: 6, height: 6)
                    }

                    Spacer()

                    Button {
                        onTriggerRipple(SIMD2<Float>(0.82, 0.50))
                        finderService.openInFinder(group.projectURL)
                    } label: {
                        HStack(spacing: 3.5) {
                            Text("打开项目")
                                .font(.system(size: 11, weight: .medium))
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(theme.primaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(theme.circleButtonFill))
                    }
                    .buttonStyle(LiquidPressButtonStyle())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                if !group.conversations.isEmpty {
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)
                        .padding(.horizontal, 12)

                    VStack(spacing: 0) {
                        ForEach(group.conversations) { conv in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(conv.isRunning ? theme.accentIris : theme.mutedInk.opacity(0.4))
                                    .frame(width: 5.5, height: 5.5)

                                Text(conv.title)
                                    .font(.system(size: 11.5, weight: conv.isRunning ? .medium : .regular))
                                    .foregroundStyle(conv.isRunning ? theme.primaryInk : theme.secondaryInk)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Button {
                                    onTriggerRipple(SIMD2<Float>(0.82, 0.56))
                                    finderService.openInFinder(conv.folderURL)
                                } label: {
                                    Text(conv.artifactCount > 0 ? "产物 · \(conv.artifactCount)" : "会话目录")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(theme.secondaryInk)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(theme.glassWellFill))
                                }
                                .buttonStyle(LiquidPressButtonStyle())
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - 3. Standalone Conversations List

    private var standaloneConversationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("独立文稿与问答会话")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.primaryInk)
                .padding(.horizontal, 2)

            LiquidGlassSurface(theme: theme, cornerRadius: 16, interactive: false) {
                VStack(spacing: 0) {
                    ForEach(Array(finderService.filteredStandaloneConversations.enumerated()), id: \.element.id) { index, conv in
                        if index > 0 {
                            Rectangle()
                                .fill(theme.hairline)
                                .frame(height: 1)
                                .padding(.horizontal, 12)
                        }

                        Button {
                            onTriggerRipple(SIMD2<Float>(0.75, 0.78))
                            finderService.openInFinder(conv.folderURL)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(conv.isRunning ? theme.accentIris : theme.mutedInk.opacity(0.4))
                                    .frame(width: 5.5, height: 5.5)

                                Text(conv.title)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(theme.primaryInk)
                                    .lineLimit(1)

                                Spacer()

                                if conv.artifactCount > 0 {
                                    Text("\(conv.artifactCount) 个文件")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.mutedInk)
                                }

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.mutedInk)
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 9.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(LiquidPressButtonStyle(scaleOnPress: 0.988))
                    }
                }
            }
        }
    }
}
