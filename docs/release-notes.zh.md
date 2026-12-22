# 发布说明（中文概览）

本文是 [release-notes.md](release-notes.md) 的中文入口。完整版本历史、
变更、已知限制和验证记录以英文文档为准。

发布说明应区分：

- 新功能与兼容性变化；
- 已知 partial/deferred 项；
- 迁移或命名变更；
- 验证门禁与基线；
- 安全、凭据和部署限制。

## 未发布 — 测试组织与 CI 报告（RFC-0000 阶段 5）

- 在 `t/` 下按模块重组测试目录，并将共享辅助函数抽取到 `t/support/`；
  `ailh-tests.asd` 按依赖顺序加载 support 与各模块测试。
- 新增确定性的 `:ailh-property`（JSON/会话往返与版本比较不变量）、
  `:ailh-portability`（runtime/socket 适配器绑定、能力标志、UTF-8 与 Unicode
  JSON/会话序列化）与 `:ailh-stress`（大 JSON/会话负载与并发
  worker/锁/原子/调度器；可用 `AILH_STRESS_SCALE` 放大）套件，并纳入 `:ailh`。
- `run-tests` 写出 `build/reports/fiveam-junit.xml` 与
  `build/reports/fiveam-summary.txt`；`scripts/check-coverage.sh` 写出
  `coverage/summary.txt`。
- GitHub Actions 增加 `test-reports` 与 `coverage-report` artifact 上传（即使
  门禁失败也会运行），合规测试强制检查模块化测试目录与 CI 报告配置。
- 将 62 个测试文件移动到模块目录，并抽取跨文件辅助函数到 `t/support/`，使测试
  相互独立、无加载顺序依赖；同步更新 mock 集成服务路径与根目录解析。

验证：`./scripts/check.sh` 通过，零编译警告，10791 项 FiveAM 检查（10789 项通过，
2 项可选 live provider 跳过；property 403、portability 41、stress 80 项检查），
6 项 Emacs ERT 测试，覆盖率门禁 67.2%（最低 40%），文档一致性检查与发布
manifest/可执行文件 smoke 检查通过；JUnit XML 解析验证 482 个测试用例，覆盖率
摘要与报告 artifact 按配置生成。

## 未发布 — API、错误策略与模块清理（RFC-0000 阶段 4）

- 在 `ailh-kernel` 中新增 `with-cleanup-errors-ignored` 与
  `with-best-effort-value` 错误策略宏，分别提供 `:ignore-cleanup-error` 与
  `:use-best-effort-value` restart。
- 为 `ailh-platform:call-with-runtime-timeout` 增加
  `:continue-without-timeout` restart。
- 增加错误策略宏/restart、超时 restart、生产代码零 `ignore-errors`、动态特殊
  变量导出白名单、测试/benchmark 显式导入、orchestration 导出内部化和源码/
  package 大小上限测试。
- 按实际使用情况审计 `ailh-orchestration` 导出，移除 274 个未使用符号
  （946 降至 672），并将导出列表整理为紧凑分组格式。
- 将全部 139 处生产 `ignore-errors` 替换为显式错误策略宏或 `handler-case`；
  生产源码中 `ignore-errors` 归零。
- 将 `t/package.lisp` 与 `scripts/benchmark.lisp` 的项目 `:use` 替换为
  `(:use #:cl)` 加显式 `:import-from`。
- 将超大同 package 源文件拆分为 ASDF 登记伴随文件：
  `config-normalize.lisp`/`config.lisp`、`runtime.lisp`/`runtime-report.lisp`、
  `event.lisp`/`event-governance.lisp` 与
  `gateway.lisp`/`gateway-stream.lisp`/`gateway-api.lisp`。
- 取消导出原始 `*event-registry*`、`*telemetry-context*` 与
  `*telemetry-collector*` 动态特殊变量；导出白名单为 `*control-host*`、
  `*control-plane*`、`*current-platform*`、`*runtime-adapter*` 与
  `*socket-adapter*`。

验证：`./scripts/check.sh` 通过，零编译警告，10220 项 FiveAM 检查（10218 项通过，
2 项可选 live provider 跳过），6 项 Emacs ERT 测试，覆盖率门禁 67.2%
（51273/76318 行），文档一致性检查与发布 manifest/可执行文件 smoke 检查通过。

## 未发布 — 主机适配层收口（RFC-0000 阶段 3）

- 在 `ailh-platform` 中新增 CLOS `runtime-adapter` 协议、原生 SBCL 适配器与
  记录型 `fake-runtime-adapter`；在 `ailh-transport` 中新增 `socket-adapter`
  协议、`sb-bsd-sockets` 原生适配器与 fake TCP 端点适配器。
- 在 `t/platform-tests.lisp` 与 `t/transport-tests.lisp` 中增加原生兼容性
  测试和 mock 实现测试；新增架构测试，将主机扩展包与 SBCL feature 条件限制在
  两个适配器实现文件中。
- 将 `sb-ext`、`sb-sys`、`sb-posix`、`sb-thread`、`sb-unix` 收敛到
  `src/kernel/platform/native-runtime.lisp`；原生平台方法、JSON/集成工具、
  传输进程与 HTTP 处理、工具进程与终端边界、CLI 中断处理和构建脚本统一调用
  可移植的 `ailh-platform` 门面。
- 将 `sb-bsd-sockets` 收敛到 `src/foundation/transport/native-socket.lisp`；
  控制 socket 服务端/客户端改用 `ailh-transport` TCP 门面。

验证：`./scripts/check.sh` 通过，零编译警告，9866 项 FiveAM 检查（9864 项通过，
2 项可选 live provider 跳过），6 项 Emacs ERT 测试，覆盖率门禁 66.5%，文档一致性
检查与发布 manifest/可执行文件 smoke 检查通过。

## 未发布 — 命名统一（RFC-0000 阶段 2）

- 移除所有 CLOS 类和结构体名称中的尖括号，统一采用 lowercase kebab-case 单数名词；
  通过显式重命名解决类/函数冲突，例如 `make-plugin-info`、`make-kernel-snapshot`、
  `task-result-of`、`find-inbox-record`、`find-side-effect-record`、
  `default-native-platform`、`find-agent-group-member`、
  `orchestration-session-state-for` 和 `runtime-capability-registry-of`；
  冲突类重命名为 `agent-inbox-queue`、`agent-hook-set`、`agent-trace-log`、
  `context-controller` 和 `runtime-configuration`（保留 `runtime-config`
  访问器与 profile keyword）。
- 转换函数由 `->` 重命名为 `-to-`，内部状态 keyword 统一为 `:in-progress`/
  `:not-started`，`%` 前缀 defstruct 改为 kebab-case；外部线协议 keyword、生成
  访问器 docstring 和 `%` 前缀例外记录在 [命名例外](naming-exceptions.md)。
- 为所有导出的手写函数、类、条件和重要泛型函数补齐 docstring，并新增导出符号命名
  合规测试。

验证：`./scripts/check.sh` 通过，零编译警告，9762 项 FiveAM 检查（9760 项通过，
2 项可选 live provider 跳过），6 项 Emacs ERT 测试，覆盖率门禁 66.5%，文档一致性
检查与发布 manifest/可执行文件 smoke 检查通过；仓库合规套件现有 65 项检查。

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
