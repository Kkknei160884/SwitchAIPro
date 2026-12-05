import AppKit
import Combine
import Darwin
import Foundation
import SQLite3
@preconcurrency import UserNotifications

private struct RawProcessEntry {
    let pid: pid_t
    let ppid: pid_t
    let rssKB: UInt64
    let cpu: Double
    let args: String
    let executableName: String
}

private struct AgentSignature {
    let id: String
    let displayName: String
    let kind: AgentKind
    let symbolFallback: String
    let bundleIDs: [String]
    let appFolderNames: [String]
    let helperPathMarkers: [String]
    let cliNames: [String]
    let isAntigravity: Bool
}

@MainActor
final class AgentMonitorService: ObservableObject {
    @Published private(set) var agents: [RunningAgent] = []
    @Published private(set) var memory = SystemMemorySnapshot()
    @Published private(set) var memoryHistory: [Double] = Array(repeating: 0.45, count: 24)
    @Published private(set) var recentCompletionPulse: Int = 0
    @Published private(set) var lastCompletedBanner: String? = nil

    @Published var refreshInterval: Double = 2.5 {
        didSet {
            rescheduleTimer()
        }
    }

    @Published var memoryAlertThresholdRatio: Double = 0.80
    @Published var notificationsEnabled: Bool = true
    @Published var showCompactIconsOnlyForIdle: Bool = false

    private var timer: Timer?
    private var iconCache: [String: NSImage] = [:]
    private var previousRunningTasks: [String: String] = [:]
    private var completedStates: [String: (task: String, finishedAt: Date)] = [:]
    private var antigravityRunningConvIDs: [String: String] = [:]
    private var hasCompletedInitialScan = false

    private let workerQueue = DispatchQueue(label: "com.switchaipro.monitor", qos: .utility)

    // MARK: - Comprehensive 110+ Global & Chinese AI Agent Catalog
    // Note: Codex (`com.openai.codex`) MUST precede ChatGPT (`com.openai.chat`) because OpenAI's new
    // Codex Desktop app ships inside `/Applications/ChatGPT.app` with bundle ID `com.openai.codex`.
    private static let catalog: [AgentSignature] = [
        // 1. AI-Native IDEs & Coding Workbenches
        AgentSignature(
            id: "antigravity",
            displayName: "Antigravity",
            kind: .ide,
            symbolFallback: "sparkles.rectangle.stack.fill",
            bundleIDs: ["com.google.antigravity", "com.google.Antigravity"],
            appFolderNames: ["Antigravity.app"],
            helperPathMarkers: ["/Antigravity.app/", "antigravity/bin/language_server"],
            cliNames: ["agy"],
            isAntigravity: true
        ),
        AgentSignature(
            id: "antigravity-tools",
            displayName: "Antigravity Tools",
            kind: .desktop,
            symbolFallback: "wrench.and.screwdriver.fill",
            bundleIDs: ["com.lbjlaq.antigravity-tools"],
            appFolderNames: ["Antigravity Tools.app"],
            helperPathMarkers: ["/Antigravity Tools.app/"],
            cliNames: ["antigravity-tools"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "codex-desktop",
            displayName: "Codex",
            kind: .ide,
            symbolFallback: "terminal.fill",
            bundleIDs: ["com.openai.codex", "com.openai.sky.CUAService"],
            appFolderNames: ["Codex.app", "Codex Computer Use.app"],
            helperPathMarkers: [
                "/Codex Framework.framework/",
                "/CodexCLI.app/",
                "/Codex Computer Use.app/",
                "/Application Support/Codex",
                "codex-code-mode-host"
            ],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "cursor",
            displayName: "Cursor",
            kind: .ide,
            symbolFallback: "curlybraces.square.fill",
            bundleIDs: ["com.todesktop.230313mzl4w4u92", "com.anysphere.cursor"],
            appFolderNames: ["Cursor.app"],
            helperPathMarkers: ["/Cursor.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "windsurf",
            displayName: "Windsurf",
            kind: .ide,
            symbolFallback: "wind",
            bundleIDs: ["com.exafunction.windsurf", "com.codeium.windsurf"],
            appFolderNames: ["Windsurf.app"],
            helperPathMarkers: ["/Windsurf.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "qoder",
            displayName: "Qoder",
            kind: .ide,
            symbolFallback: "chevron.left.forwardslash.chevron.right",
            bundleIDs: ["com.alibaba.qoder", "com.qoder.ide", "ai.qoder.app"],
            appFolderNames: ["Qoder.app", "QoderWork.app"],
            helperPathMarkers: ["/Qoder.app/", "/QoderWork.app/", "/.qoder/", "/.qoderwork/"],
            cliNames: ["qoder"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "trae",
            displayName: "Trae",
            kind: .ide,
            symbolFallback: "bolt.horizontal.circle.fill",
            bundleIDs: ["com.bytedance.trae", "cn.trae.app"],
            appFolderNames: ["Trae.app", "Trae CN.app"],
            helperPathMarkers: ["/Trae.app/", "/Trae CN.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "codebuddy",
            displayName: "CodeBuddy",
            kind: .ide,
            symbolFallback: "laptopcomputer.and.iphone",
            bundleIDs: ["com.tencent.codebuddy", "com.tencent.codebuddy.ide"],
            appFolderNames: ["CodeBuddy.app"],
            helperPathMarkers: ["/CodeBuddy.app/", "/.codebuddy/"],
            cliNames: ["codebuddy"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "kiro",
            displayName: "Kiro",
            kind: .ide,
            symbolFallback: "sparkles.square.filled.on.square",
            bundleIDs: ["dev.kiro.desktop", "com.amazon.kiro"],
            appFolderNames: ["Kiro.app"],
            helperPathMarkers: ["/Kiro.app/"],
            cliNames: ["kiro"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "zed",
            displayName: "Zed",
            kind: .ide,
            symbolFallback: "bolt.square.fill",
            bundleIDs: ["dev.zed.Zed", "dev.zed.Zed-Preview"],
            appFolderNames: ["Zed.app", "Zed Preview.app"],
            helperPathMarkers: ["/Zed.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "pearai",
            displayName: "PearAI",
            kind: .ide,
            symbolFallback: "curlybraces",
            bundleIDs: ["com.pearai.pearai"],
            appFolderNames: ["PearAI.app"],
            helperPathMarkers: ["/PearAI.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "void-ide",
            displayName: "Void",
            kind: .ide,
            symbolFallback: "circle.dotted.circle.fill",
            bundleIDs: ["com.voideditor.Void"],
            appFolderNames: ["Void.app"],
            helperPathMarkers: ["/Void.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "aide-ide",
            displayName: "Aide",
            kind: .ide,
            symbolFallback: "wand.and.stars",
            bundleIDs: ["dev.codestory.aide"],
            appFolderNames: ["Aide.app"],
            helperPathMarkers: ["/Aide.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "catpaw",
            displayName: "CatPaw",
            kind: .ide,
            symbolFallback: "pawprint.fill",
            bundleIDs: ["com.sankuai.catpaw", "com.meituan.catpaw"],
            appFolderNames: ["CatPaw.app"],
            helperPathMarkers: ["/CatPaw.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "marscode",
            displayName: "MarsCode",
            kind: .ide,
            symbolFallback: "globe.asia.australia.fill",
            bundleIDs: ["com.bytedance.marscode"],
            appFolderNames: ["MarsCode.app"],
            helperPathMarkers: ["/MarsCode.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "lingma",
            displayName: "通义灵码",
            kind: .ide,
            symbolFallback: "brain",
            bundleIDs: ["com.aliyun.lingma"],
            appFolderNames: ["Lingma.app", "通义灵码.app"],
            helperPathMarkers: ["/Lingma.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "comate",
            displayName: "Baidu Comate",
            kind: .ide,
            symbolFallback: "c.circle.fill",
            bundleIDs: ["com.baidu.comate"],
            appFolderNames: ["Comate.app"],
            helperPathMarkers: ["/Comate.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "devin",
            displayName: "Devin",
            kind: .ide,
            symbolFallback: "person.crop.square.filled.and.at.rectangle",
            bundleIDs: ["ai.cognition.devin"],
            appFolderNames: ["Devin.app"],
            helperPathMarkers: ["/Devin.app/"],
            cliNames: [],
            isAntigravity: false
        ),

        // 2. Autonomous Desktop Agents, Computer-Use & Background Gateways
        AgentSignature(
            id: "muse",
            displayName: "Muse",
            kind: .desktop,
            symbolFallback: "wand.and.rays",
            bundleIDs: ["com.meta.endo", "com.muse.agent", "app.muse"],
            appFolderNames: ["Muse.app"],
            helperPathMarkers: ["/Muse.app/", "/Application Support/Muse/"],
            cliNames: ["muse-agent"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "hermes-agent",
            displayName: "Hermes Agent",
            kind: .cli,
            symbolFallback: "bolt.shield.fill",
            bundleIDs: ["com.nousresearch.hermes"],
            appFolderNames: ["Hermes.app", "Hermes Agent.app"],
            helperPathMarkers: ["/.hermes/hermes-agent/", "hermes_cli.main", "hermes-agent"],
            cliNames: ["hermes", "hermes-agent"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "openclaw",
            displayName: "OpenClaw",
            kind: .desktop,
            symbolFallback: "hand.Point.up.braille.fill",
            bundleIDs: ["ai.openclaw.app", "com.openclaw.desktop"],
            appFolderNames: ["OpenClaw.app", "AutoClaw.app", "NanoClaw.app", "PicoClaw.app"],
            helperPathMarkers: ["/OpenClaw.app/", "/.openclaw/", "openclaw", "nanoclaw", "picoclaw", "autoclaw"],
            cliNames: ["openclaw", "nanoclaw", "picoclaw", "autoclaw"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "qclaw",
            displayName: "QClaw",
            kind: .desktop,
            symbolFallback: "sparkles.tv.fill",
            bundleIDs: ["com.tencent.qclaw"],
            appFolderNames: ["QClaw.app"],
            helperPathMarkers: ["/QClaw.app/", "/.qclaw/"],
            cliNames: ["qclaw"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "workbuddy",
            displayName: "WorkBuddy",
            kind: .desktop,
            symbolFallback: "person.2.wave.2.fill",
            bundleIDs: ["com.tencent.workbuddy.mac", "com.tencent.workbuddy"],
            appFolderNames: ["WorkBuddy.app"],
            helperPathMarkers: ["/WorkBuddy.app/", "/.workbuddy/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "cua-driver",
            displayName: "CuaDriver",
            kind: .desktop,
            symbolFallback: "cursorarrow.motionlines",
            bundleIDs: ["com.trycua.driver", "ai.trycua.cua"],
            appFolderNames: ["CuaDriver.app", "Cua.app"],
            helperPathMarkers: ["/CuaDriver.app/", "/.cua-driver/", "/.cua-driver-rs/"],
            cliNames: ["cua-driver", "cua"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "manus",
            displayName: "Manus",
            kind: .desktop,
            symbolFallback: "hand.raised.fingers.spread.fill",
            bundleIDs: ["im.manus.desktop", "ai.manus.app", "com.butterfly.manus"],
            appFolderNames: ["Manus.app"],
            helperPathMarkers: ["/Manus.app/"],
            cliNames: ["manus"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "ui-tars",
            displayName: "UI-TARS",
            kind: .desktop,
            symbolFallback: "eye.square.fill",
            bundleIDs: ["com.bytedance.uitars", "com.agenttars.app"],
            appFolderNames: ["UI-TARS.app", "Agent TARS.app"],
            helperPathMarkers: ["/UI-TARS.app/", "/Agent TARS.app/", "agent-tars", "ui-tars"],
            cliNames: ["agent-tars", "ui-tars"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "goose",
            displayName: "Goose",
            kind: .desktop,
            symbolFallback: "bird.fill",
            bundleIDs: ["com.squareup.goose", "xyz.block.goose"],
            appFolderNames: ["Goose.app"],
            helperPathMarkers: ["/Goose.app/", "goose-server"],
            cliNames: ["goose"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "enconvo",
            displayName: "Enconvo",
            kind: .desktop,
            symbolFallback: "command.square.fill",
            bundleIDs: ["com.frostyeve.enconvo", "com.enconvo.app"],
            appFolderNames: ["Enconvo.app"],
            helperPathMarkers: ["/Enconvo.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "openframe",
            displayName: "OpenFrame",
            kind: .desktop,
            symbolFallback: "macwindow.on.rectangle",
            bundleIDs: ["org.openframe.prototype"],
            appFolderNames: ["OpenFrame.app"],
            helperPathMarkers: ["/OpenFrame.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "sheetagent",
            displayName: "SheetAgent",
            kind: .desktop,
            symbolFallback: "tablecells.fill",
            bundleIDs: ["ai.sheetagent.app"],
            appFolderNames: ["SheetAgent.app"],
            helperPathMarkers: ["/.sheetagent/", "sheetagent"],
            cliNames: ["sheetagent"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "screenpipe",
            displayName: "Screenpipe",
            kind: .desktop,
            symbolFallback: "record.circle.fill",
            bundleIDs: ["pi.screenpipe.app"],
            appFolderNames: ["screenpipe.app", "Screenpipe.app"],
            helperPathMarkers: ["screenpipe"],
            cliNames: ["screenpipe"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "pieces",
            displayName: "Pieces",
            kind: .desktop,
            symbolFallback: "puzzlepiece.fill",
            bundleIDs: ["com.pieces.os", "com.pieces.for.developers"],
            appFolderNames: ["Pieces.app", "Pieces OS.app"],
            helperPathMarkers: ["/Pieces.app/", "/Pieces OS.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "limitless",
            displayName: "Limitless / Rewind",
            kind: .desktop,
            symbolFallback: "clock.arrow.trianglehead.counterclockwise.rotate.90",
            bundleIDs: ["ai.limitless.desktop", "com.memoryvault.MemoryVault"],
            appFolderNames: ["Limitless.app", "Rewind.app"],
            helperPathMarkers: ["/Limitless.app/", "/Rewind.app/"],
            cliNames: [],
            isAntigravity: false
        ),

        // 3. Official Model Vendor Desktop Apps (Global & China)
        AgentSignature(
            id: "claude-desktop",
            displayName: "Claude",
            kind: .desktop,
            symbolFallback: "bubble.left.and.text.bubble.right.fill",
            bundleIDs: ["com.anthropic.claudefordesktop"],
            appFolderNames: ["Claude.app"],
            helperPathMarkers: ["/Claude.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "chatgpt",
            displayName: "ChatGPT",
            kind: .desktop,
            symbolFallback: "bubble.left.and.bubble.right.fill",
            bundleIDs: ["com.openai.chat"],
            appFolderNames: ["ChatGPT Classic.app"],
            helperPathMarkers: ["/ChatGPT Classic.app/", "ChatGPTHelper"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "gemini-desktop",
            displayName: "Gemini",
            kind: .desktop,
            symbolFallback: "sparkle",
            bundleIDs: ["com.google.GeminiMacOS"],
            appFolderNames: ["Gemini.app"],
            helperPathMarkers: ["/Gemini.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "deepseek",
            displayName: "DeepSeek",
            kind: .desktop,
            symbolFallback: "water.waves",
            bundleIDs: ["com.deepseek.dsh", "com.deepseek.chat", "ai.deepseek.app"],
            appFolderNames: ["DeepSeek Harness.app", "DeepSeek.app"],
            helperPathMarkers: ["/DeepSeek Harness.app/", "/DeepSeek.app/"],
            cliNames: ["deepseek"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "grok",
            displayName: "Grok",
            kind: .desktop,
            symbolFallback: "waveform.path.ecg.rectangle.fill",
            bundleIDs: ["com.anysphere.sand", "ai.x.grok"],
            appFolderNames: ["Grok Bot.app", "Grok.app"],
            helperPathMarkers: ["/Grok Bot.app/", "/Grok.app/", "/.grokbot/"],
            cliNames: ["grok"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "kimi",
            displayName: "Kimi",
            kind: .desktop,
            symbolFallback: "moon.stars.fill",
            bundleIDs: ["com.moonshot.kimi", "cn.moonshot.kimi"],
            appFolderNames: ["Kimi.app"],
            helperPathMarkers: ["/Kimi.app/"],
            cliNames: ["kimi"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "doubao",
            displayName: "豆包 Doubao",
            kind: .desktop,
            symbolFallback: "face.smiling.inverse",
            bundleIDs: ["com.bytedance.doubao", "com.larus.nova.desktop"],
            appFolderNames: ["Doubao.app", "豆包.app"],
            helperPathMarkers: ["/Doubao.app/", "/豆包.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "yuanbao",
            displayName: "腾讯元宝",
            kind: .desktop,
            symbolFallback: "sparkles",
            bundleIDs: ["com.tencent.yuanbao"],
            appFolderNames: ["Tencent Yuanbao.app", "腾讯元宝.app", "元宝.app"],
            helperPathMarkers: ["/腾讯元宝.app/", "/元宝.app/", "/Tencent Yuanbao.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "tongyi",
            displayName: "通义千问",
            kind: .desktop,
            symbolFallback: "cloud.bolt.fill",
            bundleIDs: ["com.alibaba.tongyi", "com.aliyun.tongyi", "com.alibaba.qwen"],
            appFolderNames: ["Tongyi.app", "通义.app", "通义千问.app", "Qwen.app"],
            helperPathMarkers: ["/通义.app/", "/通义千问.app/", "/Qwen.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "zhipu-chatglm",
            displayName: "智谱清言",
            kind: .desktop,
            symbolFallback: "lightbulb.max.fill",
            bundleIDs: ["com.zhipuai.chatglm", "cn.chatglm.app"],
            appFolderNames: ["ChatGLM.app", "智谱清言.app", "AutoGLM.app"],
            helperPathMarkers: ["/智谱清言.app/", "/AutoGLM.app/"],
            cliNames: ["autoglm"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "perplexity",
            displayName: "Perplexity",
            kind: .desktop,
            symbolFallback: "magnifyingglass.circle.fill",
            bundleIDs: ["ai.perplexity.mac"],
            appFolderNames: ["Perplexity.app"],
            helperPathMarkers: ["/Perplexity.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "poe",
            displayName: "Poe",
            kind: .desktop,
            symbolFallback: "text.bubble.fill",
            bundleIDs: ["com.quora.poe.electron"],
            appFolderNames: ["Poe.app"],
            helperPathMarkers: ["/Poe.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "ms-copilot",
            displayName: "Microsoft Copilot",
            kind: .desktop,
            symbolFallback: "infinity.circle.fill",
            bundleIDs: ["com.microsoft.copilot"],
            appFolderNames: ["Microsoft Copilot.app", "Copilot.app"],
            helperPathMarkers: ["/Microsoft Copilot.app/"],
            cliNames: ["gh-copilot"],
            isAntigravity: false
        ),

        // 4. Multi-Model Aggregators, AI Writing & Power Clients
        AgentSignature(
            id: "haiku-app",
            displayName: "Haiku",
            kind: .desktop,
            symbolFallback: "feather.fill",
            bundleIDs: ["com.haiku.writer"],
            appFolderNames: ["Haiku.app"],
            helperPathMarkers: ["/Haiku.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "cherry-studio",
            displayName: "Cherry Studio",
            kind: .desktop,
            symbolFallback: "circle.hexagongrid.fill",
            bundleIDs: ["com.kangfenmao.CherryStudio", "com.cherrystudio.app"],
            appFolderNames: ["Cherry Studio.app"],
            helperPathMarkers: ["/Cherry Studio.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "chatwise",
            displayName: "ChatWise",
            kind: .desktop,
            symbolFallback: "message.badge.waveform.fill",
            bundleIDs: ["app.chatwise"],
            appFolderNames: ["ChatWise.app"],
            helperPathMarkers: ["/ChatWise.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "deepchat",
            displayName: "DeepChat",
            kind: .desktop,
            symbolFallback: "ellipsis.message.fill",
            bundleIDs: ["com.thinkinai.deepchat", "ai.deepchat.app"],
            appFolderNames: ["DeepChat.app"],
            helperPathMarkers: ["/DeepChat.app/", "/.deepchat/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "chatbox",
            displayName: "Chatbox",
            kind: .desktop,
            symbolFallback: "tray.full.fill",
            bundleIDs: ["xyz.chatboxapp.app", "xyz.chatboxapp.ce"],
            appFolderNames: ["Chatbox.app", "Chatbox CE.app"],
            helperPathMarkers: ["/Chatbox.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "msty",
            displayName: "Msty",
            kind: .desktop,
            symbolFallback: "square.stack.3d.up.fill",
            bundleIDs: ["app.msty.studio", "com.msty.app"],
            appFolderNames: ["Msty.app"],
            helperPathMarkers: ["/Msty.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "anythingllm",
            displayName: "AnythingLLM",
            kind: .desktop,
            symbolFallback: "doc.text.magnifyingglass",
            bundleIDs: ["com.anythingllm"],
            appFolderNames: ["AnythingLLM.app"],
            helperPathMarkers: ["/AnythingLLM.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "jan-ai",
            displayName: "Jan",
            kind: .localModel,
            symbolFallback: "cube.transparent.fill",
            bundleIDs: ["jan.ai.app"],
            appFolderNames: ["Jan.app"],
            helperPathMarkers: ["/Jan.app/"],
            cliNames: ["jan"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "lobechat",
            displayName: "LobeChat",
            kind: .desktop,
            symbolFallback: "brain.head.profile",
            bundleIDs: ["com.lobehub.lobechat"],
            appFolderNames: ["LobeChat.app"],
            helperPathMarkers: ["/LobeChat.app/", "lobe-chat"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "nextchat",
            displayName: "NextChat",
            kind: .desktop,
            symbolFallback: "paperplane.circle.fill",
            bundleIDs: ["com.nextchat.desktop"],
            appFolderNames: ["NextChat.app"],
            helperPathMarkers: ["/NextChat.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "boltai",
            displayName: "BoltAI",
            kind: .desktop,
            symbolFallback: "bolt.circle.fill",
            bundleIDs: ["co.podzim.BoltAI"],
            appFolderNames: ["BoltAI.app"],
            helperPathMarkers: ["/BoltAI.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "alter-ai",
            displayName: "Alter",
            kind: .desktop,
            symbolFallback: "waveform.circle.fill",
            bundleIDs: ["com.alter.app"],
            appFolderNames: ["Alter.app"],
            helperPathMarkers: ["/Alter.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "kerlig",
            displayName: "Kerlig",
            kind: .desktop,
            symbolFallback: "pencil.and.scribble",
            bundleIDs: ["com.kerlig.app"],
            appFolderNames: ["Kerlig.app"],
            helperPathMarkers: ["/Kerlig.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "macgpt",
            displayName: "MacGPT",
            kind: .desktop,
            symbolFallback: "menubar.rectangle",
            bundleIDs: ["com.goodsnooze.MacGPT"],
            appFolderNames: ["MacGPT.app"],
            helperPathMarkers: ["/MacGPT.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "elephas",
            displayName: "Elephas",
            kind: .desktop,
            symbolFallback: "text.append",
            bundleIDs: ["com.kamban.elephas"],
            appFolderNames: ["Elephas.app"],
            helperPathMarkers: ["/Elephas.app/"],
            cliNames: [],
            isAntigravity: false
        ),

        // 5. AI-Native Browsers
        AgentSignature(
            id: "tabbit",
            displayName: "Tabbit Browser",
            kind: .desktop,
            symbolFallback: "safari.fill",
            bundleIDs: ["com.tab-browser.Tabbit"],
            appFolderNames: ["Tabbit Browser.app", "Tabbit.app"],
            helperPathMarkers: ["/Tabbit Browser.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "dia-browser",
            displayName: "Dia",
            kind: .desktop,
            symbolFallback: "globe",
            bundleIDs: ["company.thebrowser.dia"],
            appFolderNames: ["Dia.app"],
            helperPathMarkers: ["/Dia.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "comet-browser",
            displayName: "Comet",
            kind: .desktop,
            symbolFallback: "sparkles",
            bundleIDs: ["ai.perplexity.comet"],
            appFolderNames: ["Comet.app"],
            helperPathMarkers: ["/Comet.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "fellou",
            displayName: "Fellou",
            kind: .desktop,
            symbolFallback: "macwindow.badge.plus",
            bundleIDs: ["ai.fellou.browser", "ai.fellou.app"],
            appFolderNames: ["Fellou.app"],
            helperPathMarkers: ["/Fellou.app/"],
            cliNames: [],
            isAntigravity: false
        ),

        // 6. Local LLM Engines, Diffusion, Voice & Workflow Servers
        AgentSignature(
            id: "lm-studio",
            displayName: "LM Studio",
            kind: .localModel,
            symbolFallback: "cpu.fill",
            bundleIDs: ["ai.elementlabs.lmstudio"],
            appFolderNames: ["LM Studio.app"],
            helperPathMarkers: ["/LM Studio.app/", "/.lmstudio/", "llama-server"],
            cliNames: ["lms"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "ollama",
            displayName: "Ollama",
            kind: .localModel,
            symbolFallback: "shippingbox.fill",
            bundleIDs: ["com.electron.ollama"],
            appFolderNames: ["Ollama.app"],
            helperPathMarkers: ["/Ollama.app/"],
            cliNames: ["ollama"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "gpt4all",
            displayName: "GPT4All",
            kind: .localModel,
            symbolFallback: "server.rack",
            bundleIDs: ["io.gpt4all", "com.nomic.gpt4all"],
            appFolderNames: ["GPT4All.app"],
            helperPathMarkers: ["/GPT4All.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "mlx-lm",
            displayName: "MLX LM",
            kind: .localModel,
            symbolFallback: "memorychip.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["mlx_lm.server", "mlx_lm.generate", "mlx-omni-server", "vllm-mlx"],
            cliNames: ["mlx_lm"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "vllm",
            displayName: "vLLM / LiteLLM",
            kind: .localModel,
            symbolFallback: "bolt.horizontal.icloud.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["vllm.entrypoints", "litellm"],
            cliNames: ["vllm", "litellm", "koboldcpp", "local-ai", "exo"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "draw-things",
            displayName: "Draw Things",
            kind: .localModel,
            symbolFallback: "paintbrush.pointed.fill",
            bundleIDs: ["com.liuliu.draw-things"],
            appFolderNames: ["Draw Things.app"],
            helperPathMarkers: ["/Draw Things.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "diffusionbee",
            displayName: "DiffusionBee",
            kind: .localModel,
            symbolFallback: "photo.artframe",
            bundleIDs: ["com.diffusionbee.DiffusionBee"],
            appFolderNames: ["DiffusionBee.app"],
            helperPathMarkers: ["/DiffusionBee.app/"],
            cliNames: [],
            isAntigravity: false
        ),
        AgentSignature(
            id: "comfyui",
            displayName: "ComfyUI",
            kind: .localModel,
            symbolFallback: "point.3.connected.trianglepath.dotted",
            bundleIDs: ["org.comfy.comfyui"],
            appFolderNames: ["ComfyUI.app"],
            helperPathMarkers: ["/ComfyUI.app/", "ComfyUI/main.py"],
            cliNames: ["comfy"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "whisper-ai",
            displayName: "Superwhisper / MacWhisper",
            kind: .localModel,
            symbolFallback: "waveform.and.mic",
            bundleIDs: ["com.superduper.superwhisper", "com.goodsnooze.MacWhisper", "com.spokenly.app"],
            appFolderNames: ["superwhisper.app", "Superwhisper.app", "MacWhisper.app", "Spokenly.app"],
            helperPathMarkers: ["/superwhisper.app/", "/MacWhisper.app/"],
            cliNames: ["whisper-cli", "whisper-server"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "dify-n8n",
            displayName: "AI Workflow (Dify / n8n)",
            kind: .cli,
            symbolFallback: "arrow.triangle.branch",
            bundleIDs: ["io.n8n.desktop"],
            appFolderNames: ["n8n.app"],
            helperPathMarkers: ["n8n", "langflow", "flowise", "open-webui"],
            cliNames: ["n8n", "langflow", "flowise", "open-webui"],
            isAntigravity: false
        ),

        // 7. Terminal & CLI Coding Agents
        AgentSignature(
            id: "claude-cli",
            displayName: "Claude Code",
            kind: .cli,
            symbolFallback: "apple.terminal.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["/@anthropic-ai/claude-code", "/bin/claude"],
            cliNames: ["claude"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "codex-cli",
            displayName: "Codex CLI",
            kind: .cli,
            symbolFallback: "terminal",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["/@openai/codex"],
            cliNames: ["codex"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "opencode-cli",
            displayName: "OpenCode",
            kind: .cli,
            symbolFallback: "chevron.left.forwardslash.chevron.right",
            bundleIDs: ["ai.opencode.desktop"],
            appFolderNames: ["OpenCode.app"],
            helperPathMarkers: ["/OpenCode.app/", "/bin/opencode"],
            cliNames: ["opencode"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "gemini-cli",
            displayName: "Gemini CLI",
            kind: .cli,
            symbolFallback: "sparkles",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["/@google/gemini-cli"],
            cliNames: ["gemini"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "aider-cli",
            displayName: "Aider",
            kind: .cli,
            symbolFallback: "hammer.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["aider-chat"],
            cliNames: ["aider"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "crush-amp-pi",
            displayName: "Crush / Amp / Pi",
            kind: .cli,
            symbolFallback: "terminal.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["@sourcegraph/amp", "@mariozechner/pi-coding-agent"],
            cliNames: ["crush", "amp", "pi", "plandex", "mentat", "auggie"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "openhands-swe",
            displayName: "OpenHands / AutoGPT",
            kind: .cli,
            symbolFallback: "gearshape.2.fill",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["openhands", "sweagent", "autogpt", "crewai", "metagpt", "camel-ai"],
            cliNames: ["openhands", "sweagent", "autogpt", "crewai", "metagpt"],
            isAntigravity: false
        ),
        AgentSignature(
            id: "agent-reach",
            displayName: "Agent Reach",
            kind: .cli,
            symbolFallback: "antenna.radiowaves.left.and.right",
            bundleIDs: [],
            appFolderNames: [],
            helperPathMarkers: ["/.agent-reach", "agent-reach"],
            cliNames: ["agent-reach"],
            isAntigravity: false
        )
    ]

    init() {
        refreshNow()
        rescheduleTimer()
    }

    func rescheduleTimer() {
        timer?.invalidate()
        let interval = max(1.0, min(10.0, refreshInterval))
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshNow()
            }
        }
    }

    func refreshNow() {
        let runningGUIApps = NSWorkspace.shared.runningApplications.map { app in
            GUIAppSnapshot(
                pid: app.processIdentifier,
                name: app.localizedName ?? "",
                bundleID: app.bundleIdentifier,
                bundleURL: app.bundleURL,
                isTerminated: app.isTerminated
            )
        }

        workerQueue.async { [weak self] in
            guard let self else { return }
            let procMap = Self.captureProcesses()
            let sysMem = Self.readSystemMemory()
            let agyStatus = Self.readAntigravityActiveConversations()

            DispatchQueue.main.async {
                self.reconcileSnapshot(
                    guiApps: runningGUIApps,
                    processes: procMap,
                    baseSystemMemory: sysMem,
                    antigravityRunning: agyStatus
                )
            }
        }
    }

    func icon(for agent: RunningAgent) -> NSImage? {
        if let cached = iconCache[agent.id] {
            return cached
        }
        if let url = agent.bundleURL {
            let img = NSWorkspace.shared.icon(forFile: url.path)
            img.size = NSSize(width: 64, height: 64)
            iconCache[agent.id] = img
            return img
        }
        if let app = NSRunningApplication(processIdentifier: agent.primaryPID),
           let img = app.icon {
            iconCache[agent.id] = img
            return img
        }
        if let hostPID = agent.hostAppPID,
           let hostApp = NSRunningApplication(processIdentifier: hostPID),
           let img = hostApp.icon {
            iconCache[agent.id] = img
            return img
        }
        return nil
    }

    func clearCompletedState(for agentID: String) {
        completedStates.removeValue(forKey: agentID)
        if let idx = agents.firstIndex(where: { $0.id == agentID }),
           case .completed = agents[idx].state {
            agents[idx].state = .idle
        }
    }

    func clearAllCompleted() {
        completedStates.removeAll()
        lastCompletedBanner = nil
        for i in agents.indices {
            if case .completed = agents[i].state {
                agents[i].state = .idle
            }
        }
    }

    func switchToAgent(_ agent: RunningAgent) {
        clearCompletedState(for: agent.id)

        let targetPID = agent.hostAppPID ?? agent.primaryPID
        if let runningApp = NSRunningApplication(processIdentifier: targetPID), !runningApp.isTerminated {
            runningApp.unhide()
            let activated = runningApp.activate(options: [.activateAllWindows])
            if activated { return }
        }

        if let bundleID = agent.bundleIdentifier,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.unhide()
            _ = app.activate(options: [.activateAllWindows])
            return
        }

        if let url = agent.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        }
    }

    var activeTaskCount: Int {
        agents.filter { $0.state.isExecuting }.count
    }

    var completedTaskCount: Int {
        agents.filter { $0.state.isCompleted }.count
    }

    // MARK: - Snapshot Reconciliation

    private struct GUIAppSnapshot {
        let pid: pid_t
        let name: String
        let bundleID: String?
        let bundleURL: URL?
        let isTerminated: Bool
    }

    private func reconcileSnapshot(
        guiApps: [GUIAppSnapshot],
        processes: [pid_t: RawProcessEntry],
        baseSystemMemory: SystemMemorySnapshot,
        antigravityRunning: [String: String]
    ) {
        var newlyCompletedAgyTitle: String? = nil
        if hasCompletedInitialScan {
            for (convID, oldTitle) in antigravityRunningConvIDs where antigravityRunning[convID] == nil {
                newlyCompletedAgyTitle = oldTitle
            }
        }
        antigravityRunningConvIDs = antigravityRunning

        var childrenMap: [pid_t: [pid_t]] = [:]
        for proc in processes.values {
            childrenMap[proc.ppid, default: []].append(proc.pid)
        }

        func collectSubtree(root: pid_t, visited: inout Set<pid_t>) {
            guard !visited.contains(root) else { return }
            visited.insert(root)
            for child in childrenMap[root] ?? [] {
                collectSubtree(root: child, visited: &visited)
            }
        }

        let liveGUIApps = guiApps.filter { !$0.isTerminated && $0.bundleID != "com.switchaipro.macos" }
        let guiPIDMap = Dictionary(uniqueKeysWithValues: liveGUIApps.map { ($0.pid, $0) })

        func findHostGUIApp(for pid: pid_t) -> pid_t? {
            var cursor = pid
            var hops = 0
            while cursor > 1 && hops < 16 {
                if let gui = guiPIDMap[cursor], gui.bundleURL != nil {
                    return cursor
                }
                guard let proc = processes[cursor] else { break }
                cursor = proc.ppid
                hops += 1
            }
            return nil
        }

        var claimedPIDs = Set<pid_t>()
        var claimedGUIPIDs = Set<pid_t>()
        var discovered: [RunningAgent] = []

        // Pre-identify GUI PIDs that match a known Bundle ID so folder-name fallback never steals another bundle!
        var bundleToSigID: [String: String] = [:]
        for sig in Self.catalog {
            for bid in sig.bundleIDs {
                bundleToSigID[bid.lowercased()] = sig.id
            }
        }

        for sig in Self.catalog {
            var matchedPIDs = Set<pid_t>()
            var primaryPID: pid_t? = nil
            var matchedBundleID: String? = nil
            var matchedBundleURL: URL? = nil

            // 1. Match running GUI apps (Bundle ID takes strict precedence over folder name)
            for gui in liveGUIApps where !claimedGUIPIDs.contains(gui.pid) {
                let lowerBid = gui.bundleID?.lowercased()
                if let lowerBid, let ownerSig = bundleToSigID[lowerBid] {
                    if ownerSig == sig.id {
                        if primaryPID == nil {
                            primaryPID = gui.pid
                            matchedBundleID = gui.bundleID
                            matchedBundleURL = gui.bundleURL
                        }
                        claimedGUIPIDs.insert(gui.pid)
                        collectSubtree(root: gui.pid, visited: &matchedPIDs)
                    }
                    continue
                }

                let pathMatch = gui.bundleURL.map { url in
                    sig.appFolderNames.contains { url.lastPathComponent.caseInsensitiveCompare($0) == .orderedSame }
                } ?? false

                if pathMatch {
                    if primaryPID == nil {
                        primaryPID = gui.pid
                        matchedBundleID = gui.bundleID
                        matchedBundleURL = gui.bundleURL
                    }
                    claimedGUIPIDs.insert(gui.pid)
                    collectSubtree(root: gui.pid, visited: &matchedPIDs)
                }
            }

            // 2. Match helper/daemon/backend markers (e.g. llama-server, hermes_cli, Muse ChromeBridge, Codex CUA)
            for proc in processes.values where !claimedPIDs.contains(proc.pid) {
                if !sig.helperPathMarkers.isEmpty,
                   sig.helperPathMarkers.contains(where: { proc.args.localizedCaseInsensitiveContains($0) }) {
                    if primaryPID == nil {
                        primaryPID = proc.pid
                    }
                    collectSubtree(root: proc.pid, visited: &matchedPIDs)
                }
            }

            // 3. Match standalone CLI executables
            if sig.kind == .cli || primaryPID == nil {
                for proc in processes.values where !claimedPIDs.contains(proc.pid) {
                    let isDirectCLI = sig.cliNames.contains { $0.caseInsensitiveCompare(proc.executableName) == .orderedSame }
                    if isDirectCLI {
                        if primaryPID == nil {
                            primaryPID = proc.pid
                        }
                        collectSubtree(root: proc.pid, visited: &matchedPIDs)
                    }
                }
            }

            guard !matchedPIDs.isEmpty, let mainPID = primaryPID else { continue }

            let agentItem = buildRunningAgent(
                id: sig.id,
                displayName: sig.displayName,
                kind: sig.kind,
                symbolFallback: sig.symbolFallback,
                isAntigravity: sig.isAntigravity,
                mainPID: mainPID,
                matchedPIDs: matchedPIDs,
                matchedBundleID: matchedBundleID,
                matchedBundleURL: matchedBundleURL,
                appFolderNames: sig.appFolderNames,
                processes: processes,
                antigravityRunning: antigravityRunning,
                newlyCompletedAgyTitle: newlyCompletedAgyTitle,
                findHostGUIApp: findHostGUIApp
            )

            for pid in matchedPIDs { claimedPIDs.insert(pid) }
            if let agentItem {
                discovered.append(agentItem)
            }
        }

        // Tier 2: Dynamic Heuristic AI Agent Detector (catches uncommon / brand-new MCP servers, local agents, AI apps!)
        for gui in liveGUIApps where !claimedGUIPIDs.contains(gui.pid) && !claimedPIDs.contains(gui.pid) {
            guard Self.looksLikeUnlistedGUIAAgent(name: gui.name, bundleID: gui.bundleID, url: gui.bundleURL) else {
                continue
            }
            var subtree = Set<pid_t>()
            collectSubtree(root: gui.pid, visited: &subtree)
            let dynID = "dyn-gui-\(gui.bundleID ?? gui.name.lowercased())"
            if let item = buildRunningAgent(
                id: dynID,
                displayName: gui.name.isEmpty ? "AI Agent" : gui.name,
                kind: .desktop,
                symbolFallback: "sparkles",
                isAntigravity: false,
                mainPID: gui.pid,
                matchedPIDs: subtree,
                matchedBundleID: gui.bundleID,
                matchedBundleURL: gui.bundleURL,
                appFolderNames: [],
                processes: processes,
                antigravityRunning: [:],
                newlyCompletedAgyTitle: nil,
                findHostGUIApp: findHostGUIApp
            ) {
                for pid in subtree { claimedPIDs.insert(pid) }
                discovered.append(item)
            }
        }

        for proc in processes.values where !claimedPIDs.contains(proc.pid) {
            if let heuristicName = Self.detectUnlistedCLIAgent(proc: proc) {
                var subtree = Set<pid_t>()
                collectSubtree(root: proc.pid, visited: &subtree)
                let dynID = "dyn-cli-\(heuristicName.lowercased())"
                if discovered.contains(where: { $0.id == dynID }) { continue }

                if let item = buildRunningAgent(
                    id: dynID,
                    displayName: heuristicName,
                    kind: .cli,
                    symbolFallback: "terminal.fill",
                    isAntigravity: false,
                    mainPID: proc.pid,
                    matchedPIDs: subtree,
                    matchedBundleID: nil,
                    matchedBundleURL: nil,
                    appFolderNames: [],
                    processes: processes,
                    antigravityRunning: [:],
                    newlyCompletedAgyTitle: nil,
                    findHostGUIApp: findHostGUIApp
                ) {
                    for pid in subtree { claimedPIDs.insert(pid) }
                    discovered.append(item)
                }
            }
        }

        discovered.sort { a, b in
            let rankA = Self.sortPriority(for: a)
            let rankB = Self.sortPriority(for: b)
            if rankA != rankB { return rankA < rankB }
            return a.memoryBytes > b.memoryBytes
        }

        let aiSum = discovered.reduce(UInt64(0)) { $0 + $1.memoryBytes }
        var updatedMemory = baseSystemMemory
        updatedMemory.aiTotalBytes = aiSum

        self.agents = discovered
        self.memory = updatedMemory
        self.memoryHistory.append(updatedMemory.usageRatio)
        if self.memoryHistory.count > 28 {
            self.memoryHistory.removeFirst(self.memoryHistory.count - 28)
        }
        self.hasCompletedInitialScan = true
    }

    private func buildRunningAgent(
        id: String,
        displayName: String,
        kind: AgentKind,
        symbolFallback: String,
        isAntigravity: Bool,
        mainPID: pid_t,
        matchedPIDs: Set<pid_t>,
        matchedBundleID: String?,
        matchedBundleURL: URL?,
        appFolderNames: [String],
        processes: [pid_t: RawProcessEntry],
        antigravityRunning: [String: String],
        newlyCompletedAgyTitle: String?,
        findHostGUIApp: (pid_t) -> pid_t?
    ) -> RunningAgent? {
        var totalRSSKB: UInt64 = 0
        var totalCPU: Double = 0.0
        var extraModelHint: String? = nil

        for pid in matchedPIDs {
            if let p = processes[pid] {
                totalRSSKB += p.rssKB
                totalCPU += p.cpu
                if id == "lm-studio" && p.args.contains("llama-server") {
                    extraModelHint = Self.extractModelHint(from: p.args) ?? "本地模型驻留 (llama-server)"
                } else if id == "hermes-agent" && p.args.contains("gateway") {
                    extraModelHint = "Hermes Gateway 守护服务"
                }
            } else {
                totalRSSKB += Self.kernelFootprintKB(for: pid)
            }
        }

        if totalRSSKB == 0 {
            totalRSSKB = Self.kernelFootprintKB(for: mainPID)
        }

        let memBytes = max(totalRSSKB * 1024, 1_048_576)
        let hostPID: pid_t? = (kind == .cli) ? findHostGUIApp(mainPID) : nil

        // Resolve live task vs completed vs idle
        var currentRunningTask: String? = nil

        if isAntigravity {
            if let firstActive = antigravityRunning.values.first {
                let extraCount = antigravityRunning.count - 1
                currentRunningTask = extraCount > 0 ? "\(firstActive) (+\(extraCount))" : firstActive
            } else if totalCPU > 12.0 {
                currentRunningTask = "Agent 正在执行工具与推理…"
            }
        } else if id == "lm-studio" {
            if totalCPU > 10.0 {
                currentRunningTask = "正在推理 · \(extraModelHint ?? "Local LLM")"
            } else if let hint = extraModelHint, memBytes > 1_000_000_000 {
                currentRunningTask = hint
            }
        } else if id == "codex-desktop" {
            if totalCPU > 15.0 {
                currentRunningTask = String(format: "Codex 正在执行任务 (%.0f%%)", min(totalCPU, 999))
            }
        } else if id == "muse" {
            if totalCPU > 16.0 {
                currentRunningTask = String(format: "Muse 正在协同处理 (%.0f%%)", min(totalCPU, 999))
            }
        } else if kind == .cli {
            let procArgs = processes[mainPID]?.args ?? ""
            if totalCPU > 3.0 {
                let argSummary = Self.summarizeCLIArgs(procArgs, cliName: displayName)
                currentRunningTask = "正在执行 · \(argSummary)"
            }
        } else {
            if totalCPU > 10.0 {
                currentRunningTask = String(format: "任务执行中 (CPU %.0f%%)", min(totalCPU, 999))
            }
        }

        let resolvedState: AgentActivityState
        if isAntigravity, currentRunningTask == nil, let completedTitle = newlyCompletedAgyTitle {
            completedStates[id] = (completedTitle, Date())
            triggerCompletionNotification(agentName: displayName, task: completedTitle)
            resolvedState = .completed(task: completedTitle, finishedAt: Date())
        } else if let activeTask = currentRunningTask {
            if id != "lm-studio" || totalCPU > 15.0 {
                previousRunningTasks[id] = activeTask
            }
            completedStates.removeValue(forKey: id)
            resolvedState = .running(task: activeTask)
        } else if let prevTask = previousRunningTasks.removeValue(forKey: id), hasCompletedInitialScan {
            completedStates[id] = (prevTask, Date())
            triggerCompletionNotification(agentName: displayName, task: prevTask)
            resolvedState = .completed(task: prevTask, finishedAt: Date())
        } else if let existingCompleted = completedStates[id] {
            if Date().timeIntervalSince(existingCompleted.finishedAt) < 900 {
                resolvedState = .completed(task: existingCompleted.task, finishedAt: existingCompleted.finishedAt)
            } else {
                completedStates.removeValue(forKey: id)
                resolvedState = .idle
            }
        } else {
            resolvedState = .idle
        }

        var finalBundleURL = matchedBundleURL
        if finalBundleURL == nil {
            for folder in appFolderNames {
                let candidate = URL(fileURLWithPath: "/Applications/\(folder)")
                if FileManager.default.fileExists(atPath: candidate.path) {
                    finalBundleURL = candidate
                    break
                }
            }
        }

        return RunningAgent(
            id: id,
            name: displayName,
            kind: kind,
            primaryPID: mainPID,
            hostAppPID: hostPID,
            bundleIdentifier: matchedBundleID,
            bundleURL: finalBundleURL,
            memoryBytes: memBytes,
            cpuPercent: totalCPU,
            processCount: matchedPIDs.count,
            state: resolvedState,
            accentHex: 0x7C6CFF, // Unified Iris Violet accent harmony
            symbolFallback: symbolFallback,
            isAntigravity: isAntigravity
        )
    }

    private static func sortPriority(for agent: RunningAgent) -> Int {
        switch agent.state {
        case .running: return agent.isAntigravity ? 0 : 1
        case .completed: return 2
        case .idle: return agent.isAntigravity ? 3 : 4
        }
    }

    // MARK: - Tier 2 Heuristic AI Detection

    nonisolated private static let excludedNonAIBundles: [String] = [
        "com.apple.", "com.tencent.xinwechat", "com.tencent.flue", "com.tencent.wetype",
        "com.tencent.inputmethod", "com.adobe.", "com.google.chrome", "com.liguangming.",
        "com.macpaw.", "com.xingin.", "tv.danmaku.", "com.baidu.baidunetdisk", "com.bytedance.lark",
        "com.electron.lark", "com.wps.", "com.captureone.", "org.blenderfoundation.", "com.quark."
    ]

    nonisolated private static func looksLikeUnlistedGUIAAgent(name: String, bundleID: String?, url: URL?) -> Bool {
        let lowerName = name.lowercased()
        let lowerBid = (bundleID ?? "").lowercased()
        let lowerPath = (url?.path ?? "").lowercased()

        if lowerPath.hasPrefix("/system/") || lowerPath.hasPrefix("/usr/") ||
           lowerPath.hasPrefix("/sbin/") || lowerPath.hasPrefix("/library/input methods") ||
           lowerPath.hasSuffix(".appex") || lowerName.hasSuffix("helper") {
            return false
        }
        if excludedNonAIBundles.contains(where: { lowerBid.hasPrefix($0) || lowerBid.contains($0) }) {
            return false
        }

        let aiKeywords = [
            "agent", "llm", "gpt", "claude", "gemini", "codex", "copilot", "ollama",
            "deepseek", "qwen", "kimi", "doubao", "yuanbao", "claw", "cursor", "windsurf",
            "whisper", "diffusion", "comfy", "cua", "tars", "manus", "hermes", "mcp"
        ]
        return aiKeywords.contains { lowerName.contains($0) || lowerBid.contains($0) }
    }

    nonisolated private static func detectUnlistedCLIAgent(proc: RawProcessEntry) -> String? {
        let args = proc.args
        let lower = args.lowercased()
        if lower.hasPrefix("/system/") || lower.hasPrefix("/usr/libexec/") || lower.hasPrefix("/usr/sbin/") {
            return nil
        }
        if lower.contains("google chrome") || lower.contains("antigravity") || lower.contains("codex") ||
           lower.contains("switchaipro") || lower.contains("crashpad") {
            return nil
        }

        if lower.contains("mcp-server") || lower.contains("mcp_server") || lower.contains("@modelcontextprotocol/") {
            return "MCP Server"
        }
        if lower.contains("llama-cli") || (lower.contains(".gguf") && !lower.contains("lmstudio")) {
            return "llama.cpp"
        }
        return nil
    }

    private func triggerCompletionNotification(agentName: String, task: String) {
        recentCompletionPulse &+= 1
        lastCompletedBanner = "\(agentName) 已完成：\(task)"

        guard notificationsEnabled, Bundle.main.bundleIdentifier != nil else { return }

        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "\(agentName) · 任务已完成"
            content.body = task
            content.sound = .default
            let req = UNNotificationRequest(
                identifier: "switchaipro.complete.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            center.add(req)
        }
    }

    // MARK: - System Process & Kernel Footprint Helpers

    nonisolated private static func kernelFootprintKB(for pid: pid_t) -> UInt64 {
        var rusage = rusage_info_v4()
        let kr = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
            }
        }
        if kr == 0 && rusage.ri_phys_footprint > 0 {
            return rusage.ri_phys_footprint / 1024
        }
        return 0
    }

    nonisolated private static func captureProcesses() -> [pid_t: RawProcessEntry] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        // Use 5 space-safe columns (pid, ppid, rss, %cpu, args) so executable paths with spaces NEVER misalign!
        process.arguments = ["-axo", "pid=,ppid=,rss=,%cpu=,args="]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return [:]
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        // CRITICAL: Use lossy UTF8 decoding (`String(decoding:as:)`) so non-UTF8 bytes in any daemon's argv never return nil!
        let text = String(decoding: data, as: UTF8.self)
        var result: [pid_t: RawProcessEntry] = [:]
        result.reserveCapacity(640)

        for rawLine in text.split(separator: "\n") {
            let parts = rawLine.split(maxSplits: 4, omittingEmptySubsequences: true) { $0 == " " || $0 == "\t" }
            guard parts.count >= 5,
                  let pid = pid_t(parts[0]),
                  let ppid = pid_t(parts[1]),
                  let rss = UInt64(parts[2]) else { continue }
            let cpuStr = String(parts[3]).replacingOccurrences(of: ",", with: ".")
            let cpu = Double(cpuStr) ?? 0.0
            let args = String(parts[4])
            let exeName = Self.extractExecutableName(from: args)

            result[pid] = RawProcessEntry(
                pid: pid,
                ppid: ppid,
                rssKB: rss,
                cpu: cpu,
                args: args,
                executableName: exeName
            )
        }
        return result
    }

    nonisolated private static func extractExecutableName(from args: String) -> String {
        if let appRange = args.range(of: ".app/Contents/MacOS/") {
            let after = args[appRange.upperBound...]
            let rest = after.split(separator: " --", maxSplits: 1).first ?? after[...]
            return String(rest).trimmingCharacters(in: .whitespaces)
        }
        let firstToken = args.split(separator: " ", maxSplits: 1).first.map(String.init) ?? args
        return (firstToken as NSString).lastPathComponent
    }

    nonisolated private static func readSystemMemory() -> SystemMemorySnapshot {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let hostPort = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, hostPort) }

        let kr = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        var pageSize: vm_size_t = 16384
        host_page_size(hostPort, &pageSize)
        let pageBytes = UInt64(pageSize)

        guard kr == KERN_SUCCESS else {
            return SystemMemorySnapshot(usedBytes: total / 2, totalBytes: total)
        }

        let appPages = stats.internal_page_count > stats.purgeable_count
            ? UInt64(stats.internal_page_count - stats.purgeable_count)
            : UInt64(stats.active_count)
        let wired = UInt64(stats.wire_count) * pageBytes
        let compressed = UInt64(stats.compressor_page_count) * pageBytes
        let used = min(total, appPages * pageBytes + wired + compressed)

        return SystemMemorySnapshot(
            usedBytes: used,
            totalBytes: total,
            aiTotalBytes: 0,
            wiredBytes: wired,
            compressedBytes: compressed
        )
    }

    nonisolated private static func readAntigravityActiveConversations() -> [String: String] {
        let dbPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
            .path

        guard FileManager.default.fileExists(atPath: dbPath) else { return [:] }

        var db: OpaquePointer? = nil
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(dbPath, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return [:]
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 120)

        let query = """
            SELECT conversation_id, title, preview, status, not_fully_idle
            FROM conversation_summaries
            WHERE nesting_depth = 0
              AND (status = 'CASCADE_RUN_STATUS_RUNNING' OR not_fully_idle = 1)
            ORDER BY last_modified_time DESC
            LIMIT 5;
            """

        var stmt: OpaquePointer? = nil
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var active: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idC = sqlite3_column_text(stmt, 0) else { continue }
            let id = String(cString: idC)
            let title = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let preview = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let display = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? title
                : (!preview.isEmpty ? String(preview.prefix(36)) : "正在执行会话任务")
            active[id] = display
        }
        return active
    }

    nonisolated private static func extractModelHint(from args: String) -> String? {
        let parts = args.split(separator: " ")
        for (idx, tok) in parts.enumerated() {
            if (tok == "-m" || tok == "--model"), idx + 1 < parts.count {
                let modelPath = String(parts[idx + 1])
                return (modelPath as NSString).lastPathComponent
            }
            if tok.hasSuffix(".gguf") {
                return (String(tok) as NSString).lastPathComponent
            }
        }
        return nil
    }

    nonisolated private static func summarizeCLIArgs(_ args: String, cliName: String) -> String {
        let tokens = args.split(separator: " ").map(String.init)
        if tokens.count > 1 {
            let tail = tokens.dropFirst().joined(separator: " ")
            if tail.count > 36 {
                return String(tail.prefix(34)) + "…"
            }
            if !tail.isEmpty {
                return tail
            }
        }
        return "\(cliName) 终端会话"
    }
}
