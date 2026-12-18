# Agent Note: 修复 dsh update patches 自覆写脚本导致的末尾语法报错

Status: implemented

## Problem

在已安装 `v2.1.0` 的 Termux 环境中执行 `dsh update patches` 升级到 `v2.2.0` 时，补丁刷新与完成横幅全部成功输出后，末尾出现如下报错：

```text
/data/data/com.termux/files/home/.local/opt/dsh-termux/scripts/update.sh: line 865: syntax error near unexpected token `)'
```

经逐字节核对，根因如下：

1. **Bash 运行中原地覆写同一 inode**：`v2.1.0` 的 `scripts/update.sh` 共 863 行、29,883 字节，末尾为 `case "$SUBCMD" in ... esac`。`cmd_patches()` 中的 `install_machinery_from_stage()` 通过 `cp "$stage/scripts/update.sh" "$RUNTIME_DIR/scripts/"` 覆写自身——`cp` 以 `O_WRONLY | O_TRUNC` 原地截断并改写**同一 inode**。
2. **文件变长后 Bash 续读新文件残段**：与 `auto_refresh_machinery()` 在更新后立即 `exec` 重启进程不同，`cmd_patches()` 正常返回到第 863 行 `esac`；随后 Bash 从同一打开的文件描述符继续读取期望 EOF，但新版 `v2.2.0` 的 `update.sh` 已增长至 1,391 行、49,580 字节，于是 Bash 直接从新文件第 29,883 字节（`resolve_default_node_version()` 中间）开始解析，将新内容计为第 864/865 行并撞上未闭合的 `)"` 触发语法错误。若未来版本偏移恰好落在合法命令边界上，甚至存在**执行残缺尾部命令**的风险。
3. **两个关联隐患**：
   - `install_machinery_from_stage()`（以及 `scripts/setup.sh`、`scripts/staging.sh`）更新 `patches/` 时采用先 `rm -rf` 再 `cp -R`，中途失败会留下缺失或不完整的 `patches/` 目录。
   - `cmd_patches()` 在 TTY 模式下通过 `run_with_spinner` 于后台子 Shell 运行 `_apply_refreshed_patch_set`（其中 `source` 了新版 `lib/common.sh`），回到父 Shell 执行 `rewrite_launcher` 时仍在使用旧版 `lib/common.sh` 中的包装器模板。

## Decision

1. **在 `lib/common.sh` 新增原子安装原语并统一收口**：
   - `dsh_atomic_install_file <src> <dst>`：在目标文件同目录下通过 `mktemp -d` 创建临时目录，执行 `cp "$src" "$tmp_dir/$base"` 生成**全新 inode**（写入不存在路径，确保 POSIX `cp` 按 `umask` 保留 `+x` 权限，避免直接 `cp` 到 `0600` 的 `mktemp` 文件导致丢可执行位），随后 `mv -f` 原子替换目标路径并清理临时目录。正在运行的 Bash 进程继续持有旧的已解链 inode，读至旧 EOF 正常结束。
   - `dsh_atomic_install_dir <src_dir> <dst_dir>`：在父目录同文件系统下通过 `mktemp -d` 创建暂存容器，使用 POSIX `cp -R` 拷贝新目录至 `new`，再将旧目录（含悬空符号链接）移至 `old` 并 `mv` 切入 `new`；若切入失败自动将 `old` 回滚到原位。
   - `dsh_install_machinery <stage_dir> <target_dir>`：统一原子安装 `lib/common.sh`、`lib/patches.sh`、`scripts/update.sh`、`patches/`、`VERSION` 与可选的 `NODE_VERSION`。
2. **加固 `scripts/update.sh` 并复用于安装脚本**：
   - `scripts/update.sh` 的 `install_machinery_from_stage()`、`scripts/setup.sh` 与 `scripts/staging.sh` 统一委托给 `dsh_install_machinery`。
   - `cmd_patches()` 在调用 `rewrite_launcher` 前于父 Shell 显式 `source "$RUNTIME_DIR/lib/common.sh"`，确保 TTY 与非 TTY 模式下新包装器/opener 模板均即时生效。
   - 将 `scripts/update.sh` 末尾的子命令分发收口为单个复合块 `{ case "$SUBCMD" in ... esac; exit $?; }`，确保 Bash 在执行任何子命令（及自更新）前已完成整本解析并在块内退出，不再对脚本文件发起后续 `read(2)`。
   - 将原子安装实现下沉至 `lib/common.sh` 后，`scripts/update.sh` 体积收口至 49,449 字节（严格小于 `v2.2.0` 的 49,580 字节），使已发布的 `v2.2.0` 运行时通过 `dsh update patches` 升级至本版本时也能直接命中干净 EOF。
3. **回归测试与文档同步**：
   - 在 `tests/unit.sh` 新增 `11g`（`dsh_atomic_install_file` 换 inode / 保留 `+x` / 旧 FD 读旧内容、`dsh_atomic_install_dir` 替换与失败保旧）、`11h`（`update.sh patches --from` 使用显著变长且旧 EOF 处含 `)"` 片段的新脚本自更新，断言退出码 0、stderr 为空、inode 变更、无临时目录残留）和 `11i`（PTY 模式下验证 `rewrite_launcher` 拾取刷新后的 `lib/common.sh` 模板）。
   - 清理 `RELEASE_NOTES.md` 中已随 `v2.2.0` 发版的旧变更与 3 条过时的上游早期版本说明，仅保留本次增量变更、Node.js `26.x < 26.15.1` 安全提醒及 `v2.1.x` 升级一次性说明。

```mermaid
flowchart LR
  subgraph Old["旧流程（cp 原地覆写）"]
    O1["Bash 持有旧 inode FD"] --> O2["cp 截断并覆写同一 inode"]
    O2 --> O3["cmd_patches 返回到 esac"]
    O3 --> O4["Bash 从旧偏移续读新文件尾部 -> 语法错/误执行"]
  end
  subgraph New["新流程（原子换 inode + 复合块退出）"]
    N1["Bash 一次性解析 { case ...; exit $?; }"] --> N2["dsh_install_machinery 暂存并 mv 换新 inode"]
    N2 --> N3["父 Shell 重载 common.sh 并重写 launcher"]
    N3 --> N4["块内 exit $? 退出，不再续读脚本"]
  end
```

## Alternatives considered

1. **仅在 `scripts/update.sh` 内部做最小修改（不抽公共原语、不做目录回滚与 TTY `common.sh` 重载）**：
   - 未采用：会保留 `patches/` 非原子替换窗口以及 `setup.sh`/`staging.sh` 的重复拷贝逻辑，无法修复 TTY 模式下 `rewrite_launcher` 沿用旧 `common.sh` 的问题；且直接把新函数写进 `update.sh` 会使其超过 `v2.2.0` 的 49,580 字节，导致已安装 `v2.2.0` 的用户升级时反而再踩一次自覆写报错。
2. **让 `cmd_patches` 效仿 `auto_refresh_machinery` 在安装完 machinery 后 `exec` 重启新版 `update.sh`**：
   - 未采用：`auto_refresh_machinery` 在真正操作前即重启、无需跨进程传递状态；而 `cmd_patches` 在覆写 machinery 前已将旧补丁注册表与 `.patch` 快照到 `$work/old`（以便回退已删除或修改的旧补丁）。若跨 `exec` 透传临时目录路径、旧版本号与阶段标记，不仅引入脆弱的跨版本环境变量协议，且在原子换 inode + 复合块退出 + 父 Shell 重载 `common.sh` 之外并无额外安全性收益。
3. **仅包一层 `{ ...; exit $?; }` 而不改用原子替换**：
   - 未采用：只依赖单层防护，无法避免写入中断导致的半截脚本或损坏 `patches/` 目录，也无法保护并发读取同一文件的进程。

## Consequences

- **直接收益**：后续任意版本（无论 `update.sh` 增大多少）执行 `dsh update patches` 均不会触发自覆写语法报错或尾部误执行；`patches/` 目录切换具备失败回滚能力；TTY 下 `rewrite_launcher` 始终使用最新 `lib/common.sh`；`v2.2.0` 升至下一版本同样零报错。
- **验证基线**：通过 `bash tests/run.sh static --require-shellcheck`、`bash tests/run.sh unit`、`bash tests/run.sh docs`，并额外通过真实 `v2.2.0`（`890f3ad`）向当前工作树 `update.sh` 执行 `patches --from` 的端到端冒烟验证。
- **已知边界**：已发布在外的 `v2.1.0` / `v2.1.1` 运行时在升级到包含本修复的版本时，由于执行的是旧版 `update.sh`（29,883 / 36,036 字节），通过 `dsh update patches` 升级末尾仍会最后触发一次无害语法报错（升级本身已完成；改用 `dsh update` 可完全规避），已在 `RELEASE_NOTES.md` 中说明。
