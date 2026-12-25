# 双语累积更新日志、CI 上游日志预编译、文档防漂移与启动期更新提示

## Status

Implemented

## Context

此前 `dsh-termux` 与上游 `@deepseek-ai/dsh` 更新互相异步，但存在四处体验与维护缺口：

1. **跨版本更新缺少摘要**：旧版 `RELEASE_NOTES.md` 仅保留当前单版正文，用户跨版本运行 `dsh update patches` 或 `dsh update` 时无法获知中间版本积累的功能与升级注意事项。
2. **上游 `dsh` Release Note 在手机端直连受限且易使客户端膨胀**：直接从终端访问 `api.github.com` 易在共享代理 IP 上命中未认证 403 限流，而在客户端解析 `releases.atom` HTML/XML 又会让 `lib/changelog.mjs` 膨胀到近千行。
3. **启动 `dsh` 时缺少轻量更新提示**：上游 `@deepseek-ai/dsh` 处于高频开发期，新版本在 `latest` / `next` / `alpha` 之间不规则推进；用户打开 `dsh` 时希望得到轻量提醒，但 Android Termux 受 Phantom Process Killer 限制，不宜在包装器中派生后台守护进程。
4. **双语文档与补丁文档缺少防漂移约束**：修改 `README.md` 易遗漏 `README.en.md`，改动 `patches/rules.mjs` 或 `lib/common.sh` 环境修复函数也易与 `PATCHES.md` 脱节。

## Decision

### 1. 双语累积 `CHANGELOG.md` / `CHANGELOG.en.md` 与轻量终端渲染

- 以仓库根目录 [CHANGELOG.md](../../../../CHANGELOG.md)（中文）与 [CHANGELOG.en.md](../../../../CHANGELOG.en.md)（英文）取代单版 `RELEASE_NOTES.md`，按 `## vX.Y.Z (YYYY-MM-DD)` 倒序维护；一级 `- ` 列表项作为跨版本摘要，缩进子项保留给完整视图，`### 升级提示` / `### Upgrade Notes` 优先高亮。
- 新增零依赖 [lib/changelog.mjs](../../../../lib/changelog.mjs)（`release-body` 与 `local` 子命令），内置同时支持 CJK（2 列宽度、字间断行）与英文（1 列宽度、词边界断行）的悬挂折行渲染器，并在 `< 64` 列 Termux 窄屏自动收紧边距与双行堆叠页脚。
- 两份文件均打入 `dsh-termux-patches.tar.gz` 与 `dsh-termux-runtime.tar.gz`；[release.yml](../../../../.github/workflows/release.yml) 自动提取当前版本中英文正文发布 GitHub Release，并在打包时尽最大努力附带 `upstream-notes` 离线基线。
- 面向已有 `v3.1.3` 老用户保留 `_ensure_local_changelog_assets` 首跳自愈逻辑，自动补齐首次升级时旧版 `dsh_install_machinery` 未拷贝的 `lib/changelog.mjs` 与 `CHANGELOG*.md`。

### 2. CI 每日预编译上游 `dsh` 双语更新日志（客户端零解析膨胀）

- 新增 CI/开发专用脚本 [packaging/sync-upstream-changelog.mjs](../../../../packaging/sync-upstream-changelog.mjs)（不随运行时分发）：在 GitHub Actions 中使用 `GITHUB_TOKEN`（无未认证 403 限流）拉取 `deepseek-ai/deepseek-harness` `dsh-v*`（`>= 0.2.2-rc.5`）的原生 Markdown Releases，拆分 `<h3 id="cn-...">` / `<h3 id="en-...">`，去除冗余 `@author` 与 `Full Changelog:` 尾注，编译为与本项目完全同格式的 `UPSTREAM_CHANGELOG.md` 与 `UPSTREAM_CHANGELOG.en.md`。
- 在 [patch-check.yml](../../../../.github/workflows/patch-check.yml) 新增仅在 `schedule` / `workflow_dispatch` 触发的 `sync-upstream-notes` job（独立声明 `permissions: contents: write`，不影响 PR 供应链隔离），仅在内容变化时提交至独立孤儿分支 `upstream-notes`（零污染 `main` 历史与 Releases 列表）。
- [scripts/update.sh](../../../../scripts/update.sh) 的 `show_upstream_update_notes` 与 `dsh update notes dsh` 直接通过 `raw.githubusercontent.com/.../upstream-notes/` 刷新本地缓存并复用同一套 `lib/changelog.mjs local` 渲染跨版本摘要/全文；离线或目标版本尚未同步时静默回退到 GitHub Release/Compare 链接。

### 3. 贴合 Termux 实际习惯的语言优先级

- `_resolve_notes_lang` 严格按 `--lang zh|en`（单次覆盖） > `DSH_LANG`（环境变量持久覆盖） > Android `getprop persist.sys.locale` > `LC_ALL`/`LANG` > `en` 解析：避免中文手机用户在 Termux 中为兼容 CLI 而设置 `LANG=en_US.UTF-8` 时被误判为英文，且安装过程零额外交互提问、零新增配置文件。

### 4. `dsh` 包装器同步启动期更新检测（快照字段差分）

- 在 [lib/common.sh](../../../../lib/common.sh) 的 `write_dsh_wrapper` 中，对交互式终端（`[ -t 2 ]`、非 `--version`/`-h`/`help`、未设 `DSH_NO_UPDATE_CHECK=1`）同步调用 `scripts/update.sh _wrapper-check`（零后台 `&` 进程、零 `node` 派生，纯 `curl` + `sed`、2–3 秒超时）。
- `$RUNTIME_DIR/.update-check` 记录上次见过的 `SEEN_TERMUX` 与 `SEEN_DSH_{LATEST,NEXT,ALPHA}`：首次运行静默播种上游快照，之后任意渠道字段变更且不等于当前已装版本即按窄/宽屏风格提醒一次（同一版本仅提示一次），升级完成后由 `_sync_update_check_snapshot` 同步刷新快照。

### 5. 轻量化文档防漂移机制（`tests/doc-sync.mjs`）

- 新增单份清单 [tests/doc-sync.json](../../../../tests/doc-sync.json) 与零依赖校验脚本 [tests/doc-sync.mjs](../../../../tests/doc-sync.mjs)，接入 `tests/run.sh docs`：
  - **双语章节配对**：对 `README.md` ↔ `README.en.md`、`CHANGELOG.md` ↔ `CHANGELOG.en.md` 校验 `##` 章节结构与代码块外文本 SHA-256 哈希，单侧漏改即时报错定位。
  - **`PATCHES.md` 代码符号绑定**：直接 `import { PATCH_RULES }` 对 `patches/rules.mjs` 按规则 `id` 算内容哈希，对 `lib/common.sh` 的 6 个环境修复函数按具名函数体算哈希，并确保每条规则 ID 均已写入 `PATCHES.md`（不依赖脆弱行号）。
  - **`CHANGELOG` 绑定 `VERSION`**：强校验中英文 `CHANGELOG` 顶部区块均为 `v$(cat VERSION)`。

## Alternatives considered

- **在客户端脚本内直接抓取/解析 GitHub API 与 `releases.atom` HTML**：此前尝试过，导致 `lib/changelog.mjs` 膨胀至 948 行且受未认证 API 403 限流影响；将上游编译前移到每日 CI 孤儿分支后，客户端零上游解析代码且彻底避开 API 限流。
- **在 `CHANGELOG.md` 中手工或 CI 硬换行到固定列宽**：不同手机 Termux 列宽各异且会破坏 GitHub Release 网页排版；保留自然单行 Markdown 并在渲染层用约 50 行 JS 做中英文悬挂折行可兼顾所有终端宽度与网页阅读。
- **`PATCHES.md` 按文件行号哈希、`CHANGELOG.md` 按 git commit hash 追踪**：行号在增删注释时会引发级联误报，commit hash 存在鸡生蛋循环并干扰发版前的中间提交；改用规则 ID/函数体内容哈希 + `VERSION` 绑定彻底消除噪音。
- **使用后台子进程异步检测更新或锁定单一 npm 渠道并比较跨渠道 SemVer**：后台进程在 Android Termux 上易触发 Phantom Process Killer，锁定单一渠道不符合上游跨通道推进节奏；同步短超时 + 多渠道快照差分最安全准确。

## Verification

- `bash tests/run.sh static --require-shellcheck`（`bash -n`、ShellCheck 0 警告、帮助哨兵、`build-patchset.sh --list`、Node 脚本语法、YAML 合法性）
- `bash tests/run.sh unit`（涵盖 `lib/changelog.mjs` 双语悬挂折行、`sync-upstream-changelog.mjs` 离线编译、`getprop > LANG` 语言优先级、`update.sh notes [dsh]`、双轨更新摘要与 `_wrapper-check` 提醒一次）
- `bash tests/run.sh docs`（相对链接/锚点 + `tests/doc-sync.mjs` 双语章节哈希、`PATCHES.md` 规则/函数哈希、`CHANGELOG == VERSION`）
- 在 Termux 真机隔离环境 `dsh-staging`（`~/.local/opt/dsh-termux-staging`）实测 `COLUMNS=46` 下的中英文与上游 `dsh` 更新日志展示效果，未触碰主运行时 `~/.local/opt/dsh-termux`
