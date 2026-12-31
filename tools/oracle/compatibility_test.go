package main

import (
	"context"
	"go.opentelemetry.io/collector/featuregate"
	"maps"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/contexts/ottllog"
	"github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/ottlfuncs"
	"go.opentelemetry.io/collector/component"
	"go.opentelemetry.io/collector/pdata/pcommon"
	"go.opentelemetry.io/collector/pdata/plog"
	"go.uber.org/zap"
)

// Keep the target inventory independent of the implementation's support status.
func TestStandardInventory(t *testing.T) {
	funcs := ottlfuncs.StandardFuncs[*ottllog.TransformContext]()
	names := slices.Sorted(maps.Keys(funcs))
	data, err := os.ReadFile("../../docs/standard-functions.txt")
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(strings.Fields(string(data)), names) {
		t.Fatalf("official registry (%d): %s", len(names), strings.Join(names, " "))
	}
	t.Logf("pkg/ottl v1.6.0: %d standard functions", len(names))
}

// These are upstream-only expectations. A pass here never establishes
// MoonBit support. Each case starts with a fresh log and an empty cache.
func TestLogReference(t *testing.T) {
	p, err := ottllog.NewParser(ottlfuncs.StandardFuncs[*ottllog.TransformContext](), component.TelemetrySettings{Logger: zap.NewNop()}, ottllog.EnablePathContextNames())
	if err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		name  string
		rules []string
		want  any
	}{
		{"resource", []string{`set(resource.attributes["x"], "value")`, `set(log.body, resource.attributes["x"])`}, "value"},
		{"nested", []string{`set(log.body, {"a": {"b": ["first", "second"]}})`, `set(log.body, log.body["a"]["b"][1])`}, "second"},
		{"mixed", []string{`set(log.body, 1 + 1.5)`}, 2.5},
		{"math", []string{`set(log.body, 2 + 3 * 4)`}, int64(14)},
		{"nil", []string{`set(log.attributes["x"], nil)`, `set(log.body, "missing") where log.attributes["x"] == nil`}, "missing"},
		{"float", []string{`set(log.body, 1.5 * 2.0)`}, 3.0},
		{"concat", []string{`set(log.body, Concat(["x", "y"], "-"))`}, "x-y"},
		{"regex", []string{`replace_pattern(log.body, "id=[0-9]+", "id=***")`}, "id=***"},
		{"cache", []string{`set(log.cache["x"], "v")`, `set(log.body, log.cache["x"])`}, "v"},
		{"dynamic", []string{`set(log.attributes["key"], "region")`, `set(log.attributes["region"], "east")`, `set(log.body, log.attributes[log.attributes["key"]])`}, "east"},
		{"named", []string{`set(value="ok", target=log.body)`}, "ok"},
		{"enum", []string{`set(log.severity_number, SEVERITY_NUMBER_WARN)`, `set(log.body, log.severity_number)`}, int64(13)},
		{"bytes", []string{`set(log.body, 0x0001)`}, []byte{0, 1}},
		{"ordered", []string{`set(log.cache["total"], 2 + 3 * 4)`, `set(log.body, Concat(["checkout", "slow"], "-")) where log.cache["total"] > 10`}, "checkout-slow"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rl := plog.NewResourceLogs()
			sl := rl.ScopeLogs().AppendEmpty()
			log := sl.LogRecords().AppendEmpty()
			log.Body().SetStr("id=123")
			log.Attributes().PutStr("x", "before")
			cache := pcommon.NewMap()
			ctx := ottllog.NewTransformContext(rl, sl, log, ottllog.WithCache(&cache))
			rules, err := p.ParseStatements(tc.rules)
			if err != nil {
				t.Fatal(err)
			}
			for i, r := range rules {
				_, hit, err := r.Execute(context.Background(), ctx)
				if err != nil || !hit {
					t.Fatalf("rule %d: hit=%v err=%v", i+1, hit, err)
				}
				if tc.name == "ordered" && i == 0 {
					if total, ok := cache.Get("total"); !ok || total.AsRaw() != int64(14) {
						t.Fatal("expected integer 14 in log.cache after the first statement")
					}
				}
			}
			if got := log.Body().AsRaw(); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("got %#v, want %#v", got, tc.want)
			}
			t.Logf("body=%#v", tc.want)
		})
	}
}

func TestReferenceBoundaries(t *testing.T) {
	p, err := ottllog.NewParser(ottlfuncs.StandardFuncs[*ottllog.TransformContext](), component.TelemetrySettings{Logger: zap.NewNop()}, ottllog.EnablePathContextNames())
	if err != nil {
		t.Fatal(err)
	}
	rl := plog.NewResourceLogs()
	sl := rl.ScopeLogs().AppendEmpty()
	log := sl.LogRecords().AppendEmpty()
	log.Body().SetStr("abc")
	ctx := ottllog.NewTransformContext(rl, sl, log)
	cond, err := p.ParseCondition(`IsString(log.body) and log.attributes["absent"] == nil`)
	if err != nil {
		t.Fatal(err)
	}
	if hit, err := cond.Eval(context.Background(), ctx); err != nil || !hit {
		t.Fatalf("condition: %v %v", hit, err)
	}
	for _, source := range []string{`set(log.body, 1 / 0)`} {
		stmt, err := p.ParseStatement(source)
		if err != nil {
			t.Fatal(err)
		}
		if _, hit, err := stmt.Execute(context.Background(), ctx); err == nil || !hit {
			t.Fatalf("%s: expected execution error", source)
		}
		t.Logf("%s: execution error as expected", source)
	}
	for _, source := range []string{`set(log.body, 1 + )`, `set(log.body, {log.body: 1})`, `set(log.body, MapEach(["a"], (x) => x))`} {
		if _, err := p.ParseStatement(source); err == nil {
			t.Fatalf("%s: expected rejection", source)
		}
		t.Logf("%s: rejected as expected", source)
	}
}

func TestNowInterval(t *testing.T) {
	p, err := ottllog.NewParser(ottlfuncs.StandardFuncs[*ottllog.TransformContext](), component.TelemetrySettings{Logger: zap.NewNop()}, ottllog.EnablePathContextNames())
	if err != nil {
		t.Fatal(err)
	}
	stmt, err := p.ParseStatement("set(log.body,UnixMilli(Now()))")
	if err != nil {
		t.Fatal(err)
	}
	rl := plog.NewResourceLogs()
	sl := rl.ScopeLogs().AppendEmpty()
	log := sl.LogRecords().AppendEmpty()
	start := time.Now().UnixMilli()
	_, hit, err := stmt.Execute(context.Background(), ottllog.NewTransformContext(rl, sl, log))
	if err != nil || !hit || log.Body().Int() < start || log.Body().Int() > time.Now().UnixMilli() {
		t.Fatalf("Now outside interval: %v %v", log.Body().AsRaw(), err)
	}
}

func TestUUIDs(t *testing.T) {
	p, err := ottllog.NewParser(ottlfuncs.StandardFuncs[*ottllog.TransformContext](), component.TelemetrySettings{Logger: zap.NewNop()}, ottllog.EnablePathContextNames())
	if err != nil {
		t.Fatal(err)
	}
	for name, v := range map[string]string{"UUID": "4", "UUIDv7": "7"} {
		stmt, err := p.ParseStatement("set(log.body," + name + "())")
		if err != nil {
			t.Fatal(err)
		}
		rl := plog.NewResourceLogs()
		sl := rl.ScopeLogs().AppendEmpty()
		log := sl.LogRecords().AppendEmpty()
		start := time.Now().UnixMilli()
		_, hit, err := stmt.Execute(context.Background(), ottllog.NewTransformContext(rl, sl, log))
		end := time.Now().UnixMilli()
		id := log.Body().Str()
		if err != nil || !hit || !regexp.MustCompile("^[0-9a-f]{8}-[0-9a-f]{4}-"+v+"[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$").MatchString(id) {
			t.Fatal(name, id, err)
		}
		if v == "7" {
			ms, err := strconv.ParseInt(id[:8]+id[9:13], 16, 64)
			if err != nil || ms < start || ms > end {
				t.Fatal(id)
			}
		}
	}
}

func TestDefaultGates(t *testing.T) {
	want := map[string]bool{"ottl.functions.enableLambda": false, "pkg.ottl.enableDynamicMapKeys": false, "pkg.ottl.functions.enableDynamicSliceArguments": true, "pkg.ottl.functions.enableExperimental": false, "pkg.ottl.otelcol.enableResourcePaths": false}
	got := map[string]bool{}
	featuregate.GlobalRegistry().VisitAll(func(g *featuregate.Gate) {
		if strings.HasPrefix(g.ID(), "ottl.") || strings.HasPrefix(g.ID(), "pkg.ottl.") {
			got[g.ID()] = g.IsEnabled()
		}
	})
	if !maps.Equal(got, want) {
		t.Fatal(got)
	}
}
