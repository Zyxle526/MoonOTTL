# Scalar preview baseline

Windows x64, AMD Ryzen 9 8945HX, moon 6ec65ea, moonc and moonrun v1.0.0-rc3+59b6157b9.
Run `moon bench --release --target native` and `moon bench --release --target wasm-gc`.
Discard the first invocation per target. Take the median of three subsequent
invocation means. Each mean uses ten samples with adaptive repetitions.
[Raw results](baseline.txt) include standard deviations and ranges.

[Workload](../preview_bench_test.mbt) deletes a token and sets WARN on a slow log.
Runs reuse one compiled program and the same single-attribute input. They include
copying the input and retaining each result through Bench.keep. No I/O is timed.

|Target|Compile µs|One ns off/on|10k ms off/on|Million records/s off/on|10k trace cost|
|---|---:|---:|---:|---:|---:|
|Native|5.03|572.91 / 642.55|5.59 / 6.41|1.79 / 1.56|+14.7%|
|Wasm-GC|1.44|98.89 / 114.74|0.93818 / 1.09|10.66 / 9.17|+16.2%|

Across the three invocations the 10k untraced means ranged from 5.57 to
5.66 ms on Native and 0.9344 to 1.03 ms on Wasm-GC. These are local
microbenchmarks. Real inputs vary in size and rule hit rate.
