# Agent Note: 发布 SHA256SUMS 并在端侧校验下载的 Release 资产

Status: implemented

## Problem

内置 Node.js 下载已经通过官方 `SHASUMS256.txt` 做 SHA-256 校验，但 `dsh-termux-runtime.tar.gz` 与 `dsh-termux-patches.tar.gz` 在 `packaging/install.sh`、`scripts/update.sh`（`stage_patch_set`）与 `scripts/staging.sh`（`cmd_install -r`）中仅依赖 HTTPS 传输与 tar 自身 CRC，未校验发布方生成的哈希清单。一旦 Release 资产被意外替换或下载损坏，端侧无法在解压与执行前察觉。

## Decision

1. 在 `packaging/package-runtime.sh` 的 `stage` 阶段生成 `SHA256SUMS`（优先 `sha256sum`，回退 `shasum -a 256`），覆盖 `dsh-termux-runtime.tar.gz`、`install.sh` 以及（未传 `--no-patchset` 时的）`dsh-termux-patches.tar.gz`，并在 `GITHUB_ENV` 中导出 `CHECKSUM_FILE=SHA256SUMS`。
2. 同步更新发布链路工作流：
   - `.github/workflows/release.yml` 与 `.github/workflows/pre-release.yml` 上传并发布 `SHA256SUMS`。
   - `.github/workflows/candidate-artifact.yml` 将 `SHA256SUMS` 一并拷入 `candidate-evidence/` 并校验非空。
   - `.github/workflows/update-release-assets.yml` 若证据目录含 `SHA256SUMS` 则校验三项资产；否则从已通过校验的候选产物生成 `SHA256SUMS`，并随资产一并 `--clobber` 上传。
3. 在 `lib/common.sh` 新增 `dsh_verify_release_sha256 <file> <asset_name> <sums_url> <work_dir>`，并在 `packaging/install.sh` 内置同语义的独立函数 `install_sha256_file` / `install_verify_download_sha256`（保证 `install.sh` 在解压 tarball 前可独立执行，不改动 `dsh-ui-embed` 区块）：
   - HTTP `200` 且匹配 64 位十六进制 SHA-256：返回 `0`。
   - HTTP `404`（不含 `SHA256SUMS` 的历史 Release）：默认输出警告并返回 `2` 放行；设置 `DSH_REQUIRE_CHECKSUM=1` 时返回 `1` 强制中止。
   - 其他 HTTP 状态码（如 `500`）、网络失败、条目缺失或哈希不一致：返回 `1` 中止。
4. 在 `packaging/install.sh`、`scripts/update.sh` 与 `scripts/staging.sh` 下载资产后立即调用校验逻辑。
5. 在 `tests/unit.sh` 补充 `dsh_verify_release_sha256` 与 `install.sh` 离线 mock 下载用例（覆盖 `200` 匹配/不匹配/缺失、`404` 默认/严格、`500`）。

## Alternatives considered

- **HTTP `404` 直接中止安装**：会导致包含 `v3.1.3` 在内的所有历史 Release tag 无法再通过 `install.sh -r <tag>` 或 `staging.sh -r <tag>` 安装，兼容成本过高；采用默认告警放行 + `DSH_REQUIRE_CHECKSUM=1` 可按需强制。
- **仅在 Release Notes 文本中列出哈希**：无法在自动化脚本（`install.sh`、`dsh update`、`staging.sh`）中实现下载即校验，只能供人工比对。

## Consequences

- 新版正式/预发布 Release 均附带机读 `SHA256SUMS`，三个端侧下载入口在解压前都会自动验证完整性。
- 非 `404` 的校验拉取失败不会静默降级，防止中间故障绕过校验。
- 历史旧 tag 仍可安装，同时会收到明确警告提示；对安全性要求严格的场景可导出 `DSH_REQUIRE_CHECKSUM=1`。
