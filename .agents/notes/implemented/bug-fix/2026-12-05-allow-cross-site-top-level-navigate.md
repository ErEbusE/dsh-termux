# Agent Note: 修复 dsh 0.2.3-alpha.3 在 Android 浏览器打开显示 forbidden（403）

Status: implemented

## Problem

真机通过 `dsh-staging web --port 3180` 在 Android 手机浏览器打开 `dsh 0.2.3-alpha.3` 时，页面未渲染 UI，而是直接返回纯文本 `forbidden`（HTTP 403）。

根因定位如下：
1. Android 通过 `android.intent.action.VIEW` Intent 打开浏览器时，Chromium 将该导航（以及后续 `303` 跳转后的 `GET /` 和刷新）标记为 `Sec-Fetch-Site: cross-site`、`Sec-Fetch-Mode: navigate`、`Sec-Fetch-Dest: document`。
2. 在 `0.2.2-rc.5` 中，`dsh-client-connection` 的 `isTrustedApiRequest` 仅守卫 `/api/*` 请求；但在 `0.2.3-alpha.3` 中，上游重构为 `webserver/authorize` 统一鉴权，将顶层 HTML 页面请求 `GET /` 也经过了 `isTrustedApiRequest`。
3. `isTrustedApiRequest` 无条件执行 `if (header(request.headers, "sec-fetch-site") === "cross-site") return false;`，未豁免标准的顶层文档导航（Fetch Metadata Resource Isolation Policy），导致 `dsh-host-webserver` 在鉴权前直接返回 `403 forbidden`。
4. 此前 `tests/probes.sh` 用普通 `curl -L` 测试，未携带 Chromium 的 `Sec-Fetch-*` 头，因此漏检了该真机回归。

## Decision

1. **新增条件补丁 `patches/dsh-client-connection-cross-site-navigate.patch`**：
   - 目标：`dsh-client-connection/lib/index.js`，marker：`dsh-termux-cross-site-navigate`，条件前置：`ctx.on("webserver/authorize",`（仅 `0.2.3+` 存在，`0.2.2-rc.5` 自动跳过）。
   - 在 `isTrustedApiRequest` 遇到 `sec-fetch-site === "cross-site"` 时，仅豁免同时满足 `method` 为 `GET`/`HEAD`、`sec-fetch-mode === "navigate"`、`sec-fetch-dest === "document"` 的顶层文档导航；跨站 `fetch`/XHR、WebSocket、iframe、子资源与 `POST` 仍一律拦截返回 `403`，且放行后的 `GET /` 依然必须通过 `Origin` 校验与 `HttpOnly` 会话 Cookie 认证。
2. **加固 `tests/probes.sh` 回归防护**：
   - 模拟 Android Intent 真实请求头（`Sec-Fetch-Site: cross-site` + `Sec-Fetch-Mode: navigate` + `Sec-Fetch-Dest: document`）断言最终返回 `200` 且 Cookie 为 `SameSite=Lax`。
   - 同时补充反向安全断言：携带 `Sec-Fetch-Site: cross-site` + `Sec-Fetch-Mode: cors` + `Sec-Fetch-Dest: empty` 的跨站请求仍必须被拒绝（`403`/`401`）。
3. **同步更新 `lib/patches.sh`、`PATCHES.md` 及本机 staging 运行时补丁**。

## Alternatives considered

1. **直接删除 `sec-fetch-site === "cross-site"` 检查**：
   - 未采用。会削弱对跨站子资源 / XHR / WebSocket / 表单 CSRF 的 Fetch Metadata 防护，超出修复 Android 顶层导航所需的最小安全边界。
2. **在浏览器端或 `dsh-open` 绕过**：
   - 不可行。`Sec-Fetch-*` 为浏览器强制附加的 forbidden headers，应用侧与 Intent 打开器无法改写。

## Consequences

- **直接收益**：`dsh 0.2.3-alpha.3` 通过 Android Intent 自动打开 `dsh web` 时 `GET /` 恢复正常返回 `200` 并渲染完整 Web UI，同时保持跨站非导航请求被 `403` 拦截；`tests/probes.sh` 永久守住该真机路径不再漏检。
- **验证基线**：`tests/run.sh all --require-shellcheck`（14 条补丁 × `0.2.2-rc.5` / `0.2.3-alpha.3`）与 `tests/run.sh probe`（含真实 `Sec-Fetch-Site: cross-site` 顶层导航 `200` 与跨站 `cors` `403` 双向断言）均通过。
