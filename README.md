# MoonOTTL

纯 MoonBit 的 OpenTelemetry 日志规则解释器。可以在本地预览属性清洗、字段补齐和严重级别调整。库本身不需要 Go、Collector 或网络，当前支持 OTTL 日志语句的一个子集。

## 适用范围

以 OpenTelemetry `pkg/ottl v1.6.0` 的日志上下文、显式路径和默认功能开关为基准。适合在修改 Collector 配置前，用一批样例日志检查字段会怎样变化。比如清洗网关授权字段、补齐服务标签、比较两版告警规则。

[可执行教程](README.mbt.md) · [兼容范围和差异](docs/compatibility.md) · [函数执行覆盖](docs/coverage.md) · [双后端性能](docs/performance.md)

## 本地运行

需要 MoonBit 工具链。默认后端为 Wasm-GC。当前接口文件使用 moon 0.1.20261218、moonc v1.0.0-rc3 生成。使用 RC2 运行 `moon info` 会产生文件头注释差异。进入模块根目录运行以下命令。

默认分支可以直接运行。首次安装需联网获取 MoonBit 依赖。

```sh
git clone https://github.com/Zyxle526/MoonOTTL.git
cd MoonOTTL
moon update
moon check --deny-warn
moon test --deny-warn
moon fmt --check
moon info
moon build
moon test README.mbt.md --deny-warn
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

## 在自己的项目里使用

当前源码版本为 0.2.0，尚未发布到 Mooncakes。在仓库根目录用 PowerShell 7 执行 `pwsh -File tools/verify-consumer.ps1` 可以直接验证本地包。[脚本](tools/verify-consumer.ps1)调用 `moon package`，在新建的临时目录中解压为 lib，建立独立 demo 模块，用 `moon work init lib demo` 连接两个模块，再从 demo 目录运行 `moon run . --target wasm-gc` 和 `moon run . --target native`。脚本会打印临时目录供检查。两端预期输出相同。

```text
service=checkout removed=true severity=WARN
first difference record=1 rule=1
```

手动接入时，把本地源码与自己的项目放在同一个 MoonBit 工作区。在项目的 moon.mod 中加入 `import { "Zyxle526/MoonOTTL@0.2.0", }`。发布后可使用 `moon add Zyxle526/MoonOTTL@0.2.0` 获取依赖。消费包的 moon.pkg 导入 `import { "Zyxle526/MoonOTTL" @ottl, }` 即可。[公开接口](pkg.generated.mbti)从根包提供。

```mbt
fn main {
  let program = @ottl.compile(["delete_key(log.attributes, \"authorization\")"]).unwrap()
  let input = @ottl.LogContext::new("incoming", attrs={"authorization": Text("demo")})
  let report = program.run(input, trace=true).unwrap()
  println(report.log.attrs.is_empty())
}
```

示例使用已知规则。对外部输入请分别处理 `compile` 和 `run` 的 `Err(Diagnostic)`。编译校验整组规则，执行时对日志做独立复制。失败在首错停止，返回诊断和可选轨迹，原记录不变。一个程序可多次运行，各次互相隔离。

## 规则与回放

| 入口 | 用途 |
|---|---|
| `compile` / `Program::run` | 一次编译一组规则，每个字符串一条语句。支持命名参数、嵌套调用、算术、布尔短路、动态索引和条件编辑 |
| `compile_condition` / `Condition::eval` | 独立判断是否命中，不写入字段 |
| `run_batch` / `run_jsonl` | 按序返回独立结果。默认 Stop 在首错行结束，Collect 保留错误并继续。processed 包含失败行，行号从 1 开始 |
| `first_difference` | 按记录、规则顺序比较两版程序的状态和中间值。返回首个分歧的序号及两侧状态，Changed 带路径。建议只比较确定性规则 |

`moon run examples/jsonl` 演示如何保留坏行的行号。每行 JSON 值作为正文，整数尽量保留 Int64 精度。JSONL 不是 OTLP 封装格式。遇到空行或重复键会报错，末尾单个换行符不产生新记录。

- 正文使用 Value。可处理标量、列表、映射、字节、标识符、时间及持续时间。文本输入仍可用 LogContext::new。属性赋 nil 保留空值，删除键用 delete_key。
- 路径包括 log、resource、scope 和 instrumentation_scope。log.cache 在同一条记录的规则间共享，每次运行从空缓存开始。默认追踪关闭，开启后记录序号、源码范围、跳过、无变化、修改或失败。路径可能含敏感键名，完整报告可能含业务数据。
- 默认上限为 1024 条规则、每条 65536 个 Unicode 码点，可调整 max_rules 与 max_chars。max_expression_depth 按嵌套括号、列表和映射计数，max_container_depth 限制数据嵌套，二者都接受 1 到 64，默认 64。源码行、列、规则号从 1 开始。
- 已覆盖正则替换、Grok、JSON、CSV、XML、网络字段、日期、摘要等常见场景。RC3 的 Wasm-GC 无内置安全随机源，使用 UUID 函数时须提供 entropy 回调。字符集、格式化、正则、时区和 XML 等限制见[差异表](docs/compatibility.md)。不执行 Trace/Metric 上下文、实验语法、Collector YAML 或网络传输。

## 官方差分回归

Native 和 Wasm-GC 各运行 291 项测试，其中包含 14 个文档示例。CI 分别检查每个后端至少通过 200 项，并单独运行 README 示例。后者不重复计数。覆盖率和回归方法见[验证记录](docs/compatibility.md#验证范围)。

普通 `moon test` 从[原始快照](oracle_data_test.mbt)和[按场景命名的回归测试](regressions_test.mbt)回放，测试函数数与夹具数分别统计。输入为合成数据。快照用类型前缀区分字符串、整数、浮点数、布尔、空值、列表和映射。

- [成功用例](testdata/ottl/cases.jsonl) 逐条回放，核对正文、日志属性、缓存、资源、作用域、命中及变更路径。
- [解析负例](testdata/ottl/rejections.jsonl) 区分共同拒绝与暂未支持的语法。[独立条件和首错样例](testdata/ottl/boundaries.jsonl) 核对求值结果、阶段及首个失败序号。

[Go 适配器](tools/oracle/main.go) 调用官方 `ottllog.NewParser` 与 `Statement.Execute`，仅用于生成和校验夹具。需要 Go 1.26.x，首次获取模块依赖时需要联网。进入仓库根目录后执行以下命令。

```sh
cd tools/oracle
go mod download
go mod verify
go test -mod=readonly -count=1 .
go run -mod=readonly . -check
```

109 个确定性函数有执行对拍，Now、UUID 和 UUIDv7 单列属性测试。500 组正例包含 48 组固定种子样例。另有 179 组共同拒绝、3 组独立条件和 107 组首错定位。每个样例都能按 ID 查找。覆盖数字不代表所有参数和错误语义都与上游等价。

`-check` 只校验，出现差异时返回非零状态。新增用例后在该目录运行 `go run .`，回到根目录审阅 `git diff -- oracle_data_test.mbt regressions_test.mbt docs/coverage.md` 并重新运行测试。不要用重生成来掩盖未解释的差异。

## 来源与许可

本库基于 [OTTL 语言说明](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/pkg/ottl/LANGUAGE.md)、[日志上下文](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/v0.167.0/pkg/ottl/contexts/ottllog) 和 [函数说明](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/v0.167.0/pkg/ottl/ottlfuncs) 独立实现。上游 [Collector Contrib v0.167.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/12e6ffebc669eb1ff62351328dc39b0fd1816791) 与对拍用 Go 模块 `pkg/ottl v1.6.0` 指向同一提交，采用 [Apache-2.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.167.0/LICENSE)。本项目采用 [Apache-2.0](LICENSE)。


第三方依赖和移植说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 和 [Grok 声明](NOTICE-GROK.txt)。
