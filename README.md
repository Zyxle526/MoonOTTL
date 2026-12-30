# MoonOTTL

纯 MoonBit 的 OpenTelemetry 日志规则解释器。可以在本地预览属性清洗、字段补齐和严重级别调整。库本身不需要 Go、Collector 或网络，当前支持 OTTL 日志语句的一个子集。

## 兼容目标与实测案例

终验目标为 OpenTelemetry `pkg/ottl v1.6.0` 默认开关下的完整日志上下文，使用显式路径。当前版本只实现下方支持矩阵中的子集。可查阅[逐项交付范围与案例](docs/compatibility.md)、[上游标准函数清单](docs/standard-functions.txt)和[官方解释器测试](tools/oracle/compatibility_test.go)。清单记录的是目标，Go 测试只验证参考行为。

## 本地运行

需要 MoonBit 工具链。默认后端为 Wasm-GC。当前接口文件使用 moon 0.1.20261218、moonc v1.0.0-rc3 生成。使用 RC2 运行 `moon info` 会产生文件头注释差异。进入模块根目录运行以下命令。

```sh
moon check --deny-warn
moon test --deny-warn
moon fmt --check
moon info
moon build
moon run examples/log_preview
```

[最小示例](examples/log_preview/main.mbt) 只编译一次三条规则，依次补服务标签、移除授权属性、调整严重级别。每行最后三个状态分别对应这三条规则。

```text
MoonOTTL | rules: tag, redact, grade
normal | service=checkout auth=absent severity=INFO | changed, changed, changed
missing | service=- auth=absent severity=DEBUG | skipped, changed, skipped
existing | service=billing auth=absent severity=WARN | skipped, changed, skipped
replay | service=checkout auth=absent severity=INFO | skipped, unchanged, unchanged
input unchanged: true
```

`missing` 的资源属性没有服务名，因此不会写入空标签。`existing` 保留已有的 billing 标签。`replay` 再次执行时仍会尝试删除授权字段，但字段已经不存在，所以状态为 `unchanged`。

## 接入方式

在包含此本地模块的 MoonBit 工程中，按 [示例包](examples/log_preview/moon.pkg) 导入 `Zyxle526/MoonOTTL`，别名为 `@ottl`。公开入口见 [pkg.generated.mbti](pkg.generated.mbti)，数据类型由根包重新导出。

```mbt
let program = @ottl.compile([
  "set(log.body, \"ready\") where IsString(log.body)",
  "delete_key(log.attributes, \"authorization\")",
]).unwrap()
let input = @ottl.LogContext::new("incoming", attrs={"authorization": Text("demo")})
let report = program.run(input, trace=true).unwrap()
println(report.log.body)
```

示例使用已知规则。对外部输入请分别处理 `compile` 和 `run` 的 `Err(Diagnostic)`。编译校验整组规则，执行时对日志做独立复制。失败在首错停止，返回诊断和可选轨迹，原记录不变。一个程序可多次运行，各次互相隔离。

## 支持矩阵

| 能力 | 当前边界 | 对应验证 |
|---|---|---|
| `set` | 可写 `log.body`、`log.severity_text` 和 `log.attributes["key"]`。正文支持结构化值，严重级别文本使用字符串 | body、read-level、copy、bool、limit、min-input |
| 读取 | 上述路径及可读写的 `resource.attributes["key"]`。键名内的点保留原义 | dotted、copy、demo-missing |
| `delete_key` | 仅 `log.attributes` 和字符串键表达式。删除缺失键无副作用 | double-drop、drop-then-check |
| 标量 | 双引号字符串采用 JSON 转义子集、布尔值、有符号 64 位整数和浮点数。属性写入 `nil` 保留键 | utf、literal、no-coercion、trace_test.mbt |
| 比较 | `== != < <= > >=`。不做字符串和数字互转，整数与浮点数可以混合比较。缺失与空串有别 | where-1 至 where-13 |
| 逻辑 | `where`、`IsString` 条件、括号，优先级 `not > and > or`，短路求值 | logic-1 至 logic-9、logic_wbtest.mbt |
| 顺序和追踪 | 每个输入字符串一条规则，后续读取前面写入的值。可区分跳过、无变化、修改、失败 | sequence_test.mbt、oracle_test.mbt、trace_test.mbt |

输入属性可携带完整 Int64 范围。与上游 v1.6.0 一样，字面量先解析绝对值再应用负号，因此 `-9223372036854775808` 必须通过输入属性传入。默认最多 1024 条规则，每条最多 65536 个 Unicode 码点，可用 `max_rules`、`max_chars` 调整。条件嵌套限制为 64 层因子。规则号和行列从 1 开始，列按源码码点计，结束位置不包含在内。

追踪默认关闭。开启后只记录规则号、源码范围和状态，发生修改时带目标路径。路径包含静态属性键名，键名也应避免敏感内容。追踪不包含正文、字段值或完整规则。输出记录仍可能包含业务数据，请根据自身策略处理。

还支持四则运算、嵌套容器、动态下标、`log.cache`、作用域及资源属性。所有写入仅作用于本次运行的副本。见[可执行示例](README.mbt.md)。当前不执行 Trace/Metric 规则、Collector YAML、正则、任意脚本或网络传输。

## 官方差分回归

普通 `moon test` 从 [离线快照](oracle_data_test.mbt) 回放，测试函数数与夹具数分别统计。输入为合成数据。快照用类型前缀区分字符串、整数、浮点数、布尔、空值、列表和映射。

- [成功用例](testdata/ottl/cases.jsonl) 逐条回放，核对正文、日志属性、缓存、资源、作用域、命中及变更路径。
- [解析负例](testdata/ottl/rejections.jsonl) 区分共同拒绝与暂未支持的语法。[独立条件和首错样例](testdata/ottl/boundaries.jsonl) 核对求值结果、阶段及首个失败序号。

[Go 适配器](tools/oracle/main.go) 调用官方 `ottllog.NewParser` 与 `Statement.Execute`，仅用于生成和校验夹具。需要 Go 1.26.x，首次获取模块依赖时需要联网。进入仓库根目录后执行以下命令。

```sh
cd tools/oracle
go mod download
go mod verify
go run -mod=readonly . -check
```

`-check` 只校验，出现差异时返回非零状态。新增用例后在该目录运行 `go run .`，回到根目录审阅 `git diff -- oracle_data_test.mbt` 并重新运行测试。不要用重生成来掩盖未解释的差异。

## 来源与许可

本库基于 [OTTL 语言说明](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/LANGUAGE.md)、[日志上下文](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/v0.167.0/pkg/ottl/contexts/ottllog) 和 [函数说明](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/v0.167.0/pkg/ottl/ottlfuncs) 独立实现。上游 [Collector Contrib v0.167.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/12e6ffebc669eb1ff62351328dc39b0fd1816791) 与对拍用 Go 模块 `pkg/ottl v1.6.0` 指向同一提交，采用 [Apache-2.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/LICENSE)。本项目采用 [Apache-2.0](LICENSE)。
