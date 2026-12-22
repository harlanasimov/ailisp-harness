# 配置与优先级（中文概览）

本文是 [configuration.md](configuration.md) 的中文入口。完整 schema、
域、字段和合并规则以英文文档为准。

配置由声明式 schema 校验，优先级通常为：

1. schema 默认值；
2. shipped composition；
3. `:extends` 父 profile；
4. 当前 profile；
5. profile-local patches；
6. CLI `--patch` overlays。

凭据不得以 raw secret 写入 profile；应使用环境变量引用或 credential provider。
相对路径按引用 profile/patch 所在目录解析，显式 CLI patch 通常按当前目录解析。
