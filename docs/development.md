# Development and distribution / 开发与分发

[使用指南 / User guide](user-guide.md) · [架构 / Architecture](../ARCHITECTURE.md)

当前 CI 发布 arm64 包，使用 ad-hoc 签名，尚未配置 Developer ID 公证与 stapling。以下 Developer ID 流程是正式分发的准备工作，不代表现有下载包已公证。

Current CI publishes an ad-hoc-signed arm64 archive. Developer ID notarization and stapling are not configured; the guidance below describes preparation for that distribution path.

## 验证 / Validation

```bash
swift test
python3 scripts/check-community-boundary.py
```

## 开发者发布指南

### 必须保持稳定的身份

发布和升级时请保持：

- `CFBundleIdentifier` 不变，目前是 `local.torli.stats`；
- 使用同一个 Apple Developer Team；
- 使用稳定的 Developer ID Application 证书；
- App 和内置的 `TorliStatsHelper` 使用一致、可验证的签名；
- 不要让用户在同一个路径混用 ad-hoc、本地调试和正式发布版本；
- 版本升级只改变版本号和构建内容，不随意更换 Bundle ID 或签名主体。

### 使用 Developer ID 构建

在已经安装 Developer ID Application 证书的机器上，可以将签名身份传给当前构建脚本：

```bash
security find-identity -v -p codesigning

CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./build-app.sh
```

当前脚本默认是 ad-hoc 签名：

```bash
./build-app.sh
# 等价于使用 CODE_SIGN_IDENTITY=-
```

这适合本地开发和 UI 调试，但不适合作为需要长期保留 TCC/Keychain 身份的正式更新渠道。

### 发布前检查

正式发布前至少应完成：

```bash
codesign --verify --deep --strict --verbose=2 TorliStats.app
spctl --assess --type execute --verbose=4 TorliStats.app
plutil -lint TorliStats.app/Contents/Info.plist
```

还应在干净用户账户或测试 Mac 上验证以下升级路径：

1. 安装旧的 Developer ID 版本。
2. 授予 Input Monitoring 权限并保存 WakaTime Token。
3. 安装新的 Developer ID 版本覆盖旧版本。
4. 确认输入统计仍能工作，且 WakaTime Token 不需要重新录入。
5. 单独测试传感器辅助进程的重新安装和版本升级。

当前仓库的 `build-app.sh` 负责构建、复制资源、签名和本地安装；正式的 Developer ID 证书管理、Hardened Runtime、notarization、stapling 和发布包上传仍属于发行环境配置的一部分，不能由用户授权替代。


## Changelog 工作流

可通过已安装的 `codex` 或 `claude` CLI，根据已暂存的变更在本地起草 Changelog：

```bash
git add <文件>
./scripts/generate-changelog.sh
# 检查生成内容后再暂存。
git add CHANGELOG.md
```

脚本只分析已暂存的变更；也可通过 `AI_CHANGELOG_COMMAND` 指定其他从标准输入读取、向标准输出写入内容的命令。提交前必须人工检查生成内容。脚本会写入一个 `[Unreleased]` 条目，并把旧 Changelog 备份到 `.gitignore` 排除的 `.changelog-backups/` 目录。可通过 `./scripts/setup-git-hooks.sh` 和 `AI_CHANGELOG_ON_COMMIT=1` 启用可选的提交前 Hook。

## 构建与发布自动化

### 首次配置更新签名

仅在尚未建立签名密钥时，在可信 Mac 的仓库根目录执行一次。先确认 `gh` 已登录并有权管理该仓库的 Actions secrets。

```bash
keys="$HOME/.torli-update-keys"
mkdir -p -m 700 "$keys" &&
  swift scripts/update-signing.swift generate "$keys/community.key" &&
  gh secret set TORLI_UPDATE_PRIVATE_KEY --repo JamesLi-dev/torli-stats < "$keys/community.key"
```

生成器以 0600 权限新建文件，拒绝覆盖已有文件。加密备份这份 Base64 编码的 32 字节 Ed25519 种子。若上传失败，使用同一文件重试最后一条命令。不要将文件放进仓库、构建产物或日志。各发行版使用独立密钥。恢复配置时必须使用原密钥，直接换钥会导致已安装的客户端拒绝更新。

发布工作流自动推导公钥，在签署 App 前写入 `TorliUpdatePublicKey`。除首次从 `v2.1.0` 过渡外，工作流会用该公钥验证上一正式版的 ZIP 和签名，验证失败就停止。每个新版本同时发布 ZIP、`SHA256SUMS` 和 `<ZIP>.sig`。签名为 64 字节原始 Ed25519 签名，签名内容为小写 SHA-256、两个空格、ZIP 文件名和一个换行符。不要重新压缩或重命名已签名的文件。

2.1.0 和未配置公钥的本机构建仍使用旧安装逻辑，首次升级可能出现 App Translocation。安装带公钥的版本后，下一次应用内直接更新才会强制验签。这套流程不改变 macOS 代码签名、公证和 Homebrew 的更新方式。

### 发布新版本

`VERSION` 是用户可见的语义化版本来源，可使用以下命令升级：

```bash
./scripts/bump-version.sh major  # 1.2.3 → 2.0.0
./scripts/bump-version.sh minor  # 1.2.3 → 1.3.0
./scripts/bump-version.sh patch  # 1.2.3 → 1.2.4
```

提交生成的 `VERSION`、`Info.plist` 和已检查的 Changelog 后，将它们推送到 `main`。GitHub Actions 只在 `main` 上运行：它会构建 arm64 App 压缩包；若该版本尚未发布，则自动创建对应的 `vX.Y.Z` 标签和 GitHub Release。请不要依赖手动推送版本标签来触发工作流。

社区版 Homebrew Cask 维护在独立仓库 [torli-dev/homebrew-torli-stats](https://github.com/torli-dev/homebrew-torli-stats)，不包含 Pro。本仓库随新 Release 上传 ZIP 的 `SHA256SUMS`；Tap 工作流每小时或手动检查最新公开 Release，下载实际 ZIP 后计算 SHA256 并更新 Cask。同步只需 Tap 自身的 `GITHUB_TOKEN`，无需跨仓库写入凭据；若 Tap 分支保护阻止 Actions 推送，需要维护者处理后重新运行。

当前为 ad-hoc 签名、未经公证，安装提示仍可能出现；不要将 Homebrew 安装描述为绕过 Gatekeeper。Cask 卸载不会卸载传感器辅助进程。Pro 与社区版目前共用 Bundle ID 和安装路径，属于原地替换而非并行安装；Pro 产物在私有仓库发布，不应放入公共 Cask。若要提供 Pro Cask，须先确定面向用户的授权下载源和更新机制；并行安装还需要单独设计身份、数据与 Helper 的隔离和迁移。

Pro 固定引用社区核心的提交；本次设置备份不会自动进入已发布的 Pro，需公共核心合并后按 Pro 的核心同步流程更新并验证。备份当前只覆盖公共设置和 WakaTime OAuth，不迁移 Pro 专属邮箱或设备绑定的 TOTP 数据。


## Developer distribution guide

### Keep the identity stable

For release and upgrade continuity, keep the following unchanged:

- `CFBundleIdentifier`, currently `local.torli.stats`;
- the Apple Developer Team;
- the Developer ID Application certificate;
- a consistent, verifiable signature for both the app and the embedded `TorliStatsHelper`;
- the installation source at a given path; do not mix ad-hoc, debug, and release builds;
- the identity while changing only the version and build contents for an upgrade.

### Build with Developer ID

On a Mac with a Developer ID Application certificate installed, pass the signing identity to the current build script:

```bash
security find-identity -v -p codesigning

CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./build-app.sh
```

The current script defaults to ad-hoc signing:

```bash
./build-app.sh
# equivalent to CODE_SIGN_IDENTITY=-
```

That is suitable for local development and UI debugging, but not as a long-term update channel that must preserve TCC and Keychain identity.

### Pre-release checks

At minimum, verify the signed app before release:

```bash
codesign --verify --deep --strict --verbose=2 TorliStats.app
spctl --assess --type execute --verbose=4 TorliStats.app
plutil -lint TorliStats.app/Contents/Info.plist
```

Also test this upgrade path on a clean user account or test Mac:

1. Install the previous Developer ID build.
2. Grant Input Monitoring and save a WakaTime Token.
3. Install the new Developer ID build over the previous one.
4. Confirm that typing statistics still work and the WakaTime token does not need to be entered again.
5. Test sensor-helper reinstallation and upgrade separately.

The repository’s current `build-app.sh` builds the app, copies resources, signs it, and can install it locally. Developer ID certificate management, Hardened Runtime, notarization, stapling, and release-upload configuration remain part of the distribution environment; user authorization cannot replace them.


## Changelog workflow

`CHANGELOG.md` entries can be drafted locally from staged changes:

```bash
git add <files>
./scripts/generate-changelog.sh
# Review the generated entry, then stage it.
git add CHANGELOG.md
```

The script uses `codex` when available and otherwise `claude`; `AI_CHANGELOG_COMMAND` can provide another stdin-to-stdout command. Review every generated entry before committing. The script writes an `[Unreleased]` entry and backs up the previous changelog under the ignored `.changelog-backups/` directory. An optional hook is available with `./scripts/setup-git-hooks.sh` and `AI_CHANGELOG_ON_COMMIT=1`.

## Build and release automation

### Set up update signing once

On a trusted Mac, run the commands in [首次配置更新签名](#首次配置更新签名) from this repository with an authenticated GitHub CLI. Store an encrypted backup of the original key outside the checkout. The generator creates a new mode-0600 file containing a Base64-encoded 32-byte Ed25519 seed and refuses to overwrite an existing file. Use a separate key for each edition. To retry an upload or restore the Actions secret, reuse the original file.

CI derives the public key from `TORLI_UPDATE_PRIVATE_KEY` and embeds it as `TorliUpdatePublicKey` before signing the app. After the initial transition from `v2.1.0`, CI verifies the previous release with the same key. Each release ships the ZIP, `SHA256SUMS` and `<ZIP>.sig`. The raw 64-byte signature covers the lowercase SHA-256 digest, two spaces, the exact ZIP basename and a final LF. Preserve all three files unchanged.

The 2.1.0 updater and unpinned local builds retain their existing installation behavior. App Translocation can still occur on the first upgrade. Direct updates from a pinned build require a valid signature. Apple code signing, notarization and Homebrew remain separate.

### Publish a new version

`VERSION` is the source of truth for the user-visible semantic version. Bump it with:

```bash
./scripts/bump-version.sh major  # 1.2.3 → 2.0.0
./scripts/bump-version.sh minor  # 1.2.3 → 1.3.0
./scripts/bump-version.sh patch  # 1.2.3 → 1.2.4
```

Commit the resulting `VERSION`, `Info.plist`, and reviewed changelog changes, then push them to `main`. The GitHub Actions workflow runs on `main`, builds an arm64 archive, and—when that version has not already been released—creates the matching `vX.Y.Z` tag and GitHub Release automatically. Do not rely on manually pushing a version tag to start the workflow.

The Community Homebrew Cask is maintained in the separate [torli-dev/homebrew-torli-stats](https://github.com/torli-dev/homebrew-torli-stats) repository; it does not distribute Pro. This repository publishes `SHA256SUMS` with new releases. The tap checks the latest public Release hourly or on manual dispatch, downloads the actual ZIP, and computes its SHA256 before updating the Cask. Synchronization uses only the tap's own `GITHUB_TOKEN`, with no cross-repository write credential; a protected tap branch may require maintainer intervention.

The app remains ad-hoc signed and unnotarized: Homebrew does not bypass Gatekeeper. Cask uninstall does not remove the sensor helper. Pro and Community currently share a bundle ID and installation path, so they replace each other rather than run as isolated installations. Pro is published in a private repository and must not be added to the public Cask. A Pro Cask needs an authorized customer download and update channel; side-by-side installation also requires a separate identity, data and helper isolation, and migration design.

Pro pins a Community core revision. This settings-backup change does not appear in already released Pro builds; merge the core first, then update and validate Pro through its core-sync process. The backup covers shared settings and WakaTime OAuth, not Pro-specific mail or device-bound TOTP data.

