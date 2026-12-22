# 发布说明（中文概览）

本文是 [release-notes.md](release-notes.md) 的中文入口。完整版本历史、
变更、已知限制和验证记录以英文文档为准。

发布说明应区分：

- 新功能与兼容性变化；
- 已知 partial/deferred 项；
- 迁移或命名变更；
- 验证门禁与基线；
- 安全、凭据和部署限制。

## 未发布 — 仓库与发布合规（RFC-0000 阶段 1）

- 新增 GNU Affero General Public License v3.0 only（`LICENSE`），并在所有
  ASDF system 中声明 `:license "AGPL-3.0-only"`。
- 新增 `CHANGELOG.md`、`CONTRIBUTING.md`、`CODE_OF_CONDUCT.md` 与
  `.editorconfig`。
- 发布归档的 `BUILD-MANIFEST.sexp` 新增 Git commit/工作区状态、Lisp 实现及版本、
  ASDF 版本、依赖版本、构建配置和目标平台字段；`scripts/check-release.sh`
  校验这些必需元数据。
- 测试目录由 `tests/` 重命名为 RFC-0000 标准的 `t/`，并同步更新
  `ailh-tests.asd`、测试 fixture 路径、脚本与文档。
- 所有生产 ASDF system 提供委托到 `ailh-tests` 的 `test-op`，在加载兄弟系统
  定义后可通过 `asdf:test-system` 运行测试。

验证：`./scripts/check.sh` 通过，零编译警告，9761 项 FiveAM 检查（9759 项通过，
2 项可选 live provider 跳过），6 项 Emacs ERT 测试，覆盖率门禁 66.5%，文档一致性
检查与发布 manifest/可执行文件 smoke 检查通过。
