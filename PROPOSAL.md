# MoonSCXML 项目申报书

## 基本信息

- **项目名称**：MoonSCXML：W3C SCXML 1.0 状态图引擎与有界模型检测器的 MoonBit 实现
- **GitHub 仓库链接**：https://github.com/TIMI0821/scxml
- **项目方向**：MoonBit 形式化状态图基础库 / 工作流与协议验证基础设施
- **是否为移植项目**：否（基于 W3C SCXML 1.0 国际公开标准与 Appendix D / Appendix B 规范算法从零原创实现；不向仓库或发布包内再分发任何第三方测试语料，所有仓库与发布包文件均为原创 Apache-2.0 代码）

## 项目简介

MoonSCXML 是面向 MoonBit 生态的纯原生 **W3C SCXML 1.0 状态图执行引擎与有界模型检测器**，零外部注册表依赖，支持 `wasm-gc` / `wasm` / `js` / `native` 四目标位级一致执行。截至 2026-12-02 对 mooncakes.io 全部 4,205 个包的核查显示，现有相近库（扁平工作流状态机 [`Rz-coder8848/moon-fsm`](https://mooncakes.io/docs/Rz-coder8848/moon-fsm) `0.3.0`、自定义工作流引擎 [`Lyl66655/moonbit-workflow-engine`](https://mooncakes.io/docs/Lyl66655/moonbit-workflow-engine) `0.1.4` 及回放诊断库 [`LAOBIAO656/moonreplaykit`](https://mooncakes.io/docs/LAOBIAO656/moonreplaykit) `0.2.0`）均不支持标准 W3C SCXML 1.0 规范、正交并发冲突抢占、浅/深历史恢复、活动子机无损快照恢复、定时器感知有界与 CTL 活性模型检测及 XState v5 互操作。本项目完整覆盖 W3C SCXML 1.0 Appendix D 执行语义、§B.1 Null 与 §B.2 ECMAScript（ES5 核心语言标准语义）数据模型，在官方 W3C SCXML 1.0 IRP 一致性测试中取得范围内 **178 / 178（100.0%）** 通过率（含全部 **157 / 157 强制项** 与 **21 / 21 §B.2 可选项**）及 0 条配置不变量违例。

## 项目方向与通用性说明

本项目定位为 **MoonBit 通用 Sans-I/O 状态图与形式化验证基础设施**，不绑定特定框架或宿主 I/O，提供“标准 SCXML / XState 建模 → 静态结构校验 → 定时器与子机感知的有界 BFS / CTL 活性模型检测 → 确定性执行与活动子机递归 JSON 快照恢复 → 多格式可视化导出”的完整能力。

## 预期使用场景

1. **网络协议（如 RFC 9293 TCP）与定时器安全关键控制器形式化验证**：面向协议与嵌入式开发者，输入标准 SCXML 状态图及安全/活性属性（如 `AG EF (In('CLOSED'))` 或含延时看门狗/取消定时器的无目标转移），经 `model_check` / `check_liveness` 自动覆盖事件与虚拟时钟推进路径，输出死锁、活锁陷阱环、安全违例最短反例及可达状态图。
2. **分布式订单编排与活动子机无损崩溃恢复**：面向后端与边缘 Wasm 开发者，输入带 Sans-I/O `<invoke src>` 支付子状态机与子机虚拟时钟定时器的编排文档，在子机活跃运行中途通过 `export_snapshot_string`（v2 递归快照）持久化父子状态机及未到期定时器，在全新实例 `restore_snapshot_string` 无损恢复并续跑完成 `<donedata>` 与 `<finalize>`。
3. **无人机并发飞控与前端 XState v5 双向迁移可视化**：面向机器人与前端开发者，利用 `<parallel>` 与 `<history type="deep">` 处理故障返航与任务恢复，同时支持 XState v5 JSON 双向转换及导出高亮活跃状态的 Mermaid / DOT / SVG 图表。

## 拟实现的核心功能

- **XML 1.0 与 SCXML 1.0 解析/序列化及静态校验**：支持完整 AST、源码 Span 追踪、无损规范 SCXML 1.0 XML 序列化（含 `<invoke>`、`<donedata>` 与独立 `<onentry>`/`<onexit>` 块隔离保留）及重复 ID/非法目标/并发历史静态诊断；
- **完整 W3C SCXML 1.0 §B.1 Null 与 §B.2 ECMAScript（ES5 标准语义）数据模型**：严格执行 `datamodel="null"`（仅 `In()` 谓词、`<assign>` 抛出 `error.execution`）及 `datamodel="ecmascript"` 完整 ES5 语义——真短路 `&&`/`||`/`?:`、词法闭包（含可变状态闭包）、函数提升、`arguments`、`instanceof`（含用户构造函数）、纯 MoonBit `RegExp` 字面量与正则方法、完整控制流（`for`/`for..in`/`while`/`do..while`/`switch`/`try..catch..finally`/`throw`/`break`/`continue`）、位运算、`delete`、嵌套左值赋值、`this` 绑定对象方法、高阶数组方法（`map`/`filter`/`reduce`/`some`/`every`/`find`/`sort`/`splice`）、`String`/`Object`/`Math`/`Number`/`JSON`/`Error` 内建及 §B.2.8 XML DOM 与只读系统变量保护；
- **W3C SCXML 1.0 Appendix D 执行引擎与 Sans-I/O `ResourceResolver`**：LCCA、冲突抢占、正交 `<parallel>`、浅/深 `<history>`、独立 `<onentry>`/`<onexit>` 块隔离、父子同步虚拟时钟、多层嵌套 `<invoke>` 及可插拔零 syscall 资源解析；
- **活动子机递归无损快照与追踪导出（v2）**：`export_snapshot` / `restore_snapshot` 递归保存并恢复父状态机与多层活跃 `<invoke>` 子机（含子机文档、状态配置、数据模型含函数/闭包/正则与 `_event`、历史记忆、子机定时器与队列），恢复时强制校验父子所有权与 Appendix D 合法配置不变量；
- **定时器与活动子机感知的形式化模型检测器**：状态指纹编码相对剩余定时器与活动子机状态，5 个核心 API（`model_check`、`find_shortest_path`、`check_liveness`、`check_invariants`、`to_reachability_mermaid`）统一探索事件与任意跨度 `@advance(Δms)` 定时器路径，不遗漏仅改变定时器的后续状态迁移；
- **XState v5 双向互操作、多格式可视化与自动化验证门禁**：Mermaid / DOT / SVG 导出、69 项原创离线测试、按需拉取 178 / 178（100%）官方 W3C IRP CI 门禁、四目标跨后端字节一致校验与 `moon bench` 基准。

## 标准参考、范围边界与许可证说明

- **参考标准**：W3C State Chart XML (SCXML) 1.0 Recommendation（https://www.w3.org/TR/scxml/ ，覆盖核心算法 Appendix D、§B.1 Null 与 §B.2 ECMAScript ES5 标准语义）
- **外部一致性验证方式**：仓库与 `mooncakes.io` 包**不包含、不再分发任何第三方 W3C 测试文件**；离线 `moon test` 运行 69 项原创 Apache-2.0 测试，CI 与本地通过 `scripts/w3c_irp_harness.py --fetch` 按需从上游实时拉取固定版本 W3C SCXML 1.0 IRP 语料至 `.gitignore` 缓存目录执行 178 / 178（100%）一致性门禁。
- **明确边界**：纯 Sans-I/O 确定性内核显式排除需常驻 HTTP 服务的可选 BasicHTTP 处理器（12 项）、人工交互 IRP 用例（9 项）及非确定性浏览器宿主 API（`window`、实时系统时钟 `Date.now()`、`Math.random()`、异步网络 I/O）。
- **本项目许可证**：Apache-2.0（覆盖仓库与发布包全部源码，零第三方版权文件混入）
