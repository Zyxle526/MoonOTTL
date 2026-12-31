# MoonOTTL 日志上下文兼容范围

范围限定为 **OpenTelemetry OTTL v1.6.0 的 Log Context、显式路径和默认功能开关**。[执行覆盖表](coverage.md)列出函数、字段和语法样例。函数有运行证据不代表每种参数组合都兼容。

## 如何确定版本

- [Collector Contrib v0.167.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/12e6ffebc669eb1ff62351328dc39b0fd1816791/pkg/ottl) 与 [Go 模块 pkg/ottl v1.6.0](https://proxy.golang.org/github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/@v/v1.6.0.info) 对应同一提交。依赖见 [go.mod](../tools/oracle/go.mod)。
- 按 [LANGUAGE.md](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/LANGUAGE.md)、[grammar.go](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/grammar.go)、[Log Context](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/contexts/ottllog/README.md) 和[标准函数](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/ottlfuncs/README.md)核对。以 `ottllog.NewParser`、`EnablePathContextNames`、`StandardFuncs` 的实际解析和执行结果为准。
- [功能开关](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/documentation.md)保持上游默认值。包含默认启用的动态列表参数。动态下标与动态映射字面量键分开处理，前者要支持，后者随默认关闭的实验开关一起拒绝。

## 交付矩阵

| 类别 | 现有 MoonBit 行为 | 终验交付与验收重点 |
|---|---|---|
| 语句与条件 | 按序编辑，支持 `where`、比较、布尔短路与括号 | 完整编辑器调用、独立条件、转换器及返回值索引。核对优先级、短路与前序写入对后续语句的影响 |
| 调用参数 | 位置、命名和可选参数，重复绑定见下文 | 按函数签名支持位置、命名、可选参数、函数引用、嵌套调用及动态列表参数。核对错误参数顺序、重复参数与类型 |
| 字面量与类型 | 结构化值、字节、标识符、时间、数值、布尔及空值 | 对齐转义、正负数、浮点、十六进制字节串、枚举、`nil`、列表和映射。核对缺失、空值、空容器及赋值语义 |
| 路径和下标 | 结构化正文、严重级别文本、嵌套属性、动态下标、资源与作用域属性读写 | 覆盖官方日志字段，包括结构化正文、时间、标识符、标志、事件名、严重级别枚举与丢弃计数。支持静态键、动态键、列表索引、多层路径及越界处理 |
| 上下文与副作用 | 修改日志副本，原输入保持不变 | 在隔离副本中按上游权限读写 `log`、`resource`、`scope` 及别名 `instrumentation_scope`。同一记录的 `log.cache` 在语句间共享，跨记录清空。核对各层最终状态和只读路径错误 |
| 运算与比较 | 六种比较符和 `not/and/or` | 补齐正负号、四则运算、括号、时间与时长运算及跨类型比较，核对整数除法、混合数值和除零错误 |
| 函数库 | 109 个确定性函数有对拍样例，另 3 个函数按属性验证 | [固定版本注册表中的 112 个名称](standard-functions.txt)逐个核对签名、返回值和副作用，包含正则、时间、集合与格式转换。按上游对当前上下文的限制处理 |
| 错误与回放 | 单条记录首错停止，可选追踪 | 单独核对编译失败、条件失败和编辑失败，记录首错序号及失败前状态。另提供批量回放、逐条诊断及追踪开销评测 |

**不纳入终验**：不启用 Alpha 版 Lambda、动态映射字面量键、实验函数和 Collector 自身遥测资源路径。无前缀旧式路径、其他信号的独立上下文、自定义 Go 扩展、Collector YAML、网络采集、OTLP 传输均在范围外。目标限于上述日志环境，不宣称覆盖全部 Collector。

## 可复现案例

当前 MoonBit 示例见 [log_preview](../examples/log_preview/main.mbt)。对已有 `service=billing` 的日志，即使资源中写着 `checkout`，也会保留 billing 和 WARN，删除授权属性。对清洗后的 checkout 日志重跑，三步依次为 `skipped, unchanged, unchanged`。

以下结果来自 [Go 参考测试](../tools/oracle/compatibility_test.go)，14 组正例已按相同规则和初值纳入 `ref-` 系列快照。各例独立，初始正文为 `id=123`，属性 `x` 为 `before`。

| 参考用例 | 规则或输入 | v1.6.0 实测结果 |
|---|---|---|
| ordered | 先 `set(log.cache["total"], 2 + 3 * 4)`，再 `set(log.body, Concat(["checkout", "slow"], "-")) where log.cache["total"] > 10` | 缓存值 14，第二条命中，正文为 `checkout-slow` |
| nested | 正文设为 `{"a":{"b":["first","second"]}}`，再读取 `log.body["a"]["b"][1]` | `second` |
| dynamic | 属性 key 为 region，region 为 east，读取 `log.attributes[log.attributes["key"]]` | `east` |
| mixed | `set(log.body, 1 + 1.5)` | 浮点数 `2.5`。该版本语言说明与实现有差异，此处按实测保留回归 |
| regex | `replace_pattern(log.body, "id=[0-9]+", "id=***")` | `id=***` |
| enum | 把 `SEVERITY_NUMBER_WARN` 写入 `log.severity_number` 并读回 | 整数 `13` |
| 失败阶段 | `set(log.body, 1 + )` 与 `set(log.body, 1 / 0)` | 前者解析失败，后者能解析，执行时报错 |

在仓库根目录运行以下命令。前两行运行 MoonBit，后两行进入独立的官方 Go 测试模块，需 Go 1.26.x。

```sh
moon run examples/log_preview
moon test --deny-warn
cd tools/oracle
go test -mod=readonly -count=1 -v .
go run -mod=readonly . -check
```

## 验证范围

[生成器](../tools/oracle/coverage.go)包装官方 Factory，按实际成功执行的函数记录用例 ID。319 组原始输入、48 组 PCG(526, 167) 生成输入和 133 组新增正例，共 500 组正例，含 153 组多语句。另有 179 组共同拒绝、3 组独立条件、107 组首错定位。8 组早期缺口已移入回放。每个带参数的函数均有缺参反例。两端独立验证当前时间与 UUID 属性。Go 测试检查五个默认开关。路径列是去除字符串后的源码引用。

MoonBit 从第一条开始重放每个前缀，比较开关追踪后的各层状态和类型。失败时按 ID 和最短失败前缀定位。变异测试修改命中、缓存、正文类型、首错位置及阶段，验证回放会报错。前缀缩减保留原始顺序，不尝试重排或删除中间依赖。

[新增回归输入](../testdata/ottl/regressions.jsonl)以 `abc` 作为初始正文。每行对应一个独立测试。成功时逐条比对官方快照，失败时由 Go 核验预期阶段和规则号，再由 MoonBit 比较开关追踪时的诊断。用 `moon test --filter '*calendar refuses impossible date*'` 可单独回放。更新输入后在 tools/oracle 下运行 `go run .` 并审查生成的 regressions_test.mbt。CI 使用 `-check` 检查漂移。

### 测试计数和覆盖率

从 548abd8 的 44 项增加到 291 项。新增 52 项直接测试公开 API 的行为，另有 195 项由新规则生成独立测试，其中成功回放 133 项、编译失败 25 项、条件失败 2 项、编辑器失败 35 项。原有批量对拍仍按原测试组织。两种后端、单独执行的文档测试和 Go 任务不叠加计数。

在 Windows x64、MoonBit RC3、默认 Wasm-GC 下，用以下命令复测。覆盖工具的 summary 从 2660/3091（86.06%）提高到 2988/3211（93.06%）。分母随代码变化，包括两个在 CI 中单独运行的示例。这里统计编译器插桩位置，不表示完整的语义覆盖。未覆盖部分包括 XML 大结果保护、部分时区和编码异常、内部防御性检查。

```sh
moon coverage clean
moon test --enable-coverage --deny-warn
moon coverage report -f summary
```

## Argument binding

`set`, `delete_key` and `IsString` accept positional arguments followed by named
arguments. The v1.6.0 parser accepts duplicate bindings such as
`set(log.body, target=log.body)`, leaving the value slot unset. MoonOTTL
rejects these at compile time with `Signature`. They are excluded from the
shared invalid count. Unknown names report `UnknownFunction`.

## 数值比较

整数之间保留 Int64 精度。混合比较按上游行为把整数提升为 Double，
因此 `9007199254740993 == 9007199254740992.0` 成立，而去掉小数点后不成立。
快照分别用 `i:`、`f:`、`n:` 表示整数、浮点数和存在但为空的属性。

## 动态下标

路径和调用结果可用作下标，例如 `log.attributes[log.body]`。
算术下标写成 `log.body[(1+1)]`，裸写 `[1+1]` 不符合上游语法。
映射字面量仍只允许固定字符串键。删除列表范围时起点包含、终点排除。

## 字节串和标识符

`Binary` 保存原始字节，`Identifier` 表示转换器构造的标识符。
直接向 ID 字段写入裸字节会报错。`TraceID` 接受 16 个原始字节或 32 个十六进制字符，
`SpanID` 接受 8 个原始字节或 16 个十六进制字符。空 ID 的字符串视图为全零。

`Decode` 已接入四种 Base64 变体及 UTF-8、ASCII 和 ISO-8859-1 的部分拼写。
上游 textutils 还有其他字符集和别名，尚未完全覆盖。Base64 结果目前要求是有效 UTF-8。

## 时间与时长

`Timestamp` 和 `Duration` 用有符号 64 位纳秒表示。时间戳换算为整秒、
毫秒或微秒时向下取整，时长换算为整数时向零截断。相差 1 ns 的负值
会落在不同的整数区间。当前时间戳范围受 Int64 纳秒限制。

日历与时区使用 [chrono_tz-mbt 0.1.9](https://github.com/walkzzz/chrono_tz-mbt)
及其依赖 tzif-engine 0.1.0（均为 Apache-2.0）。默认时区固定为 UTC，
Go 快照工具也固定该默认值。显式 IANA 时区按库内数据解析。已验证闰日、
纽约春季切换前后、上海本地时刻。格式指令、语言环境和夏令时重叠时刻
仍需逐项对齐。`Now` 取宿主毫秒时钟，两端各自做区间断言。

## 字符串

`Index` 和 `Substring` 按 UTF-8 字节计数。切片跨字符时可使用第四个参数
`true` 向内收缩范围。非安全模式截出的非法 UTF-8 无法表示为 MoonBit 字符串，
当前返回执行错误。大小写使用 [unicode-data 0.9.0](https://github.com/moonbit-community/tonyfettes-unicode)
的简单字符映射（Apache-2.0）。`Format` 已测试 %s、%d、%t、%v、%% 和整数补零，
Go fmt 的全部动词、标志及参数索引仍有差距。

## 模式匹配

使用 [moonbit-regexp 0.1.1](https://github.com/jiujitong/moonbit-regexp)（MIT）。
已验证 RE2 子集、命名捕获、数字与命名替换、通配符字符组、否定字符组和嵌套花括号分支。Unicode 属性类、Go regexp 的全部选项和任意转换器引用仍有差异。

替换回调已对拍 ToLowerCase、ToUpperCase、ToCamelCase 和 ToSnakeCase。匹配时将 Trim 或 Base64Encode 用作单参数回调会返回编辑错误。对 `replace_pattern(log.body,"(bc)","$1",Hex)`，Go v1.6.0 在反射绑定时发生 panic。MoonOTTL 选择对捕获结果做十六进制编码，该行为仅由 state_edges_test.mbt 的本地用例验证，不计入官方对拍。

## CSV 与 Grok

CSV 使用 MoonBit core 的 csv 解码器。Grok 的 245 条模式定义由
[elastic/go-grok v0.3.1](https://github.com/elastic/go-grok/tree/v0.3.1/patterns)
生成，采用 Apache-2.0，见 [NOTICE](../NOTICE-GROK.txt)。
`go run . -check` 同时验证模式表。模式表条数不代表正则语法兼容度。
实际对拍覆盖命名字段、类型提示、自定义定义和无匹配。

## XML

[XPath 1.0 求值器 0.1.0](https://github.com/cravan371/xpath-evaluator)（MIT）
使用 [Milky2018/xml 0.6.1](https://github.com/moonbit-community/xml-mbt)（Apache-2.0）。
模块显式声明 XML 版本以兼容当前工具链。解析树最大深度为 64。
已比对命名空间声明、局部名、属性、重复子元素、查询多项与无匹配。
带前缀的 XPath 与序列化保真度仍需核对。

## User-Agent

使用 [uap-go db9adb27a0b8](https://github.com/ua-parser/uap-go/tree/db9adb27a0b8)
中保存的 365 条 UA 和 202 条 OS 规则。生成器见 tools/oracle/ua.go，
版权和授权见 [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md)。
测试核对 567 条都能编译。curl、Windows Firefox 及未知客户端会逐字段对拍。
其他规则仍可能受两端正则方言差异影响。

## 摘要

MD5、SHA1、SHA256、SHA512 调用 MoonBit core 的标准接口，以 UTF-8 编码字符串，
返回小写十六进制。上游 StringGetter 拒绝裸字节字面量。兼容旧日志中的 MD5 和
SHA1 字段时可用这两个接口，安全敏感的完整性验证应使用合适的现代认证方案。

## UUID 和散列

FNV 返回有符号 64 位整数。Murmur3Hash 和 Murmur3Hash128 按小端字节输出十六进制，XXH3 与 XXH128 按高位在前输出。UUID 使用宿主安全随机源。UUIDv7 编码毫秒时间，不保证同一毫秒内有序。RC3 的 Wasm-GC 需要调用方通过 entropy 参数提供安全随机字节。未提供或长度不正确会返回运行错误。上游会接受 UUID(1) 并忽略参数，本库拒绝多余参数。

## 其他边界

批量 JSONL 将每一行作为正文，遇到重复键或非法行会返回 InvalidJson。规则分歧按相同序号比较，先比较执行状态、错误阶段与类别，再比较每步的各层值。同样的规则中含有时间或随机函数时也可能产生分歧。追踪按属性键或字段汇总，资源和作用域整图改写不展开全部子键。复杂值转为文本、跨类型比较、字段写入权限和详细错误内容还需要更多上游案例验证。
