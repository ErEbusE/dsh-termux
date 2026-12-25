# Agent Note: 修复补丁引擎失败回滚恢复 diskBuf 并让部分 reverse 返回非零

Status: implemented

## Problem

1. `patches/apply.mjs` 的 `applyAll()` 在 Phase 1 保存了磁盘原始字节 `info.diskBuf`，但在 Phase 3（写入/语法检查失败）与 Phase 4（marker/全局不变量检查失败）回滚时却写回了 `info.buf`（未打补丁的 pristine 内容）。在已打补丁的运行时上重打补丁失败时，这会把原本正常工作的已打补丁文件回退成未打补丁状态，且与未更新的旧 `manifest.json` 不一致。
2. `reverseAll()` 在部分文件因缺失或校验和被外部修改而被跳过时仍返回退出码 `0`，调用方无法通过退出码区分完全回退与部分回退。

## Decision

1. 在 `patches/apply.mjs` 的 Phase 3 `catch` 与 Phase 4 失败回滚分支中，将 `writeAtomic(info.abs, info.buf)` 改为 `writeAtomic(info.abs, info.diskBuf)`，确保失败后逐字节恢复执行前的磁盘状态。
2. 在 `reverseAll()` 中将返回语句从 `return 0;` 改为 `return remaining === 0 ? 0 : 1;`（无 manifest 场景仍保持返回 `0`）。
3. 在 `tests/unit.sh` 新增两类回归用例：
   - 对已打补丁文件执行会触发语法错误或全局不变量失败的重打补丁，断言返回非零、目标文件仍保持先前的 `diskBuf` 且 `apply.mjs verify` 继续通过。
   - 对包含 2 个已打补丁文件的树篡改其中 1 个后执行 `reverse`，断言返回退出码 `1`、未篡改文件恢复 pristine、篡改文件被跳过且 `.dsh-termux-patches` 状态目录得以保留。

## Alternatives considered

- **回滚时删除 manifest 并保留 pristine 文件**：在 `dsh update patches` 失败时反而会直接破坏当前可用的运行时补丁状态，迫使用户立即修复或重装。
- **在 `reverseAll()` 中强制覆盖被篡改文件**：会丢失用户的手动修改或上游热修复，违背校验和保护初衷。

## Consequences

- `apply` 失败时的回滚语义真正做到恢复执行前状态，与旧 `manifest.json` 保持一致。
- 调用方（CI、脚本、`patch-matrix`）可以通过 `reverse` 退出码可靠识别是否发生部分跳过。
