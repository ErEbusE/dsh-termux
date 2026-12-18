# Agent Note: 为 README 新增矢量 Logo、真实 PTY 终端演示 SVG 与徽章

Status: implemented

## Problem

`README.md` 与 `README.en.md` 此前为纯文本结构，缺少直观展示项目视觉风格与真实运行效果的元素：`packaging/install.sh` 与 `scripts/update.sh` 具备完整的 DeepSeek Harness TrueColor 渐变进度条、状态轨和 `dsh` 像素完工横幅，但读者在执行安装前无法看到实际终端体验；同时也缺少统一的顶栏 Logo 与精简状态徽章。

## Decision

1. **零依赖生成脚本（`assets/generate.py`）**：
   - 使用纯 Python 3 标准库实现 `assets/generate.py`，在 `$TMPDIR` 隔离环境中以真实 `pty.openpty()`（`TERM=xterm-256color`、`COLORTERM=truecolor`、`COLUMNS=68`）离线运行真实的 `packaging/install.sh` 与 `scripts/update.sh -y`，解析其 TrueColor ANSI 输出并生成 `assets/demo-install.svg`（~26 KB）与 `assets/demo-update.svg`（~9 KB）。
   - 为避免不同操作系统等宽字体对块状字符（`█ ▀ ▄ ░ ■ ･`）和制表符（`─ │`）宽度的差异，将横线、渐变进度条格、4 行 `dsh` 像素字标与竖线轨均转为精确网格坐标的 SVG `<rect>` / `<line>` 矢量图元，其余文本按精确列坐标锚定。
   - 两个演示图均采用纯内联 CSS `@keyframes` 轻动效（无 `<script>`、无远程字体请求，原生兼容 GitHub `<img>` CSP），并在循环末尾提供 ~4.5 秒静态停留便于阅读，同时通过 `@media (prefers-reduced-motion: reduce)` 为减弱动态效果偏好用户直接呈现完整终态。
2. **亮/暗双主题矢量 Logo（`assets/logo-dark.svg`、`assets/logo-light.svg`）**：
   - 精确复用 `packaging/install.sh` 完工页的 `dsh` 像素块字标、`◆` 符号、`Android arm64 · glibc runtime · zero root` 副标题与四阶蓝渐变（`#3964fe` → `#5686fe` → `#7aaaff` → `#b7c8fe`），各约 4.8 KB，在 README 中通过 `<picture>` 按 `prefers-color-scheme` 自动切换。
3. **精简 3 枚项目徽章与文档集成**：
   - 在 `README.md` 与 `README.en.md` 顶部居中集成 Logo 与 3 枚 `flat-square` 蓝调徽章（Latest Release、Verify CI、MIT License），并在“快速安装”与“日常更新”章节嵌入对应终端演示 SVG；在 `CONTRIBUTING.md` 补充 `assets/` 目录说明。

## Alternatives considered

1. **使用 Charmbracelet VHS 录制 GIF 动图**：虽为开源 CLI 社区常见方案，但 GIF 体积通常在数百 KB 至数 MB，直接提交进仓库会膨胀 git 历史，且在手机高分屏下不如矢量 SVG 锐利，同时本地 Termux 缺少 `vhs`/`chromium`/`ffmpeg` 依赖，因此未采用。
2. **使用 GitHub `ansi` 代码块**：GitHub 仅支持基础 16 色，无法还原 DeepSeek Harness TrueColor 渐变进度条与灰阶层级，表现力不足，因此否决。
3. **使用图像模型生成 PNG 图标 Logo**：位图难以与 `install.sh` 精确像素网格与亮/暗双主题无缝一致，且体积远大于 4.8 KB 的纯矢量 SVG，因此采用矢量 SVG。

## Consequences

- **直接收益**：README 首屏辨识度与自明性显著提升；所有演示图均由真实脚本输出离线一键重生（`python3 assets/generate.py`），后续调整 `install.sh` / `update.sh` 终端 UI 或发版更新 `VERSION`/`DSH_VERSION`/`NODE_VERSION` 后可快速同步，不产生文档漂移，且总资产增量不足 45 KB。
- **后续维护**：若后续变更 `VERSION`、`DSH_VERSION`、`NODE_VERSION` 或调整终端 UI 样式，可按需重新执行 `python3 assets/generate.py` 刷新 `assets/demo-*.svg`。
