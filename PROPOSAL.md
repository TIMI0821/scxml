# MoonSCXML 项目申报书

## 基本信息

- **项目名称**：MoonSCXML：W3C SCXML 1.0 状态图引擎与有界模型检测器的 MoonBit 实现
- **GitHub 仓库链接**：https://github.com/TIMI0821/scxml
- **项目方向**：MoonBit 形式化状态图基础库 / 工作流与协议验证基础设施
- **是否为移植项目**：否（基于 W3C SCXML 1.0 国际公开标准与 Appendix D 算法原创实现；一致性验证固定引用官方 W3C SCXML 1.0 IRP 测试语料）

## 项目简介

MoonSCXML 是面向 MoonBit 生态的纯原生 **W3C SCXML 1.0 状态图执行引擎与有界模型检测器**，零外部注册表依赖，支持 `wasm-gc` / `wasm` / `js` / `native` 四目标编译。截至 2026-12-02 对 mooncakes.io 全部 4,205 个包的核查显示，现有相近库（如扁平工作流状态机 [`Rz-coder8848/moon-fsm`](https://mooncakes.io/docs/Rz-coder8848/moon-fsm) `0.3.0`、自定义工作流引擎 [`Lyl66655/moonbit-workflow-engine`](https://mooncakes.io/docs/Lyl66655/moonbit-workflow-engine) `0.1.4` 及回放诊断库 [`LAOBIAO656/moonreplaykit`](https://mooncakes.io/docs/LAOBIAO656/moonreplaykit) `0.2.0`）均不支持标准 W3C SCXML 1.0 规范、正交并发冲突抢占、浅/深历史恢复、有界模型检测与 XState v5 互操作。本项目从零构建完整状态图内核，并在官方 W3C SCXML 1.0 IRP 一致性测试中取得范围内 **169 / 169（100.0%）** 通过率与 0 条配置不变量违例。

## 项目方向与通用性说明

本项目定位为 **MoonBit 通用状态图与形式化验证基础设施**，不绑定特定上层框架或宿主 I/O，为库作者与应用开发者提供“标准 SCXML / XState 建模 → 静态结构校验 → 有界模型检测反例定位 → 确定性运行时执行 → 多格式可视化导出”的一体化基础能力。

## 预期使用场景

1. **无人机 / 机器人并发飞控与容错恢复**：面向嵌入式与机器人控制开发者，接收包含 `<parallel>` 导航/遥测正交区、`<history type="deep">` 与看门狗 `<send delay="500ms"/>` 的 SCXML 定义，经确定性虚拟时钟执行后输出完整微步追踪与恢复结果，用于高可靠任务调度与离线回归验证。
2. **电商订单与分布式支付子流程编排**：面向后端工作流开发者，接收带 `<invoke type="scxml">` 支付子状态机、`<param>` / `namelist`、`donedata` 与 `<finalize>` 的编排文档，输出幂等流转结果与交易凭证，补充现有扁平 FSM 无法直接表达的父子会话隔离与自动取消能力。
3. **关键协议形式化验证与前端 XState v5 迁移**：面向协议与前端工程师，输入 SCXML 或 XState v5 JSON 状态机及安全不变量表达式（如 `!(door_open && alarm_armed)`），通过 `model_check` 自动输出死锁、不可达状态与最短事件反例序列，并导出高亮活跃状态的 Mermaid / DOT / SVG 图表。

## 拟实现的核心功能

- 纯 MoonBit XML 1.0 解析/序列化与 SCXML 1.0 AST、源码 Span 追踪及静态校验（重复 ID、非法目标、并发/历史约束）；
- 内嵌 ECMAScript 子集求值器（`In()` 谓词、一等函数与构造函数、XML DOM 辅助方法、`<script>` 与 W3C 只读系统变量保护）；
- W3C SCXML 1.0 Appendix D 执行引擎（LCCA、冲突转移抢占、正交 `<parallel>`、浅/深 `<history>`、独立 `<onentry>`/`<onexit>` 块隔离、虚拟时钟定时器、嵌套 `<invoke>`）；
- 有界 BFS 状态空间模型检测与 Appendix D 合法配置不变量验证（`model_check`、`find_shortest_path`、`verify_legal_configuration`）；
- 双向 XState v5 JSON 互操作、无损 SCXML 1.0 XML 往返与 Mermaid / Graphviz DOT / 独立 SVG 导出；
- 官方 W3C SCXML 1.0 IRP 一致性验证门禁（范围内 **169 / 169**、强制项 **151 / 151** 全部通过）、随机属性测试、`moon bench` 性能基准及四目标 CI。

## 标准参考、范围边界与许可证说明

- **参考标准**：W3C State Chart XML (SCXML) 1.0 Recommendation（https://www.w3.org/TR/scxml/）
- **一致性测试语料**：W3C SCXML 1.0 IRP（https://www.w3.org/Voice/2013/scxml-irp/manifest.xml 与 `tklab-tud/uscxml`，遵循 W3C Software and Document Notice and License，详见 `testdata/w3c_irp/NOTICE.md`）
- **明确边界**：定位纯内存确定性内核，显式排除需外部网络/文件 I/O 的可选 BasicHTTP 处理器、`file://` 外部资源加载及人工交互 IRP 用例（共 31 项在报告中逐一标注）。
- **本项目许可证**：Apache-2.0
