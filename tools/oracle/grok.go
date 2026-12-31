package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"github.com/elastic/go-grok/patterns"
	"maps"
	"os"
)

func catalog(check bool) {
	all := maps.Clone(patterns.Default)
	for _, group := range []map[string]string{patterns.AWS, patterns.Bind9, patterns.Bro, patterns.Exim, patterns.HAProxy, patterns.Httpd, patterns.Firewalls, patterns.Java, patterns.Junos, patterns.Maven, patterns.MCollective, patterns.MongoDB, patterns.PostgreSQL, patterns.Rails, patterns.Redis, patterns.Ruby, patterns.Squid, patterns.Syslog} {
		maps.Copy(all, group)
	}
	var buf bytes.Buffer
	fmt.Fprintln(&buf, "// Generated from elastic/go-grok v0.3.1 (Apache-2.0). See NOTICE-GROK.txt.\n\n///|\nlet grok_json : String =")
	b, err := json.MarshalIndent(all, "", "  ")
	must(err)
	for _, line := range bytes.Split(b, []byte("\n")) {
		fmt.Fprintf(&buf, "  #|%s\n", line)
	}
	const path = "../../internal/syntax/grok_data.mbt"
	if check {
		prev, err := os.ReadFile(path)
		must(err)
		if !bytes.Equal(bytes.ReplaceAll(prev, []byte("\r\n"), []byte("\n")), buf.Bytes()) {
			panic("grok catalog drift")
		}
	} else {
		must(os.WriteFile(path, buf.Bytes(), 0644))
	}
	fmt.Printf("Grok catalog: %d patterns\n", len(all))
}
