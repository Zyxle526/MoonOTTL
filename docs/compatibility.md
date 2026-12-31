# MoonOTTL 日志上下文兼容范围

终验目标是完整实现 **OpenTelemetry OTTL v1.6.0 在 Log Context、显式路径、默认功能开关下的语言和标准函数语义**。当前 MoonBit 版本仅实现[现有子集](../README.md#支持矩阵)。下表是交付与测试依据，每一行都要核对，不能用用例总数代替语法覆盖。

## 如何确定版本

- [Collector Contrib v0.167.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/12e6ffebc669eb1ff62351328dc39b0fd1816791/pkg/ottl) 与 [Go 模块 pkg/ottl v1.6.0](https://proxy.golang.org/github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/@v/v1.6.0.info) 对应同一提交。依赖见 [go.mod](../tools/oracle/go.mod)。
- 按 [LANGUAGE.md](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/LANGUAGE.md)、[grammar.go](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/grammar.go)、[Log Context](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/contexts/ottllog/README.md) 和[标准函数](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/ottlfuncs/README.md)核对。以 `ottllog.NewParser`、`EnablePathContextNames`、`StandardFuncs` 的实际解析和执行结果为准。
- [功能开关](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/documentation.md)保持上游默认值。包含默认启用的动态列表参数。动态下标与动态映射字面量键分开处理，前者要支持，后者随默认关闭的实验开关一起拒绝。

## 交付矩阵

| 类别 | 现有 MoonBit 行为 | 终验交付与验收重点 |
|---|---|---|
| 语句与条件 | 按序编辑，支持 `where`、比较、布尔短路与括号 | 完整编辑器调用、独立条件、转换器及返回值索引。核对优先级、短路与前序写入对后续语句的影响 |
| 调用参数 | 三个函数的限定位置参数 | 按函数签名支持位置、命名、可选参数、函数引用、嵌套调用及动态列表参数。核对错误参数顺序、重复参数与类型 |
| 字面量与类型 | 字符串、布尔、十进制整数，缺失值可与 `nil` 比较 | 对齐转义、正负数、浮点、十六进制字节串、枚举、`nil`、列表和映射。核对缺失、空值、空容器及赋值语义 |
| 路径和下标 | 结构化正文、严重级别文本、嵌套属性、动态下标、资源与作用域属性读写 | 覆盖官方日志字段，包括结构化正文、时间、标识符、标志、事件名、严重级别枚举与丢弃计数。支持静态键、动态键、列表索引、多层路径及越界处理 |
| 上下文与副作用 | 修改日志副本，原输入保持不变 | 在隔离副本中按上游权限读写 `log`、`resource`、`scope` 及别名 `instrumentation_scope`。同一记录的 `log.cache` 在语句间共享，跨记录清空。核对各层最终状态和只读路径错误 |
| 运算与比较 | 六种比较符和 `not/and/or` | 补齐正负号、四则运算、括号、时间与时长运算及跨类型比较，核对整数除法、混合数值和除零错误 |
| 函数库 | `set`、`delete_key`、`IsString` 的限定用法 | [固定版本注册表中的 112 个名称](standard-functions.txt)逐个核对签名、返回值和副作用，包含正则、时间、集合与格式转换。按上游对当前上下文的限制处理 |
| 错误与回放 | 单条记录首错停止，可选追踪 | 单独核对编译失败、条件失败和编辑失败，记录首错序号及失败前状态。另提供批量回放、逐条诊断及追踪开销评测 |

**不纳入终验**：不启用 Alpha 版 Lambda、动态映射字面量键、实验函数和 Collector 自身遥测资源路径。无前缀旧式路径、其他信号的独立上下文、自定义 Go 扩展、Collector YAML、网络采集、OTLP 传输均在范围外。目标限于上述日志环境，不宣称覆盖全部 Collector。

## 可复现案例

当前 MoonBit 示例见 [log_preview](../examples/log_preview/main.mbt)。对已有 `service=billing` 的日志，即使资源中写着 `checkout`，也会保留 billing 和 WARN，删除授权属性。对清洗后的 checkout 日志重跑，三步依次为 `skipped, unchanged, unchanged`。

以下结果来自 [Go 参考测试](../tools/oracle/compatibility_test.go)，尚未计入 MoonBit 已通过的对拍数量。各例独立，初始正文为 `id=123`，属性 `x` 为 `before`。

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

## 如何判定完成

当前 `go test` 校验官方注册表、14 组正向执行案例及独立条件、失败阶段与实验语法边界。`go run . -check` 独立复核已有快照，`moon test` 回放 50 组正例及 21 组拒绝用例。现有 8 组“上游能解析、本库尚未支持”的用例保留在[拒绝清单](../testdata/ottl/rejections.jsonl)，实现时须移到正向或运行错误对拍，不能直接删去。

终验时每条默认语法分支及每个注册函数都要有 MoonBit 侧对应测试，列明用例编号和差异。固定输入比较解析接受性、逐步命中、类型、值、修改路径及首错阶段。随机标识符和当前时间按格式、版本或调用时间区间断言。增补的 Go 参考测试单独通过只说明基准可用。矩阵仍有未覆盖项或未解释差异时，不能标记为完整兼容。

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
当前覆盖该库支持的 RE2 子集、命名捕获、数字与命名替换、普通通配符。
Unicode 属性类、Go regexp 的全部选项、glob 花括号分支和任意转换器引用
尚未完全覆盖。替换函数参数可用 ToLowerCase、ToUpperCase、ToCamelCase、
ToSnakeCase、Trim、Hex 和 Base64Encode。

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
