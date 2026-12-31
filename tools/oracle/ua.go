package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"github.com/ua-parser/uap-go/uaparser"
	"gopkg.in/yaml.v3"
	"os"
)

func uaData(check bool) {
	var def uaparser.RegexDefinitions
	must(yaml.Unmarshal(uaparser.DefinitionYaml, &def))
	var buf bytes.Buffer
	fmt.Fprintln(&buf, "// Generated from uap-go db9adb27a0b8. See THIRD_PARTY_NOTICES.md.\n\n///|\nlet ua_json : String =")
	var rows [][]string
	for _, r := range def.UA {
		rows = append(rows, []string{"ua", r.Expr, r.Flags, r.FamilyReplacement, r.V1Replacement, r.V2Replacement, r.V3Replacement})
	}
	for _, r := range def.OS {
		rows = append(rows, []string{"os", r.Expr, r.Flags, r.OSReplacement, r.V1Replacement, r.V2Replacement, r.V3Replacement, r.V4Replacement})
	}
	for _, row := range rows {
		for i := 3; i < len(row); i++ {
			if row[i] == "" {
				row[i] = fmt.Sprintf("$%d", i-2)
			}
		}
		b, err := json.Marshal(row)
		must(err)
		fmt.Fprintf(&buf, "  #|%s\n", b)
	}
	const path = "../../internal/runtime/ua_data.mbt"
	if check {
		b, err := os.ReadFile(path)
		must(err)
		if !bytes.Equal(bytes.ReplaceAll(b, []byte("\r\n"), []byte("\n")), buf.Bytes()) {
			panic("user agent catalog drift")
		}
	} else {
		must(os.WriteFile(path, buf.Bytes(), 0644))
	}
	fmt.Printf("UA catalog: %d browser and %d OS patterns\n", len(def.UA), len(def.OS))
}
