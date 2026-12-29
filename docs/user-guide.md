# Torli Stats User Guide / Torli Stats 使用指南

> This guide is bilingual. The Chinese section comes first, followed by the English version.
>
> 本说明书为中英文对照版本，先中文、后英文。

---

## 中文说明

### 1. 产品简介

Torli Stats 是一个运行在 macOS 状态栏中的本地系统监控工具。CPU、GPU、内存、磁盘、网络、电池、进程和输入统计默认保存在本机；应用不会把这些监控数据发送到 Torli Stats 服务器。

系统要求：

- macOS 15 或更高版本
- 从源码构建需要 Xcode Command Line Tools

点击状态栏中的 CPU/MEM 数值可以打开 Dashboard。右键点击状态栏项目可以刷新数据、切换隐私模式、打开设置、查看应用信息或退出应用。

点击网络卡片右上角的 **Wi-Fi** 或 **有线** 标签，可查看和复制局域网 IPv4，查看系统代理设置和链路信息。Wi-Fi 还会显示信号强度。链路速率与实际下载速度可能不同。系统代理设置无法判断每条连接是否经过 VPN 或代理。

点击连接标签左侧的仪表按钮，再点 **开始测速**。也可以打开 **设置 → 网络测速**。打开页面本身不会发起测速。选点后依次测量空闲延迟、下载和上传。下载采样 5～8 秒，最多 250 MB。上传采样 3～5 秒，最多 50 MB。速度稳定时可缩短采样，达到流量上限会提前结束。整次测试最多 30 秒，探测和协议开销另计。切换节点也共用这些额度。计费网络上请留意用量。

快测同时探测 [Cloudflare](https://speed.cloudflare.com/about)、东京 A573 和阿姆斯特丹 Clouvider，按各节点 5 次延迟的中位数选点。Cloudflare 不超过 300 毫秒且与最快节点相差不超过 15 毫秒时优先。正式传输前复测所选节点，若中位延迟超过 300 毫秒，则重新比较其他可用节点一次。三者均不可用时，尝试新加坡 Hetzner，仅测下载和延迟。所有参与探测的节点都能看到来源 IP。结果及历史显示实际测速节点。

关闭面板后仍会继续，可从任一入口取消。实时网速含测速流量。切换网络、离线、进入隐私模式、睡眠或退出应用会停止测试。成功结果会保存到本机，默认保留最近 100 条快测记录。点击 **测速记录** 可查看、删除单条或确认清空。记录不包含 IP、Wi-Fi 名称和代理地址。

「下载」显示稳态速度，「下载峰值」来自至少 0.5 秒的持续传输。样本不足或旧记录没有峰值时显示「—」。如果结束时速度还在明显上升，会提示可能尚未达到峰值。用量为测试数据估算值。

「约 500M 宽带」按稳态下载速度估算，未匹配到常见档位时再参考持续峰值，无法确认签约套餐。结束时下载速度仍明显上升，会暂缓估算带宽。评分只反映本次连接到该节点的表现。稳态下载占 40 分，持续峰值占 15 分，上传占 20 分，延迟占 15 分，抖动占 10 分。抖动表示相邻延迟读数平均相差多少毫秒。将鼠标悬停在新记录的评分上可查看权重。旧记录保留原评级。下载有效采样不足 0.5 秒时只显示实测值。上传缺失或采样过短时，仍可按下载估算带宽，暂不评级。

如需查看公网 IP、估算位置和运营商，点击气泡内的 **通过 IPQuery 查询**。默认手动查询。若希望每次打开气泡时自动查询，可在 **设置 > 面板** 中开启此选项。[IPQuery](https://ipquery.io/developers/api/) 会看到这次请求的出口 IP。结果只在内存中缓存 10 分钟，网络路径变化后失效。隐私模式会隐藏地址、位置和运营商并停用查询。

### 2. 快速开始

从 [Releases](https://github.com/JamesLi-dev/torli-stats/releases/latest) 下载 arm64 安装包。当前发布包采用 ad-hoc 签名，尚未配置 Developer ID 公证；macOS 可能拦截首次打开，升级后也可能要求重新授权。下载版不需要安装 Xcode。

安装步骤：

1. 将 `TorliStats.app` 放到 `/Applications`。
2. 启动应用。
3. 打开设置，根据需要启用输入统计、WakaTime 和传感器。
4. 第一次授权后，退出并重新打开应用，确认 Dashboard 和状态栏数据正常。

从源码构建：

```bash
./build-app.sh
```

这个脚本默认使用临时的 ad-hoc 签名（`-`），并将 App 安装到 `/Applications/TorliStats.app` 后重启它。也可以只构建、不安装：

```bash
SKIP_INSTALL=1 ./build-app.sh
```

### 3. 权限和密钥总览

| 功能 | macOS 机制 | 用户是否需要确认 | 开发者能否绕过 |
| --- | --- | --- | --- |
| 输入活动统计 | Input Monitoring / ListenEvent | 是 | 否。只能由用户在系统设置中授权 |
| WakaTime | macOS Keychain 访问 | 可能需要确认 | 否。开发者只能保持稳定的签名身份 |
| 风扇和温度 | 管理员权限安装特权辅助进程 | 是 | 否。必须由用户确认管理员授权 |
| 开机启动 | `SMAppService` | 由系统管理 | 不能绕过签名和系统限制 |

这里最重要的一点是：**开发者不能在 App 内自动打开 Input Monitoring，也不能绕过 Keychain 或管理员授权。** 开发者能做的是使用稳定的 Bundle ID、稳定的开发者签名和正确的发布流程，让 macOS 在升级时识别为同一个应用。

### 4. 输入监控权限

#### 4.1 Torli Stats 使用它做什么

启用输入统计后，Torli Stats 使用 macOS 的 listen-only `CGEventTap` 监听键盘事件，用于计算：

- 当天按键数量
- 活跃输入时间
- 最近一分钟的 KPM
- 本地保留最近 365 天的每日计数；社区版展示今日数据，历史分析在 Pro 中查看

应用不读取或保存输入的文字内容，不保存字符、剪贴板内容或按键对应的文本。实现只记录符合条件的 `keyDown` 事件计数；Command、Control、导航、功能和删除等按键不会作为文本输入计入统计。统计结果以每日数量和秒数的形式保存在本机。

#### 4.2 如何授权

1. 打开 **状态栏右键菜单 > 设置 > 系统**。
2. 打开 **Enable Typing Statistics**。
3. 点击 **Open Input Monitoring Settings**，或者在系统设置中进入：
   **System Settings > Privacy & Security > Input Monitoring**。
4. 打开 **Torli Stats** 的开关。
5. 返回 Torli Stats，点击 **Recheck**；必要时退出并重新启动应用。

如果 Dashboard 显示“需要输入监控权限”，可以直接点击空状态右侧的跳转按钮。

#### 4.3 为什么每次编译更新都可能要求重新授权

Input Monitoring 不是按应用显示名称授权，而是由 macOS 根据应用的代码签名身份和系统隐私数据库管理。下面这些情况会让 macOS 把新版本视为不同的应用：

- 使用 ad-hoc 签名或未签名的本地构建；
- 每次编译生成不同的代码签名内容；
- 在本地构建版、测试版和发布版之间来回替换；
- 修改 Bundle ID、Team ID 或签名证书；
- 手动重置 TCC/隐私权限，或系统安全策略要求重新确认。

因此，**版本号本身通常不是问题，签名身份变化才是主要原因。** 对开发者来说，使用同一个 Bundle ID、同一个 Apple Developer Team 和稳定的 Developer ID 签名发布，通常可以显著减少升级后的重复授权；但 macOS 仍可能在签名身份变化、系统重置或安全策略变化后再次要求确认，应用无法保证永远不弹窗。

### 5. WakaTime OAuth Token

#### 5.1 配置方法

1. 打开 **Settings > Development**。
2. 找到 WakaTime 设置区域。
3. 打开 [WakaTime 个人 OAuth 页面](https://wakatime.com/oauth)，获取具有 `read_summaries` 权限的个人 OAuth Token。
4. 将 OAuth Token 粘贴到 Torli Stats 的安全输入框。
5. 点击 **Save & Connect**，然后打开 WakaTime 开关。

启用并配置 OAuth Token 后，应用会自动同步 WakaTime 数据；当前默认同步间隔为 30 分钟。WakaTime 的历史数据还取决于 WakaTime API 返回的范围和账户权限。

旧 API Key 无法自动转换。升级后请重新填写个人 OAuth Token；保存成功后会清理 Torli 自己保存的旧 Key，编辑器插件的 API Key 不受影响。

#### 5.2 Token 存在哪里

OAuth Token 只写入 macOS Keychain，不写入 UserDefaults、普通配置文件或 Dashboard 缓存。Torli Stats 使用以下 Keychain 项目：

- Service：`local.torli.stats.wakatime`
- Account：`oauth-token`

应用删除 OAuth Token 时会删除该 Keychain 项目。请不要把 OAuth Token 提交到 Git、写进 `Info.plist`、放进源码，或粘贴到公开的诊断信息中。

#### 5.3 为什么编译更新后可能再次要求访问 Keychain

macOS Keychain 可能将某个项目的访问权限与应用的代码签名要求关联。ad-hoc 或未签名构建的签名身份不稳定；当应用被重新编译并替换后，新的二进制可能需要再次确认 Keychain 访问，或者无法访问旧构建保存的项目。

这不是 WakaTime OAuth Token 自动失效，也不代表 Token 已发送给 Torli Stats。遇到提示时，只应允许已确认来源的 Torli Stats 访问；如果新构建仍无法读取：

1. 打开 **Settings > Development**。
2. 在 WakaTime 区域删除旧 Token。
3. 重新粘贴 OAuth Token 并点击 **Save & Connect**。

要避免在开发过程中反复遇到这个问题，应使用稳定的 Developer ID 签名，不要在同一个安装位置混用 ad-hoc 构建和发布构建。


### 6. 风扇和温度传感器

风扇转速和温度读取通过可选的特权辅助进程完成。辅助进程不是为了收集数据到服务器，而是为了在单独的高权限进程中读取 AppleSMC/IOKit 暴露的传感器信息。

#### 6.1 安装和授权

1. 确认 App 位于 `/Applications/TorliStats.app`。
2. 打开 **Settings > Monitoring**。
3. 点击 **Authorize Fan and Temperature Access**。
4. 在 macOS 管理员确认框中输入密码。
5. 安装完成后点击 **Recheck**。

辅助进程的安装位置和服务名称为：

- 程序：`/Library/PrivilegedHelperTools/TorliStatsHelper`
- LaunchDaemon：`/Library/LaunchDaemons/local.torli.stats.helper.plist`
- Mach service：`local.torli.stats.sensor`

设置页面会验证辅助进程是否可连接、签名是否有效以及协议版本是否兼容。也可以点击 **Copy Diagnostics** 复制脱敏诊断信息。

#### 6.2 为什么需要 Developer ID

当前安装脚本通过管理员权限安装系统级 LaunchDaemon。`build-app.sh` 中的默认 `-` 仅适合本地开发；系统级辅助进程的正式安装和分发需要 Developer ID 签名，并应使用经过公证的发布包。

如果传感器显示“辅助进程需要重新安装”或“签名验证失败”：

1. 确认使用的是同一来源的完整 App。
2. 在设置中点击 **Reinstall**。
3. 重新确认管理员权限。
4. 点击 **Recheck**。
5. 如果仍失败，复制诊断信息。

并不是所有 Mac 都会暴露风扇、CPU 温度或 GPU 温度传感器。辅助进程正常运行并不代表每一项传感器都一定可用。

### 7. 开机启动

打开 **Settings > System > Launch at Login** 即可启用开机启动。该功能使用 macOS `SMAppService`，从 `swift run` 启动的未打包或未签名程序可能无法注册。遇到注册失败时，应使用安装在 `/Applications` 中的签名 App。

### 8. Codex 与监控设置

在状态栏项目的右键菜单中打开“设置”。可以调整面板模块、顺序、显示密度、状态栏指标、Logo、主题和刷新策略。

Codex 支持配置多个账号及各自的 Codex Home，查看额度、重置时间和刷新状态；自动刷新有独立开关和间隔。额度请求依赖对应账号的登录状态。本地 Token 活动从已配置的 Codex Home 读取 token 计数事件，不等同于检测 CLI 进程运行时长。

手动暂停和夜间暂停会停止自动监控及 Codex/WakaTime 自动刷新，仍可手动刷新。夜间暂停默认时段为 23:30–07:00。可选的智能节能采样在连续空闲 25 分钟后降低采样频率。

社区版显示今日输入与 WakaTime 开发统计；历史分析和邮箱验证码由 Pro 扩展提供。便签和 Codex 功能属于公共核心。

#### 应用内更新

在 **设置 > 系统** 选择“检查更新”。发现新版本后，窗口会尝试显示该版本的 GitHub Release 更新说明，并提供下载安装或打开 GitHub Releases 手动下载。应用会识别常见 Homebrew 安装；无法确定来源时，请选择实际安装方式，使用自定义 Homebrew 路径时需选择对应的 `brew` 可执行文件。更新前请保存工作；当前发布包使用 ad-hoc 签名，更新后可能需要重新授予输入监控和钥匙串权限，并重新安装传感器辅助进程。

手动检查时会显示可取消的小窗口；没有更新或检查失败也会显示结果。详情窗口显示当前与目标版本，更新说明支持标题、列表与滚动查看。普通安装的下载进度来自实际收到的字节数；服务器未提供可信总大小时只显示已接收大小和不定进度，不推算百分比。校验通过后点击“安装并重新启动”才退出应用。Homebrew 准备阶段不显示虚假的下载百分比，实际下载和升级在退出后由 brew 执行。取消会停止网络下载并阻止安装；已启动的外部准备命令可能先执行结束，再清理临时文件。

下载的 ZIP 会与同一 GitHub Release 的 SHA256 校验值比对。该校验可发现传输损坏，但不是独立的发行者身份认证；当前发布包尚未使用 Developer ID 公证。只有信任发布来源时才继续。

应用内更新仅支持 `/Applications/TorliStats.app` 中的社区版，且 `/Applications` 须可写；开发版、改名或链接的应用需手动更新。更新前会保存便签，退出后再替换并重启；若新进程未能启动，更新器会尝试恢复旧版。若 Homebrew 更新或回滚失败，按提示检查保留的备份并修复 Homebrew 记录。进程启动检查不保证应用所有功能均已完成初始化；更新说明加载受 GitHub API 访问和限额影响，失败时可打开 Release 页面。

#### 加密设置备份

在 **设置 > 系统** 中选择“导出设置”，输入并确认密码后保存 `.torlibackup` 文件；密码无法找回，请妥善保管。导入时选择文件并输入密码，确认替换后应用会退出，重新打开才会应用设置。

备份包含社区版和便签偏好、开机启动状态、Codex 账号配置及路径、WakaTime OAuth 令牌；文件使用密码派生密钥和认证加密。它不包含便签正文和图片、统计历史、Codex 登录文件、Pro 私有数据或系统权限。换 Mac 后路径和显示器 ID 可能不可用，Codex 可能需要重新登录；这些数据和授权需另行迁移或设置。便签内容请使用下文的独立备份。

错误密码或损坏文件不会应用设置。开机启动状态无法确定或系统拒绝恢复时，需先在系统设置中处理。钥匙串、登录项与偏好设置不是同一个事务：如果写入及回滚均失败，应用会警告状态不确定，需检查登录项和 WakaTime 凭据。

### 9. 便签与图片

1. 从状态栏右键菜单启用便签，再选择“新建便签”或“全部便签”。便签相关入口已单独分组。
2. 在便签设置中调整屏幕边缘、显示屏、悬停行为、字号和快捷键。便签默认未启用；启用后的边缘位置默认为左侧。
3. 拖动展开便签的标题区域可将它分离为浮动窗口；在全部便签中搜索、归档和恢复便签。
4. 编辑正文时用 `⌘T` 在普通行、未完成任务 `☐`、已完成任务 `☑` 之间循环。正文保留文本标记，Markdown 样式不是完整富文本或完整 Markdown 渲染器。

默认全局快捷键：新建 `⌥⌘N`，全部便签 `⌥⌘A`，快速捕获 `⇧⌘Space`，归档库 `⌥⌘L`。可以在便签设置中修改；如果与其他应用冲突，请更换组合。

**插入图片**：在正文右键菜单选择插入图片，也可粘贴或拖入 PNG/JPEG。单张图片最多 20 MiB、4000 万像素；其他格式请先转换。

**缩放与裁剪**：选中图片后调整显示宽度，或拖动缩放手柄。裁剪支持自由比例和固定比例，按 Enter 确认、Esc 取消；编辑可用 `⌘Z` 撤销。裁剪生成新的图片资源，不承诺重启后保留原图的撤销历史。

**任务与分割线**：原生 `☐` / `☑` 和 Markdown `- [ ]` / `- [x]`（也支持 `*`、`+`）使用相同任务规则。点击 checkbox 切换完成状态；回车延续当前缩进，空任务回车结束列表。长任务换行与正文对齐，完成态只划正文。独占一行输入 `---`、`***` 或 `___` 可显示分割线（也支持 `- - -` 等带空格写法）；光标进入该行显示原始标记，关闭 Markdown 样式则保留普通文本。当前未区分 YAML Front Matter 或代码围栏内的分割线。

### 10. 便签备份与本地数据

在全部便签窗口导入或导出。导出库包含归档便签，不只包含当前搜索或筛选结果。

| 格式 | 内容与使用方式 |
| --- | --- |
| `.stickies` | 便签备份，包含图片资源，适合迁移与恢复；当前导出为 v4，可导入 v1–v4。单份备份的图片原始数据合计上限为 200 MiB。 |
| Markdown | 保留文本标记并将图片写入相对路径的附属文件夹。分享或移动时请保留文档与图片文件夹的相对位置。 |
| 纯文本 | 图片以 `[Image]` 占位，不包含图片内容。 |

Markdown 导入只读取文档目录范围内的本地图片，不下载远程图片链接。

便签目录为 `~/Library/Application Support/TorliStats/Notes`：`notes.db` 保存数据库，`note.key` 用于解密正文，`Images` 保存图片。数据库正文使用本地加密，标题等元数据、图片文件及导出的备份不在该正文加密范围内。需要迁移时优先使用导出功能；手动备份应先退出 App，并完整保留目录，不能只拷贝数据库或删除密钥。

系统监控和输入聚合数据保留在本机；启用 Codex、WakaTime 或更新检查时会访问相应服务。有关构建、签名、升级验证和发布流程，见[开发与分发指南](development.md)。

### 11. 常见问题

**Q：授权后输入统计仍显示不可用？**

A：确认授权的是当前安装的 `/Applications/TorliStats.app`，不是旧路径下的测试副本。返回设置点击 **Recheck**，仍无效时退出并重新启动 App。

**Q：WakaTime Token 明明保存了，应用却显示未配置？**

A：先确认当前启动的 App 不是另一个构建副本。若是刚更换了签名身份，在设置中删除并重新保存 Key。

**Q：风扇权限授权成功但没有转速？**

A：检查辅助进程连接、签名和协议状态；部分 Mac 没有可读取的风扇或温度传感器。使用 **Copy Diagnostics** 获取脱敏信息。

**Q：是否可以通过脚本自动打开输入监控？**

A：不可以。macOS 不允许应用或安装脚本静默授予该隐私权限，必须由用户在系统设置中确认。

**Q：本地编译是否会上传我的输入或 Notes？**

A：Torli Stats 的输入统计、系统指标和 Notes 保存在本机。WakaTime 开启后只向 WakaTime API 请求数据；OAuth Token 仍保存在本机 Keychain。

---

## English Guide

### 1. Overview

Torli Stats is a local macOS menu-bar system monitor. CPU, GPU, memory, disk, network, battery, process, and typing statistics stay on this Mac by default; the app does not send monitoring data to a Torli Stats server.

Requirements:

- macOS 15 or later
- Xcode Command Line Tools for source builds

Click the CPU/MEM values in the menu bar to open the Dashboard. Right-click the menu-bar item to refresh data, switch privacy mode, open Settings, view app information, or quit the app.

Click the speedometer beside the connection badge, then **Start test**, or open **Settings → Speed Test**. Opening either view starts no test. After server selection and idle latency checks, downloads run for 5–8 seconds and uploads for 3–5 seconds. Stable speeds shorten the test. Reaching 250 MB down or 50 MB up ends that phase early. The overall timeout is 30 seconds. Allow for probe and protocol overhead. All attempts share the same payload limits. Consider data charges.

The test compares [Cloudflare](https://speed.cloudflare.com/about), A573 in Tokyo and Clouvider in Amsterdam in parallel. It ranks servers by median latency over five requests, favoring Cloudflare within 15 ms of the fastest if its median is at most 300 ms. If the selected server exceeds 300 ms during confirmation, the other available servers are measured again once. The final fallback is Hetzner in Singapore for download and latency only. Every server contacted sees your source IP. Results and history show the selected server.

Live traffic includes test traffic. Closing the panel leaves the test running. Cancel from either view. Going offline, changing networks, enabling privacy mode, sleeping or quitting stops the test. **Test history** keeps the last 100 successful quick tests on this Mac by default. Delete individual records or confirm clearing all. Records exclude IP addresses, Wi-Fi names and proxy addresses.

Download shows steady throughput. Peak uses at least half a second of sustained transfer. Older or insufficient samples may have no peak. Results flag speeds still rising at the end of the test and show estimated data usage. Bandwidth estimates use steady download speed first and can use the sustained peak to refine a nearby tier. They cannot identify your subscription. No tier is shown when the download is still ramping up. The route score awards up to 40 points for steady download, 15 for sustained peak, 20 for upload, 15 for latency and 10 for jitter. Jitter measures the mean absolute difference between consecutive latency samples. Hover over a new score to see weights. Older grades are preserved. A download tier needs 0.5 seconds of steady download samples. An overall grade also needs 0.5 seconds of steady upload samples.

Click **Wi-Fi** or **Ethernet** on the Network card to copy your local IPv4 address and check system proxy settings, link speed, and Wi-Fi signal strength when available. Link speed can differ from actual throughput. System proxy settings cannot establish whether each connection uses a proxy or VPN.

Choose **Look up via IPQuery** to see the public IP, approximate location, and ISP. Automatic lookup when opening details is off by default and can be enabled in **Settings > Dashboard**. [IPQuery](https://ipquery.io/developers/api/) sees the IP used for the request. Results are cached in memory for 10 minutes and invalidated on network path changes. Privacy mode hides addresses, location, and ISP and disables lookups.

### 2. Quick start

Download the arm64 archive from [Releases](https://github.com/JamesLi-dev/torli-stats/releases/latest). Current packages use ad-hoc signing and are not Developer ID notarized; macOS may block first launch or request permissions again after an upgrade. Downloaded builds do not require Xcode.

Installation:

1. Move `TorliStats.app` to `/Applications`.
2. Launch the app.
3. Open Settings and enable typing statistics, WakaTime, or sensors as needed.
4. After the first authorization, quit and relaunch the app to confirm that the Dashboard and menu-bar data work normally.

Build from source:

```bash
./build-app.sh
```

The script defaults to an ad-hoc signature (`-`) and installs the app to `/Applications/TorliStats.app`, then restarts it. To build without installing:

```bash
SKIP_INSTALL=1 ./build-app.sh
```

### 3. Permission and credential overview

| Feature | macOS mechanism | Does the user confirm it? | Can the developer bypass it? |
| --- | --- | --- | --- |
| Typing activity | Input Monitoring / ListenEvent | Yes | No. The user must grant it in System Settings |
| WakaTime | macOS Keychain access | May require confirmation | No. The developer can only keep the signing identity stable |
| Fan and temperature | Admin-authorized privileged helper | Yes | No. The user must approve the administrator prompt |
| Launch at login | `SMAppService` | Managed by the system | No; signing and system restrictions still apply |

The key point is: **an app cannot silently turn on Input Monitoring or bypass Keychain and administrator authorization.** A developer can keep the Bundle ID, Apple Developer identity, and release process stable so macOS can recognize an upgrade as the same app.

### 4. Input Monitoring

#### 4.1 What Torli Stats uses it for

When typing statistics are enabled, Torli Stats uses macOS’s listen-only `CGEventTap` to calculate:

- Today’s key count
- Active typing time
- Recent one-minute KPM
- Local daily counts retained for 365 days; Community shows today, while Pro provides historical analysis

The app does not read or save typed text, characters, clipboard contents, or the text represented by a key. The implementation only counts eligible `keyDown` events; Command, Control, navigation, function, and deletion keys are excluded from the typing count. The resulting daily counts and durations are stored locally.

#### 4.2 How to grant it

1. Open **Menu-bar right-click menu > Settings > System**.
2. Turn on **Enable Typing Statistics**.
3. Click **Open Input Monitoring Settings**, or open:
   **System Settings > Privacy & Security > Input Monitoring**.
4. Enable **Torli Stats**.
5. Return to Torli Stats and click **Recheck**; relaunch the app if necessary.

If the Dashboard shows that Input Monitoring is required, use the action button on the empty state to open the relevant settings page.

#### 4.3 Why every source build may ask again

Input Monitoring is not granted based only on the app’s display name. macOS manages it through the app’s code-signing identity and the system privacy database. macOS may treat a new build as a different app when:

- the build is ad-hoc signed or unsigned;
- each local build has different signed code;
- local, test, and release builds are repeatedly swapped;
- the Bundle ID, Team ID, or signing certificate changes;
- TCC/privacy permissions are reset, or a security policy requires confirmation again.

Therefore, **the version number is usually not the root cause; the changing signing identity is.** For developers, using the same Bundle ID, Apple Developer Team, and stable Developer ID signature generally improves permission continuity across upgrades. macOS still owns the permission and may ask again after an identity change, a system reset, or a security-policy change; the app cannot guarantee that the prompt will never return.

### 5. WakaTime OAuth token

#### 5.1 Configure it

1. Open **Settings > Development**.
2. Find the WakaTime section.
3. Get a personal OAuth token with `read_summaries` permission from [WakaTime OAuth](https://wakatime.com/oauth).
4. Paste it into Torli Stats’s secure input field.
5. Click **Save & Connect**, then enable WakaTime.

After an OAuth token is configured and WakaTime is enabled, the app synchronizes WakaTime data automatically. The current default interval is 30 minutes. Available history also depends on the range and permissions returned by the WakaTime API.

Legacy API keys cannot be converted automatically. Enter a personal OAuth token after upgrading. After saving it successfully, Torli removes its own saved legacy key; editor plugin API keys are unaffected.

#### 5.2 Where the token is stored

The OAuth Token is written only to the macOS Keychain, not to UserDefaults, a normal configuration file, or the Dashboard cache. Torli Stats uses this Keychain item:

- Service: `local.torli.stats.wakatime`
- Account: `oauth-token`

Removing the OAuth Token from Settings deletes that Keychain item. Never commit the token to Git, put it in `Info.plist` or source code, or include it in public diagnostic information.

#### 5.3 Why a build update may ask for Keychain access again

macOS may associate access to a Keychain item with the app’s code-signing requirement. Ad-hoc and unsigned builds do not provide a stable identity; when the app is rebuilt and replaced, the new binary may need confirmation to access the Keychain again, or may not be able to access an item saved by the previous build.

This does not mean that the WakaTime OAuth Token has expired or was sent to Torli Stats. Only allow a Torli Stats build from a source you trust to access the item. If the new build still cannot read it:

1. Open **Settings > Development**.
2. Remove the old token in the WakaTime section.
3. Paste the token again and click **Save & Connect**.

To avoid repeated prompts during development, use a stable Developer ID signature and do not mix ad-hoc and release builds at the same install path.

### 6. Fan and temperature sensors

Fan and temperature readings are provided through an optional privileged helper. The helper is not used to send data to a server; it reads sensor information exposed by AppleSMC/IOKit from a separate process with the required privileges.

#### 6.1 Install and authorize

1. Make sure the app is at `/Applications/TorliStats.app`.
2. Open **Settings > Monitoring**.
3. Click **Authorize Fan and Temperature Access**.
4. Confirm the administrator prompt.
5. Click **Recheck** after installation completes.

The helper is installed and registered at:

- Program: `/Library/PrivilegedHelperTools/TorliStatsHelper`
- LaunchDaemon: `/Library/LaunchDaemons/local.torli.stats.helper.plist`
- Mach service: `local.torli.stats.sensor`

Settings checks helper connectivity, signature validity, and protocol compatibility. **Copy Diagnostics** copies a sanitized diagnostic report.

#### 6.2 Why Developer ID matters

The current installer uses administrator privileges to install a system-level LaunchDaemon. The default `-` in `build-app.sh` is intended for local development; formal installation and distribution of the privileged helper require a Developer ID-signed app and should use a notarized release package.

If the sensor section says that the helper needs to be reinstalled or that signature verification failed:

1. Confirm that you are using the complete app from one trusted source.
2. Click **Reinstall** in Settings.
3. Confirm administrator authorization again.
4. Click **Recheck**.
5. Copy diagnostics if the problem remains.

Not every Mac exposes readable fan, CPU-temperature, or GPU-temperature sensors. A running helper does not guarantee that every sensor will be available.

### 7. Launch at login

Enable **Settings > System > Launch at Login** to use macOS `SMAppService`. An unbundled or unsigned executable launched with `swift run` may not be able to register. If registration fails, use the signed app installed in `/Applications`.

### 8. Codex and monitoring settings

Open Settings from the menu-bar item's right-click menu. Configure dashboard modules, order, density, menu-bar metrics, logos, appearance, and refresh policies there.

Codex supports multiple accounts and their Codex Home directories, quotas, reset times, and refresh status. Automatic refresh has its own toggle and interval. Quota requests require the account's login state. Local token activity reads token-count events from configured homes; it does not measure CLI process uptime.

Manual and night pauses stop automatic monitoring and Codex/WakaTime refreshes; manual refresh remains available. The default night window is 23:30–07:00. Optional adaptive sampling reduces frequency after 25 minutes of inactivity.

Community shows today's typing and WakaTime statistics. Historical analysis and email verification codes are Pro extensions. Notes and Codex are part of the public core.

#### In-app updates

In **Settings > System**, choose **Check for Updates**. When a new version is available, the update window attempts to show its GitHub Release notes and offers download and installation or a link to GitHub Releases. The app recognizes common Homebrew installations; if the source is uncertain, select the actual installation method and, for a custom Homebrew path, its `brew` executable. Save your work first. Current releases are ad-hoc signed; after updating, you may need to grant Input Monitoring and Keychain access again and reinstall the sensor helper.

Manual checks show a compact, cancellable window, including explicit up-to-date or failure results. Details show the current and target versions and scrollable headings and lists. For manual installations, download progress uses received bytes; when a reliable total is unavailable, only received size and indeterminate progress are shown. After verification, choose **Install and Relaunch** to exit and install. Homebrew preparation does not invent a download percentage: brew downloads and upgrades after the app exits. Cancellation stops network downloads and prevents installation; an external preparation command already running may finish before temporary files are cleaned up.

The downloaded ZIP is checked against the SHA256 value from the same GitHub Release. This detects transfer corruption but is not independent publisher authentication; current releases are not Developer ID notarized. Continue only if you trust the release source.

In-app updates support only the Community app at `/Applications/TorliStats.app`, with a writable `/Applications`; update development, renamed, or symlinked copies manually. Notes are saved before the app exits; replacement and restart follow. If the new process fails to start, the updater attempts to restore the previous app. If a Homebrew update or rollback fails, follow the prompt to check the retained backup and repair Homebrew's records. A running-process check does not guarantee that every app feature has finished initializing. Release notes depend on GitHub API availability and rate limits; use the Release page if loading fails.

#### Encrypted settings backup

In **Settings > System**, choose **Export Settings**, enter and confirm a password, and save the `.torlibackup` file. Keep the password safe: it cannot be recovered. To restore, select the file and enter its password. After confirming replacement, the app quits; reopen it to apply the settings.

The password-derived, authenticated-encrypted backup contains Community and Notes preferences, the launch-at-login state, Codex account configuration and paths, and the WakaTime OAuth token. It does not contain note bodies or images, statistics history, Codex sign-in files, private Pro data, or system permissions. Paths and display IDs may not work on another Mac, and Codex may require signing in again; migrate or configure those separately. Use the separate Notes backup below for note contents.

A wrong password or damaged file does not apply settings. If the login-item status is unavailable or macOS refuses to restore it, check System Settings first. Keychain, login items, and preferences are not a single transaction: if an operation and rollback both fail, the app warns that the state is uncertain; check the login item and WakaTime credential.

### 9. Notes and images

1. Enable Notes from the menu-bar right-click menu, then choose New Note or All Notes. Notes actions have their own menu group.
2. Configure the screen edge, displays, hover behavior, font size, and shortcuts in Notes settings. Notes is disabled by default; its default edge is left.
3. Drag an expanded note's title area to detach it into a floating window. Search, archive, and restore notes in All Notes.
4. In the editor, `⌘T` cycles a plain line through an unchecked task `☐`, a checked task `☑`, and back to plain text. The body retains text markers; Markdown styling is not a complete rich-text editor or Markdown renderer.

Default global shortcuts: New Note `⌥⌘N`, All Notes `⌥⌘A`, Quick Capture `⇧⌘Space`, Archive Library `⌥⌘L`. Change them in Notes settings if another app uses the same combination.

**Insert an image:** use the editor's context menu, paste, or drag a PNG/JPEG into a note. Each image is limited to 20 MiB and 40 million pixels. Convert other formats first.

**Resize and crop:** select an image to adjust its displayed width or drag a resize handle. Cropping supports free and fixed aspect ratios; Enter commits and Esc cancels. Use `⌘Z` to undo edits. Cropping creates a new image resource; original-image undo history is not guaranteed after restarting.

**Tasks and dividers:** Native `☐` / `☑` and Markdown `- [ ]` / `- [x]` (including `*` and `+` bullets) share task rules. Click a checkbox to toggle completion. Return continues the indentation; Return on an empty task exits the list. Wrapped text aligns with the body, and completion strikes only the body. A standalone `---`, `***`, or `___` renders as a divider, including spaced forms such as `- - -`. The caret line reveals the source; disabling Markdown styling leaves ordinary text. YAML Front Matter and fenced-code contexts are not distinguished yet.

### 10. Notes backups and local data

Import or export from All Notes. A library export includes archived notes, regardless of the current search or filter.

| Format | Contents and handling |
| --- | --- |
| `.stickies` | Bundles notes and images for backup and migration. Current exports use v4; imports support v1–v4. Total raw image data is limited to 200 MiB per archive. |
| Markdown | Preserves text markers and writes images into a relative sidecar folder. Keep the document and image folder together when moving or sharing them. |
| Plain text | Replaces images with `[Image]`; image data is not included. |

Markdown import reads local images within the document's directory only; it does not download remote image URLs.

Notes live in `~/Library/Application Support/TorliStats/Notes`: `notes.db` is the database, `note.key` decrypts note bodies, and `Images` holds image files. Body encryption does not cover titles and other metadata, image files, or exported backups. Prefer the export feature for migration. For a manual backup, quit the app and preserve the whole directory; do not copy only the database or delete its key.

System monitoring and typing aggregates stay on this Mac. Enabled Codex, WakaTime, and update checks contact their respective services. See the [development and distribution guide](development.md) for builds, signing, upgrade checks, and releases.

### 11. Troubleshooting

**Q: Typing statistics remain unavailable after authorization.**

A: Confirm that you authorized the current `/Applications/TorliStats.app`, not an older test copy at another path. Click **Recheck** and relaunch the app if needed.

**Q: WakaTime says that no token is configured even though it was saved.**

A: Make sure you did not launch another build copy. If the signing identity just changed, remove and save the token again in Settings.

**Q: Sensor authorization succeeded but no fan speed is shown.**

A: Check helper connectivity, signature, and protocol status. Some Macs expose no readable fan or temperature sensors. Use **Copy Diagnostics** for sanitized information.

**Q: Can a script automatically enable Input Monitoring?**

A: No. macOS does not allow an app or installer to silently grant this privacy permission; the user must confirm it in System Settings.

**Q: Will a local build upload my input or Notes?**

A: Torli Stats keeps typing statistics, system metrics, and Notes on this Mac. When WakaTime is enabled, it requests data only from the WakaTime API; the OAuth Token remains in the local Keychain.
