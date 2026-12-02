# MoonSCXML 项目申报书

## 基本信息

- **项目名称**：MoonSCXML：W3C SCXML 1.0 状态图引擎与有界模型检测器的 MoonBit 实现
- **GitHub 仓库链接**：https://github.com/TIMI0821/scxml
- **项目方向**：MoonBit 形式化状态图基础库 / 工作流与协议验证基础设施
- **是否为移植项目**：否（基于 W3C SCXML 1.0 国际公开标准与 Appendix D 规范算法从零原生设计实现；测试语料固定引用官方 W3C SCXML 1.0 IRP 一致性测试集）

## 项目简介

MoonSCXML 是首个面向 MoonBit 生态的纯原生 **W3C SCXML 1.0 状态图执行引擎与有界模型检测器**，零外部依赖、支持 `wasm-gc` / `wasm` / `js` / `native` 四目标编译。与传统扁平有限状态机（FSM）不同，MoonSCXML 完整实现 Harel Statecharts 与 W3C SCXML 1.0 Appendix D 语义，提供纯 MoonBit XML 1.0 解析器、SCXML AST 与静态校验器、内嵌 ECMAScript 子集求值器、确定性虚拟时钟、嵌套 `<invoke>` 子状态机编排、有界 BFS 状态空间模型检测器、双向 XState v5 JSON 互操作以及 Mermaid / Graphviz DOT / 独立 SVG 可视化导出，填补 MoonBit 生态在工业级层次状态图与形式化验证基础库方向的空白。

## 项目方向与通用性说明

本项目定位为 **MoonBit 通用状态图与协议验证基础设施**。对上层应用，它提供从“声明式状态图建模 → 静态结构校验 → 有界模型检测（死锁/不可达状态/安全不变量反例定位）→ 确定性运行时执行 → 可视化追踪”的完整工具链，可无缝嵌入嵌入式/机器人控制、后端订单与支付编排、网络协议栈以及 Web/Wasm 前端交互状态管理。

## 预期使用场景

1. **自动驾驶 / 无人机并发飞控与容错恢复**：利用 `<parallel>` 正交并发区同时管理导航与遥测状态，借助深层 `<history type="deep">` 在紧急返航后恢复原有任务上下文，并通过确定性虚拟时钟 `<send delay="500ms"/>` 与 `<cancel>` 实现可复现的心跳看门狗测试。
2. **电商订单与分布式支付子流程编排**：通过 `<invoke type="scxml">` 组合主订单状态机与支付子状态机，结合 `<param>` / `namelist` 参数传递、`<donedata>` 结果回传和 `<finalize>` 钩子完成幂等状态流转与异常补偿。
3. **关键协议形式化验证与前端 XState v5 迁移**：在上线前调用 `model_check(..., safety_cond=Some("!(door_open && alarm_armed)"))` 自动探索状态空间，定位死锁、不可达状态及违反安全不变量的最短事件反例路径；同时支持导入导出 XState v5 JSON 与一键生成高亮当前活跃状态的 Mermaid / DOT / SVG 图表。

## 拟实现的核心功能

- **纯 MoonBit XML 1.0 与 SCXML 1.0 解析/校验层**：支持 BOM、CDATA、实体转义、源码行列 Span 追踪及重复 ID、非法目标、并发/历史约束等静态诊断；
- **内嵌 ECMAScript 子集数据模型引擎**：支持 `In()` 谓词、一等函数/构造函数、`typeof` / `in`、数组/字符串/Math/JSON 方法、XML DOM 辅助方法、`<script>` 语句及 W3C 只读系统变量保护；
- **W3C SCXML 1.0 Appendix D 执行引擎**：完整实现 LCCA、冲突转移抢占、正交 `<parallel>` 与 `done.state.<id>`、浅/深 `<history>`、内外部事件队列、独立 `<onentry>`/`<onexit>` 块错误隔离、虚拟时钟定时器及嵌套 `<invoke>`；
- **有界 BFS 状态空间模型检测与合法配置不变量验证**：内置 `verify_legal_configuration`、`model_check` 与 `find_shortest_path`，输出最短反例事件序列；
- **XState v5 双向互操作与多格式可视化**：支持 `from_xstate_json` / `to_xstate_json`、`to_scxml_xml` 无损往返及 Mermaid / DOT / SVG 导出；
- **官方 W3C SCXML 1.0 IRP 一致性验证与基准测试**：固定引入官方 W3C SCXML 1.0 IRP 测试语料并集成 CI 门禁，达成范围内 **169 / 169（100.0%）** 通过（含 **151 / 151 强制项 100%**）、0 条 Appendix D 合法配置违例，并提供随机属性测试与 `moon bench` 性能基准。

## 标准参考与许可证说明

- **参考标准**：W3C State Chart XML (SCXML) 1.0 Recommendation（https://www.w3.org/TR/scxml/）
- **一致性测试语料**：W3C SCXML 1.0 Implementation Report Plan（IRP，https://www.w3.org/Voice/2013/scxml-irp/manifest.xml 与 `tklab-tud/uscxml` ECMAScript 测试集，遵循 W3C Software and Document Notice and License，详见 `testdata/w3c_irp/NOTICE.md`）
- **本项目许可证**：Apache-2.0
