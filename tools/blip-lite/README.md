# Torli Blip Lite

独立的 macOS arm64 测速进程。源自 [Blip v0.12.0](https://github.com/picogeeks/blip/tree/307e83fe41375f80ef41026023602f300e4c1fa8)，保留上游 [MIT 许可](LICENSE)。公共打包脚本将签名后的引擎放入 Contents/Helpers，用户不需要安装 Rust。App 仅在用户点击开始时使用快测参数。

## 验证范围

- 保留 Blip 的延迟采样、并行下载、上传确认、吞吐估算、抖动、负载延迟和评分。完整模式可用 UDP STUN 探测丢包。快测只用 HTTPS，HTTP 探测失败率不能当作 UDP 丢包率。
- 删除 TUI、通用 CLI 框架、历史数据库、配置文件、更新检查、导出、自建服务器、节点列表、IP 资料请求、网关诊断和动态节点发现。禁用自动重定向，使用 macOS 原生 TLS 验证证书。无须另装 OpenSSL。
- 每个方向的所有并发流共享一个数据预算，请求前预留字节，不根据实测速度提高上限。预算只计算测速负载，实际网络流量包含协议开销和探测流量。

## 构建和测试

在此目录执行。首次构建需下载锁定的依赖。单元测试不访问公网，其中一项需要允许本机 UDP 回环通信。

```sh
cargo fmt --check
cargo test --locked --release
cargo build --locked --release
wc -c target/release/torli-blip
otool -L target/release/torli-blip
```

无参数启动输出参数错误和用法，不发起请求。以下选项会主动发起测速，所有接触的服务端均可见请求来源 IP。

快测总时限 30 秒。并行预热 Cloudflare、东京 A573 和阿姆斯特丹 Clouvider，按各节点预热后 5 次有效 HTTP 延迟的中位数排序。Cloudflare 延迟不超过 300 ms、与最快节点相差不超过 15 ms 时优先。传输前复测入选节点 5 次。若中位延迟超过 300 ms，并行复测其他可用节点一次，按最新中位数选择最快的节点。最后尝试新加坡 Hetzner，验证 206 和 Content-Range，只测下载和延迟。各节点共享下载额度，取得下载结果后不再换站。上传失败时保留下载，上传速度为空。完整模式固定使用 Cloudflare，负载延迟和 UDP 探测仅在完整模式开启。

| 选项 | 行为 |
| --- | --- |
| `--quick` | 下载 5～8 秒、最多 250 MB，上传 3～5 秒、最多 50 MB，整次超时 30 秒 |
| `--full SECONDS MB STREAMS both` | 每方向 2～60 秒、50～10000 MB，并发 0 表示自动或指定 1～16，启用负载和 UDP 探测 |
| `--full SECONDS MB STREAMS down` | 同上，仅下载，结果中上传速率为空 |

完整模式供引擎测试，社区版界面仅提供快速测速。

## 实测结果

macOS arm64，Rust 1.96.0，十进制 MB。原版和精简版使用同一台机器分别构建。精简版开启 LTO、单个代码生成单元、移除符号和 panic abort。

| 构建 | 可执行文件字节数 |
| --- | ---: |
| 上游 v0.12.0 默认 release 本机构建 | 8,017,168 |
| 精简版 opt-level = s | 770,640 |
| 精简版 opt-level = z | 705,888 |

使用 Torli Stats v1.16.0 arm64 的两份临时副本，一份保持空白，另一份将引擎放入 Contents/Helpers 并将 MIT 文本放入 Contents/Resources/Licenses。对两份副本采用相同的 ad-hoc 重签名流程、严格签名验证和发布流程的 ditto ZIP 参数。

| 社区版 | 对照 | 加入精简版 | 增量 |
| --- | ---: | ---: | ---: |
| ZIP 字节数 | 5,248,746 | 5,598,770 | 350,024 |
| App 文件总字节数 | 13,094,214 | 13,797,702 | 703,488 |

重签名会改变部分文件大小，应比较同环境、同签名的两组副本。以上结果不含未来 SwiftUI 界面和历史存储代码。

## 事件和快测规则

App 使用 `--id <32 位十六进制任务 ID> --quick`。关闭输入管道请求取消，进程退出后回收。独立执行时 ID 为 `standalone`。标准输出每行一个 JSON，协议版本为 1，未知附加字段可忽略。未知版本、任务不符、损坏、重复终态或缺少终态都视为失败。每行至多 16 KiB，全程最多 256 KiB。成功需要唯一的 result 和退出码 0。一般错误退出码 1，参数错误退出码 2。示例为相互独立的事件，省略未使用的扩展字段。

```jsonl
{"version":1,"id":"standalone","event":"sample","node":"libre-tokyo","phase":"download","elapsed_ms":1200,"mbps":79.1}
{"version":1,"id":"standalone","event":"result","elapsed_ms":7200,"result":{"node":"libre-tokyo","ping_ms":18,"down_mbps":79.5,"up_mbps":39.2,"jitter_ms":2,"actual_down_mb":30,"actual_up_mb":15,"download_only":false,"timings":{"down_steady_secs":2.75,"up_steady_secs":1.65}}}
{"version":1,"id":"standalone","event":"result","elapsed_ms":2800,"result":{"ping_ms":18,"down_mbps":932,"up_mbps":null,"jitter_ms":null,"actual_down_mb":50,"actual_up_mb":0,"download_only":false,"timings":{"down_steady_secs":0.18,"up_steady_secs":0}}}
{"version":1,"id":"standalone","event":"error","code":"timeout"}
{"version":1,"id":"standalone","event":"error","code":"denied"}
```

损坏样例为 `{"version":1,"id":"standalone","event":"result"}`，缺少结果体，禁止保存。缺失读数以空值表示，不能替换为 0。快测初始预热 250 ms，新增连接时可能延长。下载有效窗口至少 500 ms 才估算带宽。评级还要求上传有效窗口至少 500 ms。下载从 4 条连接起步。预热结束后，连续三个至少 650 ms 的窗口速度差不超过最低值的 15% 且均为正时，达到最短时长即可停止。上传以服务端确认的字节数判断。达到流量上限会立即结束该方向。

可选字段 `down_peak_mbps` 取预热后 0.5～1 秒滑动窗口的最高速率，至少 4 次读取有增量，单次增量不能超过窗口总量的一半。无有效窗口时不补值。`down_ramping` 标记末段中位速度超过前段的 1.4 倍。档位先按稳态下载匹配 ±10%，无匹配时将峰值高出稳态的部分按 40% 计入参考速度，最多上调 10%。若下载结束时仍明显爬升，新记录只显示实测速率，不估算签约带宽。

选点时 phase 为 selecting。样本和结果的 node 可为 cloudflare、libre-tokyo、libre-amsterdam 或 hetzner-sin。旧结果没有 node 时默认 cloudflare。

规则 3 保存综合分数和抖动，规则 1、2 的旧记录保留原评级，不补算。各项按下表分段线性插值，超出末档的分数保持不变。各项相加后四舍五入到整数。

| 指标 | 测量值 | 对应得分 |
| --- | --- | --- |
| 稳态下载 Mbps | 0、10、50、100、200、500 | 0、8、22、30、35、40 |
| 持续下载峰值 Mbps | 同下载，缺失时按稳态速度计分 | 下载曲线得分 × 15/40 |
| 上传 Mbps | 0、2、10、20、50 | 0、4、15、17、20 |
| 空闲延迟 ms | 0、20、40、80、150、300、600 | 15、15、13、10、7、3、0 |
| 抖动 ms | 0、5、10、20、40、100 | 10、10、9、7、4、0 |

90～100 分为极佳，80～89 分为优秀，65～79 分为良好，45～64 分为一般，低于 45 分为较差。缺失上下行、空闲延迟或抖动时不评分。抖动是最终节点连续 5 次读数中相邻延迟差绝对值的平均值。延迟超过 80 ms、抖动超过 40 ms 分别提示。延迟超过 300 ms 时显示结果仅供参考。

## 同步与验证

在本目录使用 Rust 1.96.0、rustfmt、Git、GitHub CLI 和 Python 3。常规打包从仓库源码和 Cargo.lock 构建，首次构建需要获取锁定的 crate。打包会验证源码清单并根据 Darwin 依赖图生成 MIT 和 Unicode 许可文本。

```sh
python3 -B scripts/sync.py --local
python3 -B scripts/sync.py
python3 -B scripts/test_sync.py
python3 -B scripts/verify.py --swift
```

- `--local` 只检查本地文件。无参数时从 GitHub 核对采用的标签、提交和解包后文件摘要，在临时目录逐个重放补丁并比较生成文件。已有原始源码时可传 `--source PATH` 离线验证。
- `--check` 对比从已采用提交到每个后续稳定版的变化，会在当前工作树写入候选源码及清单。只在独立分支运行。只涉及终端主题、界面、历史或更新检查时在检查摘要记录跳过原因。依赖、许可和新增请求需单独评审，补丁冲突时保持原基线。同步 PR 复用 automation/blip-sync 分支，需人工审核合并。回退时一并恢复上游清单、补丁、源码和依赖锁。
- 调整生成文件时，先从固定上游原文按序应用现有补丁，新增相对上一步的统一差异，再更新清单中对应文件的 SHA-256。不要直接覆盖本地协议、测试或依赖清单。
- 验证脚本在临时副本中将目标替换为回环地址。覆盖主站拒绝、备用节点排序与切换、Range 校验、上传失败、HTTP 重定向拒绝、下载和上传预算、取消、低样本、限速、仅下载和模拟 UDP。传入 `--swift` 时 Swift 服务会启动该副本，检查真实进程通信和本地记录。正常打包和正式引擎均不接受自定义测速地址。
- 单独检查主站 TLS 时显式执行 `cargo test --locked --release cloudflare_tls -- --ignored`，向同一站点各收发 1 KiB。Cloudflare 可能要求浏览器验证，快测遇到 403 时会停止访问该站并尝试备用节点。参阅[服务说明与隐私政策](https://speed.cloudflare.com/about)。本地源代码许可不代表服务提供可用性承诺。
