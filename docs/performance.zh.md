# 性能与稳定性基线（中文概览）

本文是 [performance.md](performance.md) 的中文入口。工作负载、确定性 digest、
不变量和基线以英文文档为准。

benchmark 主要门控结构不变量和确定性输出，不把 wall-clock timing 当作 SLA。
结果比较应使用相同机器、相同命令和相似负载，并区分行为变化与环境噪声。
