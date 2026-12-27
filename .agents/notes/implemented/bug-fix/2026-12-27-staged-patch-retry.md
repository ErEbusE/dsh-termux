# Agent Note: 补丁生效后再更新本地签名

Status: implemented

## Problem
`update patches` 用已安装文件的签名判断能否跳过重打。旧流程先替换文件，规则失配后重试反而会显示已是最新。

## Decision
先用暂存的引擎和规则处理应用，成功后才安装更新器和规则。规则失配由现有引擎在写入应用前拒绝。

## Alternatives considered
额外记录失败标志会产生第二套状态。复制整个应用则要为一次补丁刷新额外写入约 842 MB，且不能纠正提前接受签名的问题。

## Consequences
离线回归和 `dsh-staging` 副本均验证了连续失败后仍可重试；副本上修正规则后无需更改版本号。此顺序不保证 npm 安装、写盘中断或 ELF 修改的完整回滚。
