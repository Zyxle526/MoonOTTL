package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/contexts/ottllog"
	"github.com/open-telemetry/opentelemetry-collector-contrib/pkg/ottl/ottlfuncs"
	"go.opentelemetry.io/collector/component"
	"go.opentelemetry.io/collector/pdata/plog"
	"go.uber.org/zap"
	"os"
)

type boundary struct {
	ID        string
	Condition string
	Matched   *bool
	Rules     []string
	Stage     string
	Rule      int
}

func verifyBoundary(f boundary) error {
	p, err := ottllog.NewParser(ottlfuncs.StandardFuncs[*ottllog.TransformContext](), component.TelemetrySettings{Logger: zap.NewNop()}, ottllog.EnablePathContextNames())
	if err != nil {
		return err
	}
	rl := plog.NewResourceLogs()
	sl := rl.ScopeLogs().AppendEmpty()
	log := sl.LogRecords().AppendEmpty()
	log.Body().SetStr("abc")
	ctx := ottllog.NewTransformContext(rl, sl, log)
	if f.Condition != "" {
		c, err := p.ParseCondition(f.Condition)
		if err != nil {
			return err
		}
		hit, err := c.Eval(context.Background(), ctx)
		if err != nil || f.Matched == nil || hit != *f.Matched {
			return fmt.Errorf("%s: hit=%v err=%v", f.ID, hit, err)
		}
		return nil
	}
	check := func(stage string, i int) error {
		if f.Stage != stage || f.Rule != i+1 {
			return fmt.Errorf("%s: got %s at rule %d", f.ID, stage, i+1)
		}
		return nil
	}
	// Bind the entire program before allowing any side effects.
	for i, src := range f.Rules {
		if _, err := p.ParseStatement(src); err != nil {
			return check("compile", i)
		}
	}
	stmts, err := p.ParseStatements(f.Rules)
	if err != nil {
		return err
	}
	for i, s := range stmts {
		if _, hit, err := s.Execute(context.Background(), ctx); err != nil {
			if hit {
				return check("editor", i)
			}
			return check("condition", i)
		}
	}
	return fmt.Errorf("%s: expected failure", f.ID)
}

func boundaries(buf *bytes.Buffer, seen map[string]bool) {
	file, err := os.Open("../../testdata/ottl/boundaries.jsonl")
	must(err)
	defer file.Close()
	rows := bufio.NewScanner(file)
	fmt.Fprintln(buf, "\n///|\nlet boundary_cases : String =")
	for rows.Scan() {
		var f boundary
		must(json.Unmarshal(rows.Bytes(), &f))
		if f.ID == "" || seen[f.ID] {
			panic("invalid boundary ID")
		}
		seen[f.ID] = true
		must(verifyBoundary(f))
		fmt.Fprintf(buf, "  #|%s\n", rows.Bytes())
	}
	must(rows.Err())
}
