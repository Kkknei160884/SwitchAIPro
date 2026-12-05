# Switch AI Pro (macOS)

**Switch AI Pro** 是一款遵循 **Apple Liquid Glass（液态玻璃）** 视觉语言并融合 **马赛克动态波纹底纹** 的 macOS 状态栏本地 AI 智能体中枢。

## 核心特性

1. **状态栏一键开启 & 全局快捷键 (`⌃⌥Space`)**
   - 常驻 macOS 顶部菜单栏，实时显示当前执行任务的 Agent 数量、刚完成标记与统一内存占用百分比。
2. **本地 AI Agent 自动聚合与极速切换**
   - 自动扫描运行中的桌面端、IDE、本地大模型后端与 CLI 智能体（如 Antigravity、LM Studio + `llama-server`、Claude / Claude Code、Codex、Gemini、ChatGPT、Cursor、Windsurf、Zed、Ollama、OpenCode、Aider、Draw Things 等）。
   - **有任务展示动态卡片，无任务仅展示清爽图标坞**：正在执行或刚完成任务的 Agent 展示实时任务详情与状态徽章；待命无任务的 Agent 自动收纳为纯净图标矩阵（悬停可预览内存占用），点击立即将对应窗口/宿主终端切换至前台。
   - **任务完成感知**：深度读取 Antigravity 会话状态及进程负载跃迁，任务完成时自动弹出柔和翠绿「已完成」提醒与波纹扩散动效。
3. **Antigravity `.gemini` 隐藏文件夹 · 访达直达舱**
   - 无需开启全局隐藏文件，支持一键打开 `~/.gemini/antigravity/scratch`、`brain`、`.gemini` 根目录及插件目录。
   - **剪贴板路径自动嗅探 & 智能解析**：支持粘贴 `~/.gemini/...`、`file://` URI、Markdown 文件链接或会话 UUID，直接在访达（Finder）中穿透打开隐藏文件夹或高亮定位具体文件。
   - **会话产物映射真实标题**：自动关联 `conversation_summaries.db`，按中文会话标题浏览并一键打开对应的 `brain/<id>` 文件夹及产物文件。
4. **液态玻璃 × 科技柔和马赛克波纹动效**
   - **Apple Silicon Metal 着色器底纹**：柔和粉彩极光底色叠加可随鼠标移动唤醒、随点击/任务完成扩散冲击波的马赛克波纹网格（参考 `bencho.dev`）。
   - **液态玻璃光影与弹簧物理**：45° 双侧高光折射边沿、指针跟随镜面光泽、按压形变回弹物理、双阶段弹性胶囊切换器、32 柱能量唤醒滑杆（Wake Slider）与跳动数字内存读数（参考 `glisse.kelvinzhang.com`）。
   - 完整适配 **跟随系统自适应 / 柔光浅色 / 深空暗色** 三种外观模式。

## 构建与启动

```bash
chmod +x scripts/build_app.sh
./scripts/build_app.sh
open "build/Switch AI Pro.app" --args --open-panel
```
