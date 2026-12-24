## 变更摘要 / Summary

<!-- 简述本次 PR 解决的问题、改动动机与核心实现；如有关联 Issue 请写 Closes #xxx -->

## 变更类型 / Type of Change

- [ ] `feat`：新功能或体验增强
- [ ] `fix`：缺陷修复
- [ ] `patches`：上游适配补丁调整
- [ ] `refactor`：代码重构或简化
- [ ] `docs`：文档更新
- [ ] `ci` / `chore`：工作流、构建、测试或维护项

## 测试与检查清单 / Verification

- [ ] 已运行 `bash tests/run.sh`（或对应子项 `static` / `unit` / `matrix` / `docs`）且通过
- [ ] 涉及真机行为（安装、更新、补丁、浏览器/文件管理器跳转）时，已在 Termux 真机通过 `dsh-staging` 实测验证
- [ ] 涉及非平凡代码、架构或流程变更时，已同步在 `.agents/notes/` 记录决策笔记
- [ ] 若改动了 `lib/common.sh` 中的 `dsh-ui-embed` 区块，已同步更新 `packaging/install.sh`

## 补充说明 / Additional Notes

<!-- 可选：测试输出、真机截图、破坏性变更说明或需要 Reviewer 特别关注的细节 -->
