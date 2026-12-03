# MoonSCXML 项目申报书

## 基本信息

- **项目名称**：MoonSCXML：W3C SCXML 1.0 状态图引擎与有界模型检测器的 MoonBit 实现
- **GitHub 仓库链接**：https://github.com/TIMI0821/scxml
- **项目方向**：MoonBit 形式化状态图基础库 / 工作流与协议验证基础设施
- **是否为移植项目**：否（基于 W3C SCXML 1.0 国际公开标准与 Appendix D 算法从零原创实现；不向仓库或发布包内再分发任何第三方测试语料，所有仓库与发布包文件均为原创 Apache-2.0 代码）

## 项目简介

MoonSCXML 是面向 MoonBit 生态的纯原生 **W3C SCXML 1.0 状态图执行引擎与有界模型检测器**，零外部注册表依赖，支持 `wasm-gc` / `wasm` / `js` / `native` 四目标位级一致执行。截至 2026-12-02 对 mooncakes.io 全部 4,205 个包的核查显示，现有相近库（扁平工作流状态机 [`Rz-coder8848/moon-fsm`](https://mooncakes.io/docs/Rz-coder8848/moon-fsm) `0.3.0`、自定义工作流引擎 [`Lyl66655/moonbit-workflow-engine`](https://mooncakes.io/docs/Lyl66655/moonbit-workflow-engine) `0.1.4` 及回放诊断库 [`LAOBIAO656/moonreplaykit`](https://mooncakes.io/docs/LAOBIAO656/moonreplaykit) `0.2.0`）均不支持标准 W3C SCXML 1.0 规范、正交并发冲突抢占、浅/深历史恢复、有界与 CTL 活性模型检测、崩溃恢复 JSON 快照及 XState v5 互操作。本项目在官方 W3C SCXML 1.0 IRP 一致性测试中取得范围内 **178 / 178（100.0%）** 通过率（含全部 **157 / 157 强制项 100%**）与 0 条配置不变量违例。

## 项目方向与通用性说明

本项目定位为 **MoonBit 通用 Sans-I/O 状态图与形式化验证基础设施**，不绑定特定框架或宿主 I/O，提供“标准 SCXML / XState 建模 → 静态结构校验 → 有界 BFS 与 CTL 活性模型检测 → 确定性执行与 JSON 快照崩溃恢复 → 多格式可视化导出”的完整能力。

## 预期使用场景

1. **网络协议（如 RFC 9293 TCP）与安全关键控制器形式化验证**：面向协议与嵌入式开发者，输入标准 SCXML 状态图及安全/活性属性（如 `AG EF (In('CLOSED'))` 或 `!(door_open && alarm_armed)`），经 `model_check` / `check_liveness` 自动输出死锁、活锁陷阱环、安全违例最短反例及可达状态图，用于上线前形式化验签。
2. **分布式订单编排与无服务器崩溃恢复**：面向后端与边缘 Wasm 开发者，输入带 Sans-I/O `<invoke src>` 子状态机与虚拟时钟 SLA 定时器的编排文档，在运行中途通过 `export_snapshot_string` 持久化状态并在新进程 `restore_snapshot_string` 无损续跑，弥补现有扁平 FSM 无法直接支持的并发/历史/定时器断点续传能力。
3. **无人机并发飞控与前端 XState v5 双向迁移可视化**：面向机器人与前端开发者，利用 `<parallel>` 与 `<history type="deep">` 处理故障返航与任务恢复，同时支持 XState v5 JSON 双向转换及导出高亮活跃状态的 Mermaid / DOT / SVG 图表。

## 拟实现的核心功能

- 纯 MoonBit XML 1.0 解析/序列化与 SCXML 1.0 AST、源码 Span 追踪及静态校验；
- 内嵌 ECMAScript 子集求值器（`In()`、一等函数/构造函数、`instanceof`、XML DOM 辅助方法、`<script>` 与只读系统变量保护）；
- W3C SCXML 1.0 Appendix D 执行引擎（LCCA、冲突抢占、正交 `<parallel>`、浅/深 `<history>`、虚拟时钟、嵌套 `<invoke>` 及可插拔 Sans-I/O `ResourceResolver`）；
- 版本化 JSON 快照持久化/崩溃恢复（恢复时强制校验 Appendix D 合法配置不变量）与结构化微步追踪导出；
- 有界 BFS 模型检测器（死锁、不可达状态、多安全不变量、`AG EF` CTL 活锁检测、最短路径与可达性 Mermaid 图导出）；
- 双向 XState v5 JSON 互操作、无损规范 SCXML XML 往返与 Mermaid / DOT / SVG 可视化；
- 官方 W3C SCXML 1.0 IRP **178 / 178（100%）** CI 门禁、四目标跨后端字节一致验证、随机属性测试与 `moon bench` 性能基准。

## 标准参考、范围边界与许可证说明

- **参考标准**：W3C State Chart XML (SCXML) 1.0 Recommendation（https://www.w3.org/TR/scxml/）
- **外部一致性验证方式**：仓库与 `mooncakes.io` 包**不包含、不再分发任何第三方 W3C 测试文件**；离线运行 `moon test` 执行 50 项原创 Apache-2.0 测试，CI 与本地可通过 `scripts/w3c_irp_harness.py --fetch` 按需从上游实时拉取固定版本 W3C SCXML 1.0 IRP 语料（缓存于 `.gitignore` 目录）执行 178 / 178（100%）一致性门禁。
- **明确边界**：纯 Sans-I/O 确定性内核显式排除需常驻 HTTP 服务的可选 BasicHTTP 处理器（12 项）及人工交互 IRP 用例（9 项），全部在一致性报告中透明标注。
- **本项目许可证**：Apache-2.0（覆盖仓库与发布包全部源码，零第三方版权文件混入）
