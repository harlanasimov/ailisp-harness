# 验收指南（中文概览）

本文是 [acceptance.md](acceptance.md) 的中文入口。权威的完整验收说明、
命令、门控和字段定义以英文文档为准。

## 范围

- 自动验收默认应确定、离线，并使用本地 HTTP provider、mock MCP 与本地 fixture。
- 端到端验收覆盖 CLI、流式事件、内置工具、持久化会话、MCP、OTLP 等集成。
- 真实 provider、付费 API 和行情 MCP 棋门必须显式 opt-in，并在缺少凭据或门控时
  清晰跳过。

常用入口：

```sh
./scripts/check-acceptance.sh
./scripts/check-live-acceptance.sh --dry-run
./scripts/check-market-mcp.sh --help
```

完整步骤、退出码、输出字段和已知限制见英文原文。
