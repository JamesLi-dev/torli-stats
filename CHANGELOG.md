# Changelog

All notable changes to Torli Stats are documented here.

## [Unreleased]

## [2.1.1] - 2026-12-30

### English

- Starting with 2.1.1, the built-in updater checks the publisher’s Ed25519 signature and the ZIP’s SHA-256 checksum before installing a direct update. It stops if the signature is missing or invalid, or if the new app carries a different update key.
- Fixed a packaging issue that could cause 2.1.0 to reject an update ZIP containing extra macOS metadata.
- When upgrading from 2.1.0, macOS may still relaunch the app from a temporary folder. The change that helps the app relaunch from Applications takes effect on the next signed update from 2.1.1.

### 中文

- 从 2.1.1 起，应用内直接更新会在安装前验证发布者的 Ed25519 签名和更新包的 SHA-256 校验和。签名缺失、无效或新版应用的更新公钥不匹配时，更新器会停止安装。
- 修复更新包中额外的 macOS 元数据可能导致 2.1.0 拒绝安装的问题。
- 从 2.1.0 升级时，macOS 仍可能从临时目录重新启动应用。安装 2.1.1 后，下次应用内更新通过验签时，应用才会使用改进后的启动流程，减少从临时目录启动的情况。

## [2.1.0] - 2026-12-30

### English

- Compare light and dark themes in Settings → Appearance and select a preview to switch themes or follow macOS. The new Display Settings section shows your current Menu Bar, Dashboard and Notes styles and opens each page with a click.
- Menu Bar and Dashboard now group display options separately from item order. Drag enabled items across columns to reorder them, or restore the default order from the section header.
- Monitoring now shows refresh intervals for power and battery side by side. Process count and sorting share one row, and sensor readings take up less space.
- The Developer and Speed Test pages use more compact layouts with clearer labels, aligned controls and more room for account details and test results.
- Typing controls moved from System to Settings → Statistics → Typing. You can check Input Monitoring access alongside your stats. Turning off tracking keeps your history, and clearing it now requires confirmation.
- System now groups settings under General, About & Updates, and Backup & Restore. You can toggle Privacy Mode, copy diagnostics and review what an encrypted backup includes. Restoring defaults now requires confirmation.

### 中文

- 在「设置 → 外观」中预览亮色和暗色主题，点击卡片即可切换主题或跟随系统。新增「显示设置」，可查看状态栏、面板和便签的当前样式，点击任一行直达对应页面。
- 状态栏和面板将显示选项与排序分开。已启用的项目支持跨列拖动，点击排序区标题旁的「恢复默认顺序」即可重置。
- 监控页并排显示接电和电池供电时的刷新间隔。进程数量与排序依据合并为一行，传感器读数排列更紧凑。
- 开发统计和网络测速页统一了标签、控件和操作按钮的间距与对齐方式，方便查看账号信息和测速结果。
- 输入统计开关和输入监控权限检查从「系统」移至「设置 → 统计 → 输入统计」。关闭统计会保留历史记录，清除记录前需再次确认。
- 「系统」页分为「通用」「关于与更新」和「备份与恢复」三组，可切换隐私模式、复制诊断信息、查看加密备份范围。恢复默认设置前需再次确认。

## [2.0.6] - 2026-12-30

### English

- Fixed an issue that could prevent the next in-app update after macOS relaunched the app from a temporary, read-only location. The updater now verifies the original installation in Applications before replacing it.
- If an older version still reports that it cannot update from a temporary location, quit the app and install 2.0.6 manually in Applications once. You can use in-app updates again after that.

### 中文

- 修复应用内更新后，macOS 从只读临时目录重启应用，导致下次更新失败的问题。更新器会先核实「应用程序」中的原安装包，再进行替换。
- 如果旧版仍提示无法从临时目录更新，请完全退出应用，手动将 2.0.6 安装到「应用程序」文件夹。之后即可继续使用应用内更新。

## [2.0.5] - 2026-12-30

### English

- Choose from seven new menu bar animations in Settings → Menu Bar. Cat's Tail, Chinese Dragon, Dots, and Record Player adapt to light and dark menu bars. Flash Cat, Fried Shrimp on the Loose, and Golden Cat keep their original colors.
- The animation picker now groups all 20 styles by Monochrome and Color. Dots uses a compact 22 pt slot, and both new running cats appear larger with their full trails visible.

### 中文

- 「设置 → 菜单栏」新增 7 款动画。猫尾巴、龙、圆点和唱片机随菜单栏明暗切换，红色闪电猫、炸虾大逃亡和黄金猫保留原色。
- 20 款动画按「黑白」和「彩色」分组。圆点间距收紧，整体宽度为 22 pt。两只新增的彩色跑步猫适当放大，保留完整拖尾。

## [2.0.4] - 2026-12-30

### English

- Menu bar animations now use less CPU. The icon and metrics stay together as one click target. On multiple displays, the active menu bar plays the animation while the others show a still frame.
- With “Animate with CPU” enabled, the animation speeds up from 6 to 12 FPS, reaching 8 FPS at 20% CPU usage and 12 FPS at 50%. Fixed speed stays at 8 FPS, and power saving caps it at 6 FPS.
- Static icons now scale with the menu bar font. The icon defaults to the left of the metrics, and your saved order is preserved.

### 中文

- 降低菜单栏动画的 CPU 占用。图标与监控指标保持在一起，点击任一位置都能打开面板。连接多台显示器时，当前活动屏幕的菜单栏播放动画，其他屏幕显示静态帧。
- 开启「随 CPU 加速」后，动画从 6 FPS 逐步加速，CPU 使用率达到 20% 时为 8 FPS，达到 50% 时为 12 FPS。关闭该选项时固定为 8 FPS，节能时固定为 6 FPS。
- 统一静态图标的大小比例，随菜单栏字号调整。图标默认显示在监控指标左侧，保留已自定义的排列顺序。

## [2.0.3] - 2026-12-30

### English

- Set separate network speed refresh intervals in Settings → Monitoring. The defaults are 2 seconds on power and 3 seconds on battery. Choose 1, 2, 3 or 5 seconds, or match the system monitoring interval.
- Network speed can now refresh without resampling CPU, memory or sensors. The app also skips redundant menu bar redraws and stops updating typing speed when idle to reduce background CPU wakeups.
- The app now keeps monitoring paused if it restarts while the screen is locked.
- The four monitoring checkboxes now share one row, with hints and the night schedule below.

### 中文

- 可在「设置 → 监控」中单独设置网速刷新间隔，接电默认 2 秒，使用电池时默认 3 秒。可选 1、2、3、5 秒，或跟随系统监控间隔。
- 刷新网速时无需重复采集 CPU、内存和传感器数据。菜单栏跳过不必要的重绘，停止输入后也会在键速归零时停止刷新，减少后台 CPU 唤醒。
- 修复了锁屏期间重启应用后监控可能意外恢复的问题。
- 四个监控选项改为单行排列，提示文字和夜间暂停时段保留在下方。

## [2.0.2] - 2026-12-30

### English

- The update window now shows the English and Chinese release notes without commit IDs, comparison links, or version sync details.

### 中文

- 更新窗口只展示英文和中文更新说明，隐藏提交编号、对比链接和版本同步信息。

## [2.0.1] - 2026-12-30

### English

- Dashboard details and Quick Speed Test popovers now use smaller text and tighter spacing to keep more of the dashboard visible. Values stand out in a slightly larger, heavier font than their labels. Text on the dashboard cards stays the same size.

### 中文

- 监控面板的详情气泡和快速测速气泡采用更小的字号，数值比标签稍大、稍粗，方便扫读。行距和内边距也随之缩小，减少对面板的遮挡。卡片上的字号保持不变。

## [2.0.0] - 2026-12-29

### English

- Start or cancel a quick speed test from the Network card or Settings → Speed Test. Review the last 100 quick tests stored on this Mac, delete individual results or clear the history.
- Compare servers using the median of five latency readings. If the selected server exceeds 300 ms on confirmation, the test checks the other available servers again before transferring data.
- Sampling adapts to the connection. Each test uses up to 250 MB for download and 50 MB for upload, plus probes and protocol overhead. Tests start only on request and stop when you switch networks or enable privacy mode.
- See steady download speed, sustained peak, upload speed, idle latency and jitter. A weighted score out of 100 summarizes the route to the selected server. Separate warnings flag unstable readings and high latency. If the download is still accelerating, the app shows the measured speed without estimating a bandwidth tier.

### 中文

- 在面板的网络卡片或「设置 → 网络测速」中开始或取消快速测速。最近 100 条快测记录仅保存在本机，支持逐条删除或一键清空。
- 自动比较各节点 5 次延迟的中位数。正式传输前若所选节点的复测延迟超过 300 毫秒，会重新比较其他可用节点。
- 根据网速调整采样时长。每次下载最多 250 MB，上传最多 50 MB，另计探测和协议开销。测速仅在手动开始后运行，切换网络或开启隐私模式会停止测速。
- 查看稳态下载速度、持续峰值、上传速度、空闲延迟和抖动。百分制综合评分反映到所选节点的线路表现，高延迟和高抖动会单独提示。结束时下载速度仍明显上升，则显示实测速率，暂不估算带宽档位。

## [1.16.0] - 2026-12-29

### English

- Enable GPU usage, disk usage, and fan speed in Settings → Status Bar. Each indicator is off by default and works in both layouts. Fan speed is shown as a percentage of maximum RPM.
- Click the CPU or GPU core count to see CPU core types and load, or GPU utilization and memory use. The Memory pressure badge now shows app, wired, and compressed memory, swap used, and cached files.
- The Disk card highlights free space and shows used space and its percentage below. Click the capacity badge for Trash size, read and write speeds, and, on supported SSDs, estimated health, total writes, and temperature.
- Click the fan percentage to see individual speeds and ranges, the control mode, and the system's thermal state. Reinstall the sensor helper in Settings → Monitoring after updating to enable per-fan readings.
- Click battery health or cycle count to check capacity, voltage, charging or discharging power, and status. Time to full or remaining battery life appears when available.

### 中文

- 在「设置 → 状态栏」中可分别开启 GPU 使用率、磁盘使用率和风扇转速占比。三项默认关闭，横向和竖向布局均支持。风扇百分比按当前转速与最高转速计算。
- 点击 CPU 或 GPU 核心数，可查看 CPU 核心组成与负载分布，或 GPU 各项负载与内存占用。点击内存压力标签，可查看 App 内存、联动内存、被压缩内存、交换空间和缓存文件。
- 磁盘卡片突出显示可用容量，底部显示已用容量和占比。点击右上角总容量，可查看废纸篓大小和读写速度。支持的固态硬盘还会显示估算健康度、累计写入量和温度。
- 点击风扇百分比，可查看各风扇的实时转速和转速范围、控制模式及系统热状态。升级后请在「设置 → 监控」中重新安装传感器助手，以读取各风扇的数据。
- 点击电池健康度或循环次数，可查看电池容量、电压、充放电功率和充电状态。系统提供时间估算时，还会显示距离充满的时间或预计续航。

## [1.15.0] - 2026-12-29

### English

- Click the Wi-Fi or Ethernet badge on the Network card to copy your local IPv4 address and check system proxy settings, link speed, and Wi-Fi signal strength. The details open inside the dashboard and follow the light or dark theme.
- Look up your public IP, approximate location, and ISP via IPQuery. Automatic lookup when opening network details is off by default. Privacy mode hides addresses, location, and ISP and disables lookups.

### 中文

- 点击网络卡片右上角的 Wi-Fi 或有线标签，即可在面板内查看系统代理、链路速率和 Wi-Fi 信号强度，复制局域网 IPv4 地址。详情气泡适配亮色和暗色主题。
- 支持通过 IPQuery 查询公网 IP、大致位置和运营商。默认手动查询，可在「设置 → 面板」中开启自动查询。隐私模式下隐藏地址、位置和运营商，并停用查询。

## [1.14.10] - 2026-12-22

### English

- Show process physical footprint instead of resident memory; unavailable values appear as a dash.
- Reduce peak memory when indexing multiple Codex activity files.

### 中文

- 进程内存改为显示物理内存占用，无法读取时显示短横线。
- 降低索引多个 Codex 活动文件时的峰值内存。

## [1.14.9] - 2026-12-09

### English

- Use a blue Codex Token activity heatmap in dark mode; the light-mode palette is unchanged.

### 中文

- Codex Token 活动图在暗色模式下改用蓝色；亮色模式配色保持不变。

## [1.14.8] - 2026-12-09

### English

- Maintenance release aligned with Pro 1.14.8; Community functionality is unchanged.

### 中文

- 配合 Pro 1.14.8 同步补丁版本；基础版功能保持不变。

## [1.14.7] - 2026-11-23

### English

- Confirm the launched update even when macOS relocates a quarantined app, and retain the underlying launch error if the update is rolled back.

### 中文

- 修复 macOS 隔离应用路径变化时可能误判更新启动失败的问题；更新回滚时保留具体启动错误。

## [1.14.6] - 2026-11-23

### English

- Fix the settings backup password fields collapsing in the import and export dialogs.

### 中文

- 修复导入和导出设置时备份密码输入框被压缩的问题。

## [1.14.5] - 2026-11-18

### English

- Unify update checks, installation confirmation, download/verification progress, ready-to-install, and failure prompts at 400 × 140 with shared icon, compact spacing, and action layout. Long messages scroll; release notes keep their larger resizable window.
- Cancelling installation confirmation returns to release notes without granting consent; retries after confirmation retain consent until the window closes.
- Increase download byte/percentage text size and tighten its spacing below the progress bar.

### 中文

- 检查更新、安装确认、下载及校验进度、安装就绪和失败提示统一为 400 × 140，共用图标、紧凑间距及按钮布局；长提示可滚动，版本说明保留较大的可调整窗口。
- 取消安装确认后返回版本说明，不视为已授权；确认后的重试保留本次授权，关闭窗口后清除。
- 下载量及百分比文字略微放大，并收紧与进度条的间距。

## [1.14.4] - 2026-11-18

### English

- Retrying a failed update download in the same window no longer repeats the installation warning after confirmation. Closing the window clears the confirmation.
- Match the download progress window height to the update-check window and reduce empty space around the cancel button.

### 中文

- 确认更新后，在同一窗口重试失败的下载不再重复弹出安装提示；关闭窗口后清除本次确认。
- 下载进度窗口与检查更新窗口统一高度，收紧取消按钮周围的留白。

## [1.14.3] - 2026-11-18

### English

- Read compressed Codex session history (`.jsonl.zst`) when calculating Token activity, retaining incremental caching and deduplicating archived copies.
- Bundle the Zstandard decoder with the application and preserve the previous statistics when a history file is damaged or changes during reading.
- Share local Codex Token activity with statistics extensions and allow explicit refreshes without enabling dashboard polling.

### 中文

- Token 活动支持读取 Codex 的压缩会话历史（`.jsonl.zst`），保留增量缓存和归档副本去重。
- 应用内置 Zstandard 解码器；历史文件损坏或读取过程中发生变化时，保留已有统计并在后续刷新重试。
- 统计扩展可复用本地 Codex Token 记录，并在不启用仪表盘后台轮询的情况下手动刷新。

## [1.14.2] - 2026-11-18

### English

- The shared update windows now support an optional authenticated release source. Community installations continue to check GitHub Releases and use their existing direct-download or Homebrew update flow.
- The installer checks that the downloaded app matches the installed edition before replacing it.

### 中文

- 共享更新窗口支持接入需要凭据的发行源。社区版继续从 GitHub Releases 检查更新，按原安装方式直接下载或通过 Homebrew 更新。
- 安装器在替换应用前校验发行包与当前安装的版本类型，防止两版相互覆盖。

## [1.14.1] - 2026-11-17

### English

- Add a compact, cancellable update-check window and a wider release-notes view with rounded app icons, current/new versions, and formatted headings and lists.
- Show real download bytes and progress when the total is known, distinguish verification and Homebrew preparation, and wait for “Install and Relaunch” before replacing the app. Cancelling dismisses stale check results and prevents installation of cancelled updates.

### 中文

- 新增紧凑、可取消的检查更新窗口；更新详情加宽，统一圆角图标，显示当前与目标版本，并排版更新说明的标题和列表。
- 下载时展示真实字节数和已知总大小的进度，区分校验与 Homebrew 准备阶段；准备完成后点击“安装并重新启动”才替换应用。取消后不再弹出过期检查结果或安装已取消的更新。

## [1.14.0] - 2026-11-17

### English

- Move the Community Homebrew Cask to the dedicated `torli-dev/homebrew-torli-stats` tap, which updates from public releases without a cross-repository write token.
- Show GitHub Release notes in the update window and support in-app Community updates with SHA256 integrity checks, restart and recovery handling; Homebrew installations update through brew.

### 中文

- 将社区版 Homebrew Cask 迁至独立的 `torli-dev/homebrew-torli-stats` Tap，从公开发布自动更新，无需跨仓库写入令牌。
- 更新窗口展示 GitHub Release 更新说明，社区版支持应用内下载、SHA256 完整性校验、重启和失败恢复；Homebrew 安装通过 brew 执行升级。

## [1.13.0] - 2026-11-16

### English

- Add password-encrypted Community and Notes settings backups, including the WakaTime OAuth token; importing restores settings after reopening the app. Notes contents, statistics, Codex sign-in files, Pro data and system permissions remain separate.
- Add a Community Homebrew Cask and generate release checksums and Cask updates from the published arm64 archive. Pro remains separately distributed.

### 中文

- 新增社区版和便签设置的密码加密备份，包含 WakaTime OAuth 令牌；导入后重新打开应用以恢复设置。便签内容、统计、Codex 登录文件、Pro 数据和系统权限不在备份中。
- 增加社区版 Homebrew Cask，并根据发布的 arm64 压缩包生成校验值和 Cask 更新；Pro 继续独立分发。

## [1.12.6] - 2026-11-13

### English

- Remove duplicate menu-bar updates and update dashboard cards only when their observed metrics change.
- Stop unnecessary sensor polling while the dashboard is closed, while retaining readings needed by menu-bar temperatures and cooling modes. Explain helper connection failures and offer a reinstall entry point.
- Find Codex and Node installed through common package and version managers when launching from Finder, and preserve proxy settings in Codex subprocesses.
- Prefer recent session-log quota snapshots, falling back to serialized app-server requests across accounts. Refresh after wake, recognize authentication failures, and force-stop subprocesses that ignore termination.
- Use 64-bit network counters to avoid rate drops at the 4 GB boundary. Read GPU, battery and Bluetooth HID data through system interfaces, and bound remaining collection commands with timeouts.
- Distinguish external power from active charging and support battery capacity fields nested under newer macOS registry data.
- Migrate Token activity caches to an incremental SQLite index, preserving account separation and archive deduplication without rewriting the complete event history. Add regression tests for collection, quota parsing, process handling and cache migration.

### 中文

- 去掉每次采样时重复的菜单栏更新，面板卡片只随自身读取的指标变化而刷新。
- 面板关闭时停止不必要的传感器轮询，保留菜单栏温度和散热策略所需的采样；助手连接异常时说明原因，并提供重新安装入口。
- 从 Finder 启动时可找到常见包管理器、版本管理器安装的 Codex 和 Node，Codex 子进程保留代理等环境设置。
- Codex 额度优先读取近期会话日志，不可用时由 app-server 兜底；多个账号排队请求，唤醒后补刷，并修复登录失效识别和子进程无法退出的问题。
- 网络流量改用 64 位计数，避免超过 4 GB 后出现速率归零；GPU、电池和蓝牙 HID 数据改用系统接口读取，仍需运行的采集命令增加超时限制。
- 区分“接通电源”和“正在充电”，兼容新版 macOS 嵌套存放的电池容量字段。
- Token 活动缓存自动迁移到增量 SQLite 索引，保留账号隔离和归档去重，不再重写完整事件历史；补充采集、额度解析、子进程及缓存迁移回归测试。

## [1.12.5] - 2026-11-13

### English

- Prevent duplicate app processes and menu-bar items when launching another copy, including directly running the executable. Release the instance lock automatically on exit or crash, and detect already-running older versions during upgrades.
- Show the existing dashboard or settings window when the app is reopened, and preserve reopen requests received during startup.
- Guard against repeated menu-bar item creation and report failures to acquire the startup lock.

### 中文

- 防止重复启动产生多个进程和菜单栏图标，覆盖直接运行可执行文件的情况；退出或崩溃后自动释放占用，升级时识别已运行的旧版本。
- 再次打开应用时显示已有面板或设置窗口，启动期间收到的打开请求会在界面就绪后处理。
- 增加菜单栏重复创建保护，启动锁异常时显示明确错误。

## [1.12.4] - 2026-11-12

### English

- Add independently configurable CPU and GPU temperature indicators to the menu bar, including display ordering and sensor refresh.
- Share temperature colors with the dashboard: green below 65°C, orange from 65°C, dark orange from 80°C, and red from 90°C. Menu-bar values respect the usage-color setting.

### 中文

- 菜单栏新增 CPU、GPU 温度，可分别开启并调整显示顺序，温度随传感器采样刷新。
- 温度颜色与面板统一：低于 65°C 为绿色，65°C 起为橙色，80°C 起为深橙色，90°C 起为红色；菜单栏遵循现有用量颜色开关。

## [1.12.3] - 2026-11-11

### English

- Unify normal-temperature and battery greens with the dashboard palette while preserving warning colors.
- Keep dashboard updates responsive during interaction and prevent a closed Codex subprocess pipe from terminating the app.
- Include idle, memory-heavy processes when sorting by memory or combined usage; fix quoting of account paths containing apostrophes.
- Restrict sensor-helper connections to the installing app's code-signing requirement and restore automatic fan control only when the controlling connection disconnects. Reinstall the helper to enable these changes; ad-hoc signed app updates require reinstalling it again.

### 中文

- 正常温度和电池绿色统一使用面板配色，保留异常状态的警告颜色。
- 改善交互期间的面板刷新，避免 Codex 子进程管道提前关闭导致应用退出。
- 内存及综合排序保留 CPU 空闲但占用内存的进程，修复账号路径含单引号时的转义。
- 传感器助手按安装应用的签名要求校验连接，仅在控制风扇的连接断开时恢复自动模式。需重新安装助手才会生效；临时签名应用更新后需再次安装助手。

## [1.12.2] - 2026-11-09

### English

- Suspend dashboard-only disk, Bluetooth, process and per-application network sampling while the dashboard is closed; refresh them when it reopens.

### 中文

- 面板关闭时暂停仅供面板使用的磁盘、蓝牙、进程和按应用网络流量采集，重新打开时立即恢复刷新。

## [1.12.1] - 2026-11-05

### English

- Synchronize the sensor helper's current status when monitoring subscribes, preventing a completed startup probe from leaving fan and temperature sampling disabled until manual refresh.
- Retry transient startup failures, reconnect failed sensor connections, and resume failed sampling with a 30-second backoff.
- Improve the Community development-statistics card with a larger, left-aligned duration and a compact update-time layout.

### 中文

- 监控订阅建立时同步传感器当前状态，修复启动探测提前完成后风扇和温度采样未开启、需要手动刷新的问题。
- 启动连接暂时失败时自动重试，异常连接重新建立，采样失败后间隔至少 30 秒继续尝试。
- 优化普通版开发统计卡片：时长放大并靠左显示，更新时间紧凑排列，减少左侧空白。

## [1.12.0] - 2026-11-03

### English

- Add a shared, versioned Keychain container for WakaTime and Pro credentials, with verified writes, serialized feature updates, and migration from existing WakaTime OAuth storage. Pro keeps its TOTP payload encrypted separately.
- Improve dashboard tabs with icons and measured content heights; stabilize resizing and preserve header and CPU badge readability.
- Report credential-removal failures instead of showing a successful removal when the Keychain write failed.
- Existing Keychain items may still require individual permission during migration. Ad-hoc signed updates may require renewed access permission; TOTP identity verification remains separate.

### 中文

- 新增版本化统一钥匙串容器，供 WakaTime 与 Pro 凭据共用；写入后校验、串行更新各功能数据，并兼容迁移旧 WakaTime OAuth 凭据。Pro 的 2FA 内容仍单独加密。
- 面板分类增加图标，按实测内容高度调整面板，减少尺寸抖动并保持标题与 CPU 徽章完整显示。
- 删除凭据失败时显示错误，避免钥匙串写入失败后仍提示删除成功。
- 旧钥匙串项迁移期间仍可能逐条请求授权；临时签名更新可能再次要求许可，2FA 身份验证独立保留。

## [1.11.2] - 2026-11-02

### English

- Split the dashboard into Monitoring and Statistics tabs. Typing stays with system monitoring; Codex and WakaTime appear under Statistics. Remember the selected tab while preserving module visibility, relative order, and density preferences.
- Resize the panel for the selected category, with an 820-point maximum constrained by available screen height and internal scrolling for overflow. Keep device information and tab navigation above the scrolling content.
- Unify task-list editing in Notes and add Markdown divider support, including task layout and image-storage regression coverage.

### 中文

- 面板按“监控 / 统计”分类，输入统计保留在监控中，Codex 与 WakaTime 归入统计。记住所选分类，保留模块显示开关、相对顺序和密度设置。
- 面板随当前分类内容调整高度，上限为 820pt 且不超过屏幕可用高度，超出后内部滚动；设备信息和分类入口固定在滚动区上方。
- 便签统一任务列表编辑行为，增加 Markdown 分割线支持，并补充任务布局和图片存储回归测试。

## [1.11.1] - 2026-10-30

### English

- Migrate WakaTime statistics to personal OAuth tokens and Bearer authentication ahead of the November 1, 2026 API-key restriction. Add a token setup link, legacy-key migration guidance, and consistent 401/403 errors for today's usage and historical statistics. Tokens remain in the local Keychain.

### 中文

- WakaTime 统计改用个人 OAuth Token 和 Bearer 认证，适配 2026 年 11 月 1 日起 API Key 仅供插件使用的限制。新增 Token 获取入口及旧 Key 迁移提示，统一今日与历史统计的 401/403 错误说明。Token 仍仅保存在本机钥匙串。

## [1.11.0] - 2026-10-30

### English

- **Images in notes:** Insert PNG/JPEG files from the editor menu, paste screenshots, or drag files into a note. Resize images and crop freely or to preset aspect ratios, with undo/redo. Original image files remain intact when resizing or cropping.
- **Portable image backups:** Store attachments locally under `TorliStats/Notes/Images`. Include images in `.stickies` backups and export Markdown with relative image files; importing restores attachments and display widths. Existing text-only backups remain supported.
- **More reliable saving:** Debounce database writes while keeping open editors synchronized, retain failed changes for retry, and flush pending edits before quitting. Report storage failures instead of silently losing changes.
- **Better editing and deck behavior:** Continue task, bullet, and numbered lists with Enter; indent and outdent with Tab and Shift-Tab. Improve edge-deck transitions and upright Chinese/emoji labels, and add an option to keep notes on one Space.
- **Menu organization:** Group note actions separately in the menu-bar context menu.

### 中文

- **便签图片编辑：** 支持通过编辑器菜单插入 PNG/JPEG、粘贴截图和拖入图片；可缩放、自由裁剪或按预设比例裁剪，并支持撤销与重做。缩放和裁剪均保留原始图片文件。
- **图片备份与迁移：** 附件保存在本地 `TorliStats/Notes/Images` 目录；`.stickies` 备份完整携带图片，Markdown 导出附带相对路径图片文件，重新导入可恢复附件及显示宽度。继续兼容旧版纯文字备份。
- **保存可靠性：** 合并频繁的数据库写入，同时保持多个编辑窗口同步；写入失败时保留待保存内容并提示，退出前保存尚未落盘的修改。
- **编辑与侧边便签改进：** 回车续写任务、无序和有序列表，Tab / Shift-Tab 调整缩进；改进侧边便签切换动画和中文、表情标签的直立显示，新增将便签限制在单个桌面空间的选项。
- **菜单分组：** 菜单栏右键菜单中的便签操作独立分组。

## [1.10.0] - 2026-10-27

### English

- Separate the public community app from private Pro modules.
- Keep today's typing count, active time, KPM, and WakaTime coding time free. Historical typing and WakaTime analysis are available in Pro.
- Keep Codex quotas, multiple accounts, and Token activity in the community edition.
- Preserve local statistics when switching editions. Community refreshes only today's WakaTime data.
- Refine Codex account cards with compact quota rings.

### 中文

- 拆分公开社区版与私有 Pro 模块，社区版安装包不包含邮箱验证码及进阶统计页面。
- 今日输入次数、活跃时长、KPM 和 WakaTime 开发时长继续免费；输入与 WakaTime 的历史分析调整到 Pro。
- Codex 额度、多账号和 Token 活动继续保留在社区版。
- 切换版本时保留本地统计记录；社区版仅请求 WakaTime 今日数据。
- Codex 账号卡片采用紧凑布局和额度圆环。

## [1.9.0] - 2026-10-26

### English

- **Static menu-bar logos:** Choose Static or Animated explicitly. Static mode offers five new geometric marks plus Leaf, Sparkles, and Pulse, with no animation timer. Existing animation choices remain available.
- **Compact, aligned metrics:** Tighten menu-bar spacing, align localized typing labels with numeric values, and keep both rows visible without tab-based layout. Typing counts use compact values with the exact daily count in the tooltip.
- **Less background UI work:** Release the hidden dashboard view, skip unchanged typing-speed notifications and redundant status-title updates, and draw animated artwork separately from the title. Continuous animation still has a measurable CPU cost.
- **Dashboard improvements:** Remove the bottom gradient that could obscure content and add a direct toggle for Codex token activity in dashboard settings.

### 中文

- **静态状态栏 Logo：** 明确区分静态与动画模式。静态模式提供五款新几何图标，以及叶片、星芒、脉冲，不启动动画计时器；原有动画样式继续保留。
- **紧凑且对齐的指标：** 收紧状态栏间距，处理中文输入标签与数字的对齐，并避免制表位导致的双行内容裁切。输入计数使用紧凑显示，悬停可查看当天准确数量。
- **减少后台界面刷新：** 面板隐藏后释放视图，跳过未变化的输入速度通知和重复标题更新，动画图像与文字分开绘制。持续播放动画仍有一定 CPU 开销。
- **面板改进：** 移除可能遮挡内容的底部渐变，并在面板设置中增加 Codex Token 活动开关。

## [1.8.1] - 2026-10-20

### English

Torli Stats 1.8.1 improves fan-control feedback and makes Cool mode adapt to heat.

- **Adaptive cooling:** Cool starts at 40% of the reported maximum RPM, then raises the target to 60%, 80%, or 100% as CPU/GPU temperature or CPU load increases. Max remains full speed; Auto returns control to macOS.
- **Accurate fan percentage:** The dashboard badge and progress ring now show measured RPM relative to the reported maximum, rather than the selected control preset.
- **Transition feedback:** The fan card shows “Starting…” while a manual target is taking effect, until measured RPM approaches its target or 15 seconds elapse.
- **Sensor helper update:** Fan control now requires Sensor Helper 1.4 (protocol v5). Reinstall the helper after updating to use the new cooling strategy.

### 中文

Torli Stats 1.8.1 改进了风扇控制反馈，并让降温模式随热量自动调整。

- **自适应降温：** 降温从上报最大 RPM 的 40% 起步，随后会按 CPU/GPU 温度或 CPU 负载提升至 60%、80% 或 100%。强冷保持全速，自动模式仍交由 macOS 控制。
- **准确的风扇百分比：** 面板徽标和进度环现在显示实际 RPM 相对上报最大转速的比例，不再显示所选控制预设值。
- **过渡状态反馈：** 手动目标生效期间，风扇卡片显示“启动中”，直到实际 RPM 接近目标值或经过 15 秒。
- **传感器辅助进程更新：** 风扇控制现要求 Sensor Helper 1.4（协议 v5）。更新后请重新安装辅助进程，以启用新的降温策略。
