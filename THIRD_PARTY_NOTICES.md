# Third-party sources

The log language and test oracle follow [OpenTelemetry Collector Contrib v0.167.0](https://github.com/open-telemetry/opentelemetry-collector-contrib/tree/v0.167.0/pkg/ottl) (Apache-2.0, The OpenTelemetry Authors). The Go adapter uses pkg/ottl v1.6.0 for testing only. The generated snapshots use synthetic inputs.

The pattern table in internal/syntax/grok_data.mbt is generated from [elastic/go-grok v0.3.1](https://github.com/elastic/go-grok/tree/v0.3.1/patterns) (Apache-2.0). See [its notice](NOTICE-GROK.txt). The browser and OS tables are extracted from the UA data credited below.

## Direct MoonBit dependencies

|Package|Use|License|
|---|---|---|
|[chrono_tz-mbt 0.1.9](https://github.com/walkzzz/chrono_tz-mbt)|Calendar and time zones|Apache-2.0|
|[unicode-data 0.9.0](https://github.com/moonbit-community/tonyfettes-unicode)|Case conversion|Apache-2.0|
|[moonbit-regexp 0.1.1](https://github.com/jiujitong/moonbit-regexp)|Regular expressions|MIT|
|[xpath-evaluator 0.1.0](https://github.com/cravan371/xpath-evaluator)|XPath|MIT|
|[xml 0.6.1](https://github.com/moonbit-community/xml-mbt)|XML dependency of XPath|Apache-2.0|
|[mooncrypt 0.9.1](https://github.com/moonbitstack/mooncrypt)|FNV, Murmur3 and XXH3|Apache-2.0|

## Case conversion adapted from iancoleman/strcase v0.3.0

https://github.com/iancoleman/strcase/tree/v0.3.0

The MIT License (MIT)

Copyright (c) 2015 Ian Coleman
Copyright (c) 2018 Ma_124, <github.com/Ma124>

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, Subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or Substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

# User-agent and OS pattern data extracted from uap-go db9adb27a0b8

https://github.com/ua-parser/uap-go/tree/db9adb27a0b8

Apache License, Version 2.0
===========================

Copyright 2009 Google Inc.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
The MIT License (MIT)
Copyright (c) 2013 Yihuan Zhou

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
