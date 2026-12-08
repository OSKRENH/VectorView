$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
rustup default stable-x86_64-pc-windows-msvc
if ($LASTEXITCODE) {throw 'Rust setup failed'}
$env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_RUSTFLAGS = '-C target-feature=+crt-static'
$headers = @{'User-Agent'='VectorView-CI'; 'Accept'='application/vnd.github+json'}
if ($env:GITHUB_TOKEN) {$headers['Authorization'] = "Bearer $env:GITHUB_TOKEN"}
$release = Invoke-RestMethod 'https://api.github.com/repos/ArtifexSoftware/ghostpdl-downloads/releases/latest' -Headers $headers -MaximumRetryCount 3 -RetryIntervalSec 5
$asset = $release.assets | Where-Object { $_.name -match '^gs\d+w64\.exe$' } | Select-Object -First 1
if (!$asset) {throw 'Windows Ghostscript asset missing'}
Invoke-WebRequest $asset.browser_download_url -OutFile gs.exe
$seven = "$env:ProgramFiles\7-Zip\7z.exe"
& $seven x -y '-ogs-extracted' gs.exe
if ($LASTEXITCODE) {throw 'Ghostscript extract failed'}
$gs = Get-ChildItem gs-extracted -Recurse -Filter gswin64c.exe | Select-Object -First 1
if (!$gs) {throw 'Ghostscript missing'}
$root = if ($gs.Directory.Name -eq 'bin') { $gs.Directory.Parent.FullName } else { throw 'Unexpected layout' }
New-Item -ItemType Directory -Force dist/VectorView/ghostscript | Out-Null
# Record original distribution size and copy only runtime assets.
Get-ChildItem $root -Force | ForEach-Object {
  $bytes = if ($_.PSIsContainer) { (Get-ChildItem $_.FullName -Recurse -File | Measure-Object Length -Sum).Sum } else { $_.Length }
  Write-Host ("Ghostscript input {0}: {1:N2} MiB" -f $_.Name, ($bytes / 1MB))
}
$dest = 'dist/VectorView/ghostscript'
New-Item -ItemType Directory -Force "$dest/bin" | Out-Null
Get-ChildItem "$root/bin" -File | Where-Object { $_.Name -eq 'gswin64c.exe' -or $_.Extension -eq '.dll' } | Copy-Item -Destination "$dest/bin" -Force
foreach ($name in @('Resource','lib','fonts','iccprofiles')) {
  $path = Join-Path $root $name
  if (Test-Path $path) { Copy-Item $path -Destination $dest -Recurse -Force }
}
Get-ChildItem $root -File | Where-Object { $_.Name -match '^(LICENSE|COPYING|NOTICE|README|CREDITS|COPYRIGHT|AGPL|LICENSES)' } | Copy-Item -Destination $dest -Force
# Some Ghostscript installers place the license in doc rather than the root.
if (Test-Path "$root/doc") {
  Get-ChildItem "$root/doc" -Recurse -File | Where-Object { $_.Name -match '^(LICENSE|COPYING|NOTICE|CREDITS|COPYRIGHT|AGPL)' } | ForEach-Object { Copy-Item $_.FullName -Destination $dest -Force }
}

$env:VECTORVIEW_TEST_GS = (Resolve-Path dist/VectorView/ghostscript/bin/gswin64c.exe).Path
& $env:VECTORVIEW_TEST_GS --version
if ($LASTEXITCODE) {throw 'Ghostscript failed'}
cargo test --release --target x86_64-pc-windows-msvc
if ($LASTEXITCODE) {throw 'Tests failed'}
cargo build --release --target x86_64-pc-windows-msvc
if ($LASTEXITCODE) {throw 'Build failed'}
Copy-Item target/x86_64-pc-windows-msvc/release/vectorview.exe dist/VectorView/VectorView.exe
New-Item -ItemType Directory -Force dist/VectorView/source | Out-Null
Copy-Item Cargo.toml,Cargo.lock,src,build.ps1,README.txt -Destination dist/VectorView/source -Recurse -Force
Copy-Item README.txt dist/VectorView/
"Ghostscript source: $($release.html_url)" | Set-Content dist/VectorView/Ghostscript-source.txt

Write-Host '=== Portable distribution size ==='
Get-ChildItem dist/VectorView -Force | ForEach-Object {
  $bytes = if ($_.PSIsContainer) { (Get-ChildItem $_.FullName -Recurse -File | Measure-Object Length -Sum).Sum } else { $_.Length }
  Write-Host ("Package {0}: {1:N2} MiB" -f $_.Name, ($bytes / 1MB))
}
Push-Location dist
try {
  & $seven a -t7z -mx=9 -m0=lzma2 -ms=on VectorView-0.2-Compact.7z VectorView
  if ($LASTEXITCODE) {throw 'Compact archive failed'}
  & $seven t VectorView-0.2-Compact.7z
  if ($LASTEXITCODE) {throw 'Compact archive verification failed'}
} finally { Pop-Location }
