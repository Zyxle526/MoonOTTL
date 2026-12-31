# Run from the MoonOTTL root with PowerShell 7. No registry upload.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = (Get-Location).Path
$version = [regex]::Match((Get-Content -Raw moon.mod), '(?m)^version = "([^"]+)"').Groups[1].Value
if (!$version) { throw 'Missing version' }
moon package
if ($LASTEXITCODE) { throw 'package failed' }
$archive = Join-Path $root "_build/publish/Zyxle526-MoonOTTL-$version.zip"
$temp = Join-Path ([IO.Path]::GetTempPath()) ("moonottl-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $temp | Out-Null
Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $temp 'lib')
Push-Location $temp
try {
  $files = Get-ChildItem lib -File -Recurse
  if ($files.Name -match '(?i)plan\.md|申报|计划|proposal|\.env$|\.pem$') { throw 'Unexpected private file' }
  foreach ($file in 'LICENSE','README.mbt.md','moon.mod','moon.pkg','api.mbt','batch.mbt','THIRD_PARTY_NOTICES.md','NOTICE-GROK.txt') {
    if (!(Test-Path "lib/$file")) { throw "Missing $file" }
  }
  Write-Output "Package files $($files.Count)"
  New-Item -ItemType Directory -Path demo | Out-Null
  @"
name = "local/ottl_demo"
version = "0.1.0"
import { "Zyxle526/MoonOTTL@$version", }
"@ | Set-Content -Encoding utf8NoBOM demo/moon.mod
  @"
import { "Zyxle526/MoonOTTL" @ottl, }
pkgtype(kind: "executable")
"@ | Set-Content -Encoding utf8NoBOM demo/moon.pkg
  @"
fn main {
  let input = @ottl.LogContext::new("slow", attrs={"authorization": Text("demo")}, resource={"service.name": Text("checkout")})
  let p = @ottl.compile([
    "delete_key(log.attributes, \"authorization\")",
    "set(log.attributes[\"service\"], resource.attributes[\"service.name\"])",
    "set(log.severity_text, \"WARN\") where log.body == \"slow\"",
  ]).unwrap()
  let result = p.run_batch([input]).rows[0].result.unwrap()
  guard result.log.attrs.get("service") is Some(Text(service)) else { abort("service") }
  let removed = !result.log.attrs.contains("authorization")
  println("service=\{service} removed=\{removed} severity=\{result.log.severity}")
  let next = @ottl.compile(["set(log.severity_text, \"INFO\")"]).unwrap()
  let diff = p.first_difference(next,[input]).unwrap()
  println("first difference record=\{diff.record} rule=\{diff.rule}")
}
"@ | Set-Content -Encoding utf8NoBOM demo/main.mbt
  moon work init lib demo
  if ($LASTEXITCODE) { throw 'workspace failed' }
  Set-Location demo
  foreach ($target in 'wasm-gc','native') {
    $actual = moon run . --target $target
    if ($LASTEXITCODE -or ($actual -join '|') -ne 'service=checkout removed=true severity=WARN|first difference record=1 rule=1') {
      throw "External consumer failed on $target ($actual)"
    }
    Write-Output $target
    Write-Output $actual
  }
} finally {
  Pop-Location
  Write-Output "Consumer workspace $temp"
}
