[CmdletBinding()]
param(
    [ValidateSet("session-bench","cuda-check","prefill-check","generation-compare","attention-check","ffn-check","test-suite","build","test")]
    [string]$Task = "session-bench",
    [string]$Root = "D:\WWW\DAIC",
    [string]$Model = "D:\Models\Qwen3-4B-Q4_K_M.gguf",
    [string]$Prompt = "Explique o que é Rust.",
    [ValidateRange(1,64)][int]$Tokens = 16,
    [ValidateRange(1,65536)][int]$VramMiB = 3072,
    [ValidateRange(-1,10000)][int]$Layer = -1,
    [ValidateRange(1,8)][int]$Batch = 1,
    [switch]$AllLayers,
    [switch]$Cpu,
    [switch]$Compare,
    [switch]$Resident,
    [switch]$LocalOnly
)
$ErrorActionPreference = "Stop"
$null = Get-Command cargo -ErrorAction Stop
$current = Join-Path $Root "current"
$manifest = Join-Path $current "daic-runtime\Cargo.toml"
$manifestText = [IO.File]::ReadAllText($manifest)
$versionMatch = [regex]::Match($manifestText, '(?m)^version\s*=\s*"([0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?)"')
if (!$versionMatch.Success) { throw "Runtime version not found." }
$version = $versionMatch.Groups[1].Value
if ($Cpu -and $Task -in @("cuda-check","generation-compare","attention-check","ffn-check")) { throw "This task requires CUDA." }
if (($Compare -or $Resident) -and ($Task -ne "test-suite" -or $Cpu)) {
    throw "-Compare and -Resident require CUDA test-suite."
}
if ($AllLayers -and $Task -ne "attention-check") { throw "-AllLayers requires attention-check." }
if ($Layer -ge 0 -and $Task -notin @("attention-check","ffn-check")) { throw "-Layer requires a component check." }
if ($AllLayers -and $Layer -ge 0) { throw "Use -AllLayers or -Layer." }
if ($Batch -ne 1 -and ($Task -notin @("attention-check","ffn-check") -or ($Layer -lt 0 -and !$AllLayers))) { throw "Specify a layer for batch checks." }
$started = [DateTimeOffset]::Now
$id = $started.UtcDateTime.ToString("yyyyMMddTHHmmssfffZ") + "-" + [guid]::NewGuid().ToString("N").Substring(0,8)
$runDir = Join-Path (Join-Path $Root "reports\runs") $id
New-Item -ItemType Directory -Path $runDir -Force | Out-Null
$utf8 = [Text.UTF8Encoding]::new($false)
$lockHash = (Get-FileHash -LiteralPath (Join-Path $current "Cargo.lock") -Algorithm SHA256).Hash
$revision = "unavailable"
$dirty = "unknown"
if ((Test-Path -LiteralPath (Join-Path $current ".git")) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $revisionResult = & git -C $current rev-parse --verify HEAD 2>$null
    if ($LASTEXITCODE -eq 0) {
        $revision = $revisionResult.Trim()
        $changes = @(& git -C $current status --porcelain)
        if ($LASTEXITCODE -eq 0) { $dirty = if ($changes.Count) { "yes" } else { "no" } }
    }
}
$tokenizer = ".\assets\qwen3\tokenizer.json"
$ptx = ".\cuda\matvec-sm86.ptx"
$backend = if ($Cpu) { "cpu" } else { $ptx }
$exe = Join-Path $current "target\release\daic-runtime.exe"
switch ($Task) {
    "build" { $program = "cargo"; $nativeArgs = @("build","--release","--workspace","--locked") }
    "test" { $program = "cargo"; $nativeArgs = @("test","--workspace","--locked") }
    "session-bench" { $program = $exe; $nativeArgs = @($Task,$Model,$tokenizer,$backend,$Prompt,"$Tokens","$VramMiB") }
    "cuda-check" { $program = $exe; $nativeArgs = @($Task,$Model,$ptx,"$VramMiB") }
    "prefill-check" { $program = $exe; $nativeArgs = @($Task,$Model,$tokenizer,$backend,$Prompt,"$VramMiB") }
    "generation-compare" { $program = $exe; $nativeArgs = @($Task,$Model,$tokenizer,$ptx,$Prompt,"$Tokens","$VramMiB") }
    "attention-check" {
        $program = $exe
        $nativeArgs = @($Task,$Model,$ptx,"$VramMiB")
        if ($AllLayers) { $nativeArgs += @("all","$Batch") }
        elseif ($Layer -ge 0) { $nativeArgs += @("$Layer","$Batch") }
    }
    "ffn-check" {
        $program = $exe
        $nativeArgs = @($Task,$Model,$ptx,"$VramMiB")
        if ($Layer -ge 0) { $nativeArgs += @("$Layer","$Batch") }
    }
    "test-suite" {
        $program = $exe
        $nativeArgs = @($Task,$Model,$tokenizer,$backend,"--tokens","$Tokens","--vram","$VramMiB","--report",(Join-Path $runDir "suite.md"))
        if ($Compare) { $nativeArgs += "--compare" }
        if ($Resident) { $nativeArgs += "--resident" }
    }
}
$lines = New-Object 'System.Collections.Generic.List[string]'
$phase = "run"
$previousEncoding = [Console]::OutputEncoding
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$exitCode = 1
Push-Location $current
try {
    $ErrorActionPreference = "Continue"
    $ready = $true
    if ($Task -notin @("build","test")) {
        $buildLines = New-Object 'System.Collections.Generic.List[string]'
        & cargo build --release --workspace --locked 2>&1 | ForEach-Object {
            $line = $_.ToString()
            $buildLines.Add($line)
            Write-Host $line
        }
        $buildCode = $LASTEXITCODE
        [IO.File]::WriteAllText((Join-Path $runDir "build.txt"),($buildLines -join [Environment]::NewLine),$utf8)
        if ($buildCode -ne 0) {
            $ready = $false
            $phase = "build_failed"
            $exitCode = $buildCode
            foreach ($line in $buildLines) { $lines.Add($line) }
        }
    }
    if ($ready) {
        & $program @nativeArgs 2>&1 | ForEach-Object {
            $line = $_.ToString()
            $lines.Add($line)
            Write-Host $line
        }
        $exitCode = $LASTEXITCODE
        if ($null -eq $exitCode) { $exitCode = 1 }
    }
} finally {
    Pop-Location
    [Console]::OutputEncoding = $previousEncoding
    $ErrorActionPreference = "Stop"
}
$ended = [DateTimeOffset]::Now
$raw = $lines -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "raw.txt"),$raw,$utf8)
$metadata = [ordered]@{
    id=$id; task=$Task; runtime_version=$version
    started=$started.ToString("o"); ended=$ended.ToString("o")
    exit_code=$exitCode; phase=$phase; git_revision=$revision; git_dirty=$dirty
    cargo_lock_sha256=$lockHash; program=$program; arguments=$nativeArgs
    elapsed_seconds=[math]::Round(($ended - $started).TotalSeconds,3)
}
[IO.File]::WriteAllText((Join-Path $runDir "metadata.json"),(ConvertTo-Json -InputObject $metadata -Depth 5),$utf8)

# Only strictly matched numeric metrics are included in the public report.
$metrics = New-Object 'System.Collections.Generic.List[string]'
$patterns = @(
    '^Passo \d+ \| L2 [0-9.]+ \| top1 \d+ / \d+
    '^CUDA ativo: \d+ camadas, \d+ MiB de pesos$',
    '^Prepara\u00e7\u00e3o: [0-9.]+ s$',
    '^Execu\u00e7\u00e3o \d+: entrada \d+ \| reutilizados \d+ \| gerados \d+ \| total [0-9.]+ s$',
    '^Prefill: [0-9.]+ s \| gera\u00e7\u00e3o: [0-9.]+ s$',
    '^Primeiro token: [0-9.]+ s$',
    '^Velocidade ap\u00f3s primeiro token: [0-9.]+ tokens/s$',
    '^CUDA: \d+ uploads de entrada, \d+ reutiliza\u00e7\u00f5es$',
    '^Tokens: \d+ \| serial: [0-9.]+ s \| lote 8: [0-9.]+ s \| erro L2 relativo: [0-9.]+$',
    '^Erro relativo L2 na (proje\u00e7\u00e3o Q|sa\u00edda): [0-9.]+$',
    '^Prefill convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode tokens/s convencional [0-9.]+ \| residente [0-9.]+$',
    '^Top1 iguais: \d+/\d+ \| maior L2: [0-9.]+$'
)
$passed = 0
$failed = 0
$ignored = 0
$testSummaries = 0
foreach ($line in $lines) {
    foreach ($pattern in $patterns) {
        if ($line -match $pattern) { $metrics.Add($line); break }
    }
    if ($line -match '^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;') {
        $passed += [int]$Matches[1]
        $failed += [int]$Matches[2]
        $ignored += [int]$Matches[3]
        $testSummaries++
    }
    if ($line -match 'erros (\d+) \| reprova\u00e7\u00f5es num\u00e9ricas (\d+)$') {
        $metrics.Add("suite_errors=" + $Matches[1] + " numerical_failures=" + $Matches[2])
    }
    if ($line -match 'Finished .+ in ([0-9.]+)s') { $metrics.Add("cargo_finished_seconds=" + $Matches[1]) }
}
if ($testSummaries) { $metrics.Add("tests_passed=$passed failed=$failed ignored=$ignored") }
$suiteFile = Join-Path $runDir "suite.md"
if ($Task -eq "test-suite" -and (Test-Path -LiteralPath $suiteFile -PathType Leaf)) {
    $caseNumber = 0
    foreach ($line in [IO.File]::ReadAllLines($suiteFile)) {
        if ($line -match '^Entrada \d+ tokens; sa\u00edda \d+; limite atingido (?:true|false); prefill [0-9.]+ s; gera\u00e7\u00e3o [0-9.]+ s; [0-9.]+ tokens/s; total [0-9.]+ s\.$') {
            $caseNumber++
            $metrics.Add("case_" + $caseNumber + ": " + $line)
        }
    }
}

$promptHash = "not_applicable"
if ($Task -in @("session-bench","prefill-check","generation-compare")) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $promptHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Prompt)))).Replace("-","")
    } finally { $sha.Dispose() }
}
$modelName = [IO.Path]::GetFileName($Model)
if ($modelName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,120}\.gguf$') { $modelName = "redacted" }
if ($Task -in @("build","test")) { $modelName = "not_applicable" }
$binaryHash = "unavailable"
if ($phase -eq "run" -and $Task -notin @("build","test") -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
    $binaryHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
}
$public = @(
    "DAIC run", "schema=1", "collector_version=1.1.0", "runtime_binary_sha256=$binaryHash", "id=$id", "task=$Task", "runtime_version=$version",
    "started=$($started.ToString('o'))", "ended=$($ended.ToString('o'))",
    "exit_code=$exitCode", "phase=$phase", "git_revision=$revision", "git_dirty=$dirty",
    "model_file=$modelName", "prompt_sha256=$promptHash",
    "cargo_lock_sha256=$lockHash", "elapsed_seconds=$($metadata.elapsed_seconds)",
    "backend=$(if ($Task -in @('build','test')) { 'cargo' } elseif ($Cpu) { 'cpu' } else { 'cuda_requested' })",
    "requested_tokens=$Tokens",
    "requested_layer=$Layer", "requested_batch=$Batch", "all_layers=$AllLayers",
    "", "Metrics:"
) + @($metrics)
$publicText = $public -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "public.txt"),$publicText,$utf8)
Write-Host "Local report: $runDir"
if (!$LocalOnly) {
    $checkout = Join-Path $Root "setup\reports-github"
    $url = "https://github.com/iwerry/daic-lab-reports.git"
    if (!(Get-Command git -ErrorAction SilentlyContinue)) { throw "Git is required. Local report preserved." }
    if (!(Test-Path -LiteralPath $checkout)) {
        & git clone $url $checkout
        if ($LASTEXITCODE -ne 0) { throw "Git clone failed. Local report preserved." }
    }
    function Invoke-ReportGit {
        param([string[]]$Arguments)
        $ErrorActionPreference = "Continue"
        & git -C $checkout @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]). Local report preserved." }
    }
    $origin = (Invoke-ReportGit -Arguments @("remote","get-url","origin")).Trim()
    if ($origin -notmatch '^https://github\.com/iwerry/daic-lab-reports(?:\.git)?/?$') { throw "Unexpected report repository." }
    $branch = (Invoke-ReportGit -Arguments @("branch","--show-current")).Trim()
    if ($branch -ne "main") { throw "Report checkout must use main." }
    $status = @(Invoke-ReportGit -Arguments @("status","--porcelain"))
    if ($status.Count) { throw "Report checkout has pending changes. Local report preserved." }
    Invoke-ReportGit -Arguments @("pull","--ff-only","origin","main")
    $ahead = (Invoke-ReportGit -Arguments @("rev-list","--count","origin/main..HEAD")).Trim()
    if ([int]$ahead -ne 0) { throw "Unpushed commits exist. Review the report checkout." }
    $runs = Join-Path $checkout "docs\runs"
    New-Item -ItemType Directory -Path $runs -Force | Out-Null
    $dest = Join-Path $runs "$id.txt"
    if (Test-Path -LiteralPath $dest) { throw "Report ID already exists." }
    [IO.File]::WriteAllText($dest,$publicText,$utf8)
    $indexPath = Join-Path $runs "index.json"
    $existing = @()
    if (Test-Path -LiteralPath $indexPath) {
        $existing = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $entry = [pscustomobject]@{id=$id; file="$id.txt"; task=$Task; version=$version; started=$started.ToString("o"); exit_code=$exitCode}
    $entries = @($entry) + @($existing)
    [IO.File]::WriteAllText($indexPath,(ConvertTo-Json -InputObject $entries -Depth 5),$utf8)
    Invoke-ReportGit -Arguments @("add","--","docs/runs/$id.txt","docs/runs/index.json")
    Invoke-ReportGit -Arguments @("commit","-m","DAIC $Task $version $id")
    Invoke-ReportGit -Arguments @("push","origin","HEAD:main")
    Write-Host "Published: https://iwerry.github.io/daic-lab-reports/runs/$id.txt"
}
exit $exitCode
,
    '^Chamadas residentes: aten\u00e7\u00e3o \d+ \| FFN \d+
    '^CUDA ativo: \d+ camadas, \d+ MiB de pesos$',
    '^Prepara\u00e7\u00e3o: [0-9.]+ s$',
    '^Execu\u00e7\u00e3o \d+: entrada \d+ \| reutilizados \d+ \| gerados \d+ \| total [0-9.]+ s$',
    '^Prefill: [0-9.]+ s \| gera\u00e7\u00e3o: [0-9.]+ s$',
    '^Primeiro token: [0-9.]+ s$',
    '^Velocidade ap\u00f3s primeiro token: [0-9.]+ tokens/s$',
    '^CUDA: \d+ uploads de entrada, \d+ reutiliza\u00e7\u00f5es$',
    '^Tokens: \d+ \| serial: [0-9.]+ s \| lote 8: [0-9.]+ s \| erro L2 relativo: [0-9.]+$',
    '^Erro relativo L2 na (proje\u00e7\u00e3o Q|sa\u00edda): [0-9.]+$',
    '^Prefill convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode tokens/s convencional [0-9.]+ \| residente [0-9.]+$',
    '^Top1 iguais: \d+/\d+ \| maior L2: [0-9.]+$'
)
$passed = 0
$failed = 0
$ignored = 0
$testSummaries = 0
foreach ($line in $lines) {
    foreach ($pattern in $patterns) {
        if ($line -match $pattern) { $metrics.Add($line); break }
    }
    if ($line -match '^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;') {
        $passed += [int]$Matches[1]
        $failed += [int]$Matches[2]
        $ignored += [int]$Matches[3]
        $testSummaries++
    }
    if ($line -match 'erros (\d+) \| reprova\u00e7\u00f5es num\u00e9ricas (\d+)$') {
        $metrics.Add("suite_errors=" + $Matches[1] + " numerical_failures=" + $Matches[2])
    }
    if ($line -match 'Finished .+ in ([0-9.]+)s') { $metrics.Add("cargo_finished_seconds=" + $Matches[1]) }
}
if ($testSummaries) { $metrics.Add("tests_passed=$passed failed=$failed ignored=$ignored") }
$suiteFile = Join-Path $runDir "suite.md"
if ($Task -eq "test-suite" -and (Test-Path -LiteralPath $suiteFile -PathType Leaf)) {
    $caseNumber = 0
    foreach ($line in [IO.File]::ReadAllLines($suiteFile)) {
        if ($line -match '^Entrada \d+ tokens; sa\u00edda \d+; limite atingido (?:true|false); prefill [0-9.]+ s; gera\u00e7\u00e3o [0-9.]+ s; [0-9.]+ tokens/s; total [0-9.]+ s\.$') {
            $caseNumber++
            $metrics.Add("case_" + $caseNumber + ": " + $line)
        }
    }
}

$promptHash = "not_applicable"
if ($Task -in @("session-bench","prefill-check","generation-compare")) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $promptHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Prompt)))).Replace("-","")
    } finally { $sha.Dispose() }
}
$modelName = [IO.Path]::GetFileName($Model)
if ($modelName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,120}\.gguf$') { $modelName = "redacted" }
if ($Task -in @("build","test")) { $modelName = "not_applicable" }
$binaryHash = "unavailable"
if ($phase -eq "run" -and $Task -notin @("build","test") -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
    $binaryHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
}
$public = @(
    "DAIC run", "schema=1", "collector_version=1.0.0", "runtime_binary_sha256=$binaryHash", "id=$id", "task=$Task", "runtime_version=$version",
    "started=$($started.ToString('o'))", "ended=$($ended.ToString('o'))",
    "exit_code=$exitCode", "phase=$phase", "git_revision=$revision", "git_dirty=$dirty",
    "model_file=$modelName", "prompt_sha256=$promptHash",
    "cargo_lock_sha256=$lockHash", "elapsed_seconds=$($metadata.elapsed_seconds)",
    "backend=$(if ($Task -in @('build','test')) { 'cargo' } elseif ($Cpu) { 'cpu' } else { 'cuda_requested' })",
    "requested_tokens=$Tokens", "requested_vram_mib=$VramMiB",
    "", "Metrics:"
) + @($metrics)
$publicText = $public -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "public.txt"),$publicText,$utf8)
Write-Host "Local report: $runDir"
if (!$LocalOnly) {
    $checkout = Join-Path $Root "setup\reports-github"
    $url = "https://github.com/iwerry/daic-lab-reports.git"
    if (!(Get-Command git -ErrorAction SilentlyContinue)) { throw "Git is required. Local report preserved." }
    if (!(Test-Path -LiteralPath $checkout)) {
        & git clone $url $checkout
        if ($LASTEXITCODE -ne 0) { throw "Git clone failed. Local report preserved." }
    }
    function Invoke-ReportGit {
        param([string[]]$Arguments)
        $ErrorActionPreference = "Continue"
        & git -C $checkout @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]). Local report preserved." }
    }
    $origin = (Invoke-ReportGit -Arguments @("remote","get-url","origin")).Trim()
    if ($origin -notmatch '^https://github\.com/iwerry/daic-lab-reports(?:\.git)?/?$') { throw "Unexpected report repository." }
    $branch = (Invoke-ReportGit -Arguments @("branch","--show-current")).Trim()
    if ($branch -ne "main") { throw "Report checkout must use main." }
    $status = @(Invoke-ReportGit -Arguments @("status","--porcelain"))
    if ($status.Count) { throw "Report checkout has pending changes. Local report preserved." }
    Invoke-ReportGit -Arguments @("pull","--ff-only","origin","main")
    $ahead = (Invoke-ReportGit -Arguments @("rev-list","--count","origin/main..HEAD")).Trim()
    if ([int]$ahead -ne 0) { throw "Unpushed commits exist. Review the report checkout." }
    $runs = Join-Path $checkout "docs\runs"
    New-Item -ItemType Directory -Path $runs -Force | Out-Null
    $dest = Join-Path $runs "$id.txt"
    if (Test-Path -LiteralPath $dest) { throw "Report ID already exists." }
    [IO.File]::WriteAllText($dest,$publicText,$utf8)
    $indexPath = Join-Path $runs "index.json"
    $existing = @()
    if (Test-Path -LiteralPath $indexPath) {
        $existing = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $entry = [pscustomobject]@{id=$id; file="$id.txt"; task=$Task; version=$version; started=$started.ToString("o"); exit_code=$exitCode}
    $entries = @($entry) + @($existing)
    [IO.File]::WriteAllText($indexPath,(ConvertTo-Json -InputObject $entries -Depth 5),$utf8)
    Invoke-ReportGit -Arguments @("add","--","docs/runs/$id.txt","docs/runs/index.json")
    Invoke-ReportGit -Arguments @("commit","-m","DAIC $Task $version $id")
    Invoke-ReportGit -Arguments @("push","origin","HEAD:main")
    Write-Host "Published: https://iwerry.github.io/daic-lab-reports/runs/$id.txt"
}
exit $exitCode
,
    '^Aten\u00e7\u00e3o residente \| camada \d+ \| lote \d+ \| posi\u00e7\u00e3o \d+ \| erro L2 [0-9.]+
    '^CUDA ativo: \d+ camadas, \d+ MiB de pesos$',
    '^Prepara\u00e7\u00e3o: [0-9.]+ s$',
    '^Execu\u00e7\u00e3o \d+: entrada \d+ \| reutilizados \d+ \| gerados \d+ \| total [0-9.]+ s$',
    '^Prefill: [0-9.]+ s \| gera\u00e7\u00e3o: [0-9.]+ s$',
    '^Primeiro token: [0-9.]+ s$',
    '^Velocidade ap\u00f3s primeiro token: [0-9.]+ tokens/s$',
    '^CUDA: \d+ uploads de entrada, \d+ reutiliza\u00e7\u00f5es$',
    '^Tokens: \d+ \| serial: [0-9.]+ s \| lote 8: [0-9.]+ s \| erro L2 relativo: [0-9.]+$',
    '^Erro relativo L2 na (proje\u00e7\u00e3o Q|sa\u00edda): [0-9.]+$',
    '^Prefill convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode tokens/s convencional [0-9.]+ \| residente [0-9.]+$',
    '^Top1 iguais: \d+/\d+ \| maior L2: [0-9.]+$'
)
$passed = 0
$failed = 0
$ignored = 0
$testSummaries = 0
foreach ($line in $lines) {
    foreach ($pattern in $patterns) {
        if ($line -match $pattern) { $metrics.Add($line); break }
    }
    if ($line -match '^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;') {
        $passed += [int]$Matches[1]
        $failed += [int]$Matches[2]
        $ignored += [int]$Matches[3]
        $testSummaries++
    }
    if ($line -match 'erros (\d+) \| reprova\u00e7\u00f5es num\u00e9ricas (\d+)$') {
        $metrics.Add("suite_errors=" + $Matches[1] + " numerical_failures=" + $Matches[2])
    }
    if ($line -match 'Finished .+ in ([0-9.]+)s') { $metrics.Add("cargo_finished_seconds=" + $Matches[1]) }
}
if ($testSummaries) { $metrics.Add("tests_passed=$passed failed=$failed ignored=$ignored") }
$suiteFile = Join-Path $runDir "suite.md"
if ($Task -eq "test-suite" -and (Test-Path -LiteralPath $suiteFile -PathType Leaf)) {
    $caseNumber = 0
    foreach ($line in [IO.File]::ReadAllLines($suiteFile)) {
        if ($line -match '^Entrada \d+ tokens; sa\u00edda \d+; limite atingido (?:true|false); prefill [0-9.]+ s; gera\u00e7\u00e3o [0-9.]+ s; [0-9.]+ tokens/s; total [0-9.]+ s\.$') {
            $caseNumber++
            $metrics.Add("case_" + $caseNumber + ": " + $line)
        }
    }
}

$promptHash = "not_applicable"
if ($Task -in @("session-bench","prefill-check","generation-compare")) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $promptHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Prompt)))).Replace("-","")
    } finally { $sha.Dispose() }
}
$modelName = [IO.Path]::GetFileName($Model)
if ($modelName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,120}\.gguf$') { $modelName = "redacted" }
if ($Task -in @("build","test")) { $modelName = "not_applicable" }
$binaryHash = "unavailable"
if ($phase -eq "run" -and $Task -notin @("build","test") -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
    $binaryHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
}
$public = @(
    "DAIC run", "schema=1", "collector_version=1.0.0", "runtime_binary_sha256=$binaryHash", "id=$id", "task=$Task", "runtime_version=$version",
    "started=$($started.ToString('o'))", "ended=$($ended.ToString('o'))",
    "exit_code=$exitCode", "phase=$phase", "git_revision=$revision", "git_dirty=$dirty",
    "model_file=$modelName", "prompt_sha256=$promptHash",
    "cargo_lock_sha256=$lockHash", "elapsed_seconds=$($metadata.elapsed_seconds)",
    "backend=$(if ($Task -in @('build','test')) { 'cargo' } elseif ($Cpu) { 'cpu' } else { 'cuda_requested' })",
    "requested_tokens=$Tokens", "requested_vram_mib=$VramMiB",
    "", "Metrics:"
) + @($metrics)
$publicText = $public -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "public.txt"),$publicText,$utf8)
Write-Host "Local report: $runDir"
if (!$LocalOnly) {
    $checkout = Join-Path $Root "setup\reports-github"
    $url = "https://github.com/iwerry/daic-lab-reports.git"
    if (!(Get-Command git -ErrorAction SilentlyContinue)) { throw "Git is required. Local report preserved." }
    if (!(Test-Path -LiteralPath $checkout)) {
        & git clone $url $checkout
        if ($LASTEXITCODE -ne 0) { throw "Git clone failed. Local report preserved." }
    }
    function Invoke-ReportGit {
        param([string[]]$Arguments)
        $ErrorActionPreference = "Continue"
        & git -C $checkout @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]). Local report preserved." }
    }
    $origin = (Invoke-ReportGit -Arguments @("remote","get-url","origin")).Trim()
    if ($origin -notmatch '^https://github\.com/iwerry/daic-lab-reports(?:\.git)?/?$') { throw "Unexpected report repository." }
    $branch = (Invoke-ReportGit -Arguments @("branch","--show-current")).Trim()
    if ($branch -ne "main") { throw "Report checkout must use main." }
    $status = @(Invoke-ReportGit -Arguments @("status","--porcelain"))
    if ($status.Count) { throw "Report checkout has pending changes. Local report preserved." }
    Invoke-ReportGit -Arguments @("pull","--ff-only","origin","main")
    $ahead = (Invoke-ReportGit -Arguments @("rev-list","--count","origin/main..HEAD")).Trim()
    if ([int]$ahead -ne 0) { throw "Unpushed commits exist. Review the report checkout." }
    $runs = Join-Path $checkout "docs\runs"
    New-Item -ItemType Directory -Path $runs -Force | Out-Null
    $dest = Join-Path $runs "$id.txt"
    if (Test-Path -LiteralPath $dest) { throw "Report ID already exists." }
    [IO.File]::WriteAllText($dest,$publicText,$utf8)
    $indexPath = Join-Path $runs "index.json"
    $existing = @()
    if (Test-Path -LiteralPath $indexPath) {
        $existing = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $entry = [pscustomobject]@{id=$id; file="$id.txt"; task=$Task; version=$version; started=$started.ToString("o"); exit_code=$exitCode}
    $entries = @($entry) + @($existing)
    [IO.File]::WriteAllText($indexPath,(ConvertTo-Json -InputObject $entries -Depth 5),$utf8)
    Invoke-ReportGit -Arguments @("add","--","docs/runs/$id.txt","docs/runs/index.json")
    Invoke-ReportGit -Arguments @("commit","-m","DAIC $Task $version $id")
    Invoke-ReportGit -Arguments @("push","origin","HEAD:main")
    Write-Host "Published: https://iwerry.github.io/daic-lab-reports/runs/$id.txt"
}
exit $exitCode
,
    '^FFN residente \| camada \d+ \| lote \d+ \| erro L2 relativo [0-9.]+
    '^CUDA ativo: \d+ camadas, \d+ MiB de pesos$',
    '^Prepara\u00e7\u00e3o: [0-9.]+ s$',
    '^Execu\u00e7\u00e3o \d+: entrada \d+ \| reutilizados \d+ \| gerados \d+ \| total [0-9.]+ s$',
    '^Prefill: [0-9.]+ s \| gera\u00e7\u00e3o: [0-9.]+ s$',
    '^Primeiro token: [0-9.]+ s$',
    '^Velocidade ap\u00f3s primeiro token: [0-9.]+ tokens/s$',
    '^CUDA: \d+ uploads de entrada, \d+ reutiliza\u00e7\u00f5es$',
    '^Tokens: \d+ \| serial: [0-9.]+ s \| lote 8: [0-9.]+ s \| erro L2 relativo: [0-9.]+$',
    '^Erro relativo L2 na (proje\u00e7\u00e3o Q|sa\u00edda): [0-9.]+$',
    '^Prefill convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode tokens/s convencional [0-9.]+ \| residente [0-9.]+$',
    '^Top1 iguais: \d+/\d+ \| maior L2: [0-9.]+$'
)
$passed = 0
$failed = 0
$ignored = 0
$testSummaries = 0
foreach ($line in $lines) {
    foreach ($pattern in $patterns) {
        if ($line -match $pattern) { $metrics.Add($line); break }
    }
    if ($line -match '^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;') {
        $passed += [int]$Matches[1]
        $failed += [int]$Matches[2]
        $ignored += [int]$Matches[3]
        $testSummaries++
    }
    if ($line -match 'erros (\d+) \| reprova\u00e7\u00f5es num\u00e9ricas (\d+)$') {
        $metrics.Add("suite_errors=" + $Matches[1] + " numerical_failures=" + $Matches[2])
    }
    if ($line -match 'Finished .+ in ([0-9.]+)s') { $metrics.Add("cargo_finished_seconds=" + $Matches[1]) }
}
if ($testSummaries) { $metrics.Add("tests_passed=$passed failed=$failed ignored=$ignored") }
$suiteFile = Join-Path $runDir "suite.md"
if ($Task -eq "test-suite" -and (Test-Path -LiteralPath $suiteFile -PathType Leaf)) {
    $caseNumber = 0
    foreach ($line in [IO.File]::ReadAllLines($suiteFile)) {
        if ($line -match '^Entrada \d+ tokens; sa\u00edda \d+; limite atingido (?:true|false); prefill [0-9.]+ s; gera\u00e7\u00e3o [0-9.]+ s; [0-9.]+ tokens/s; total [0-9.]+ s\.$') {
            $caseNumber++
            $metrics.Add("case_" + $caseNumber + ": " + $line)
        }
    }
}

$promptHash = "not_applicable"
if ($Task -in @("session-bench","prefill-check","generation-compare")) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $promptHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Prompt)))).Replace("-","")
    } finally { $sha.Dispose() }
}
$modelName = [IO.Path]::GetFileName($Model)
if ($modelName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,120}\.gguf$') { $modelName = "redacted" }
if ($Task -in @("build","test")) { $modelName = "not_applicable" }
$binaryHash = "unavailable"
if ($phase -eq "run" -and $Task -notin @("build","test") -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
    $binaryHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
}
$public = @(
    "DAIC run", "schema=1", "collector_version=1.0.0", "runtime_binary_sha256=$binaryHash", "id=$id", "task=$Task", "runtime_version=$version",
    "started=$($started.ToString('o'))", "ended=$($ended.ToString('o'))",
    "exit_code=$exitCode", "phase=$phase", "git_revision=$revision", "git_dirty=$dirty",
    "model_file=$modelName", "prompt_sha256=$promptHash",
    "cargo_lock_sha256=$lockHash", "elapsed_seconds=$($metadata.elapsed_seconds)",
    "backend=$(if ($Task -in @('build','test')) { 'cargo' } elseif ($Cpu) { 'cpu' } else { 'cuda_requested' })",
    "requested_tokens=$Tokens", "requested_vram_mib=$VramMiB",
    "", "Metrics:"
) + @($metrics)
$publicText = $public -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "public.txt"),$publicText,$utf8)
Write-Host "Local report: $runDir"
if (!$LocalOnly) {
    $checkout = Join-Path $Root "setup\reports-github"
    $url = "https://github.com/iwerry/daic-lab-reports.git"
    if (!(Get-Command git -ErrorAction SilentlyContinue)) { throw "Git is required. Local report preserved." }
    if (!(Test-Path -LiteralPath $checkout)) {
        & git clone $url $checkout
        if ($LASTEXITCODE -ne 0) { throw "Git clone failed. Local report preserved." }
    }
    function Invoke-ReportGit {
        param([string[]]$Arguments)
        $ErrorActionPreference = "Continue"
        & git -C $checkout @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]). Local report preserved." }
    }
    $origin = (Invoke-ReportGit -Arguments @("remote","get-url","origin")).Trim()
    if ($origin -notmatch '^https://github\.com/iwerry/daic-lab-reports(?:\.git)?/?$') { throw "Unexpected report repository." }
    $branch = (Invoke-ReportGit -Arguments @("branch","--show-current")).Trim()
    if ($branch -ne "main") { throw "Report checkout must use main." }
    $status = @(Invoke-ReportGit -Arguments @("status","--porcelain"))
    if ($status.Count) { throw "Report checkout has pending changes. Local report preserved." }
    Invoke-ReportGit -Arguments @("pull","--ff-only","origin","main")
    $ahead = (Invoke-ReportGit -Arguments @("rev-list","--count","origin/main..HEAD")).Trim()
    if ([int]$ahead -ne 0) { throw "Unpushed commits exist. Review the report checkout." }
    $runs = Join-Path $checkout "docs\runs"
    New-Item -ItemType Directory -Path $runs -Force | Out-Null
    $dest = Join-Path $runs "$id.txt"
    if (Test-Path -LiteralPath $dest) { throw "Report ID already exists." }
    [IO.File]::WriteAllText($dest,$publicText,$utf8)
    $indexPath = Join-Path $runs "index.json"
    $existing = @()
    if (Test-Path -LiteralPath $indexPath) {
        $existing = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $entry = [pscustomobject]@{id=$id; file="$id.txt"; task=$Task; version=$version; started=$started.ToString("o"); exit_code=$exitCode}
    $entries = @($entry) + @($existing)
    [IO.File]::WriteAllText($indexPath,(ConvertTo-Json -InputObject $entries -Depth 5),$utf8)
    Invoke-ReportGit -Arguments @("add","--","docs/runs/$id.txt","docs/runs/index.json")
    Invoke-ReportGit -Arguments @("commit","-m","DAIC $Task $version $id")
    Invoke-ReportGit -Arguments @("push","origin","HEAD:main")
    Write-Host "Published: https://iwerry.github.io/daic-lab-reports/runs/$id.txt"
}
exit $exitCode
,

    '^CUDA ativo: \d+ camadas, \d+ MiB de pesos$',
    '^Prepara\u00e7\u00e3o: [0-9.]+ s$',
    '^Execu\u00e7\u00e3o \d+: entrada \d+ \| reutilizados \d+ \| gerados \d+ \| total [0-9.]+ s$',
    '^Prefill: [0-9.]+ s \| gera\u00e7\u00e3o: [0-9.]+ s$',
    '^Primeiro token: [0-9.]+ s$',
    '^Velocidade ap\u00f3s primeiro token: [0-9.]+ tokens/s$',
    '^CUDA: \d+ uploads de entrada, \d+ reutiliza\u00e7\u00f5es$',
    '^Tokens: \d+ \| serial: [0-9.]+ s \| lote 8: [0-9.]+ s \| erro L2 relativo: [0-9.]+$',
    '^Erro relativo L2 na (proje\u00e7\u00e3o Q|sa\u00edda): [0-9.]+$',
    '^Prefill convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode convencional [0-9.]+ s \| residente [0-9.]+ s$',
    '^Decode tokens/s convencional [0-9.]+ \| residente [0-9.]+$',
    '^Top1 iguais: \d+/\d+ \| maior L2: [0-9.]+$'
)
$passed = 0
$failed = 0
$ignored = 0
$testSummaries = 0
foreach ($line in $lines) {
    foreach ($pattern in $patterns) {
        if ($line -match $pattern) { $metrics.Add($line); break }
    }
    if ($line -match '^test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored;') {
        $passed += [int]$Matches[1]
        $failed += [int]$Matches[2]
        $ignored += [int]$Matches[3]
        $testSummaries++
    }
    if ($line -match 'erros (\d+) \| reprova\u00e7\u00f5es num\u00e9ricas (\d+)$') {
        $metrics.Add("suite_errors=" + $Matches[1] + " numerical_failures=" + $Matches[2])
    }
    if ($line -match 'Finished .+ in ([0-9.]+)s') { $metrics.Add("cargo_finished_seconds=" + $Matches[1]) }
}
if ($testSummaries) { $metrics.Add("tests_passed=$passed failed=$failed ignored=$ignored") }
$suiteFile = Join-Path $runDir "suite.md"
if ($Task -eq "test-suite" -and (Test-Path -LiteralPath $suiteFile -PathType Leaf)) {
    $caseNumber = 0
    foreach ($line in [IO.File]::ReadAllLines($suiteFile)) {
        if ($line -match '^Entrada \d+ tokens; sa\u00edda \d+; limite atingido (?:true|false); prefill [0-9.]+ s; gera\u00e7\u00e3o [0-9.]+ s; [0-9.]+ tokens/s; total [0-9.]+ s\.$') {
            $caseNumber++
            $metrics.Add("case_" + $caseNumber + ": " + $line)
        }
    }
}

$promptHash = "not_applicable"
if ($Task -in @("session-bench","prefill-check","generation-compare")) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $promptHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Prompt)))).Replace("-","")
    } finally { $sha.Dispose() }
}
$modelName = [IO.Path]::GetFileName($Model)
if ($modelName -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,120}\.gguf$') { $modelName = "redacted" }
if ($Task -in @("build","test")) { $modelName = "not_applicable" }
$binaryHash = "unavailable"
if ($phase -eq "run" -and $Task -notin @("build","test") -and (Test-Path -LiteralPath $exe -PathType Leaf)) {
    $binaryHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
}
$public = @(
    "DAIC run", "schema=1", "collector_version=1.0.0", "runtime_binary_sha256=$binaryHash", "id=$id", "task=$Task", "runtime_version=$version",
    "started=$($started.ToString('o'))", "ended=$($ended.ToString('o'))",
    "exit_code=$exitCode", "phase=$phase", "git_revision=$revision", "git_dirty=$dirty",
    "model_file=$modelName", "prompt_sha256=$promptHash",
    "cargo_lock_sha256=$lockHash", "elapsed_seconds=$($metadata.elapsed_seconds)",
    "backend=$(if ($Task -in @('build','test')) { 'cargo' } elseif ($Cpu) { 'cpu' } else { 'cuda_requested' })",
    "requested_tokens=$Tokens", "requested_vram_mib=$VramMiB",
    "", "Metrics:"
) + @($metrics)
$publicText = $public -join [Environment]::NewLine
[IO.File]::WriteAllText((Join-Path $runDir "public.txt"),$publicText,$utf8)
Write-Host "Local report: $runDir"
if (!$LocalOnly) {
    $checkout = Join-Path $Root "setup\reports-github"
    $url = "https://github.com/iwerry/daic-lab-reports.git"
    if (!(Get-Command git -ErrorAction SilentlyContinue)) { throw "Git is required. Local report preserved." }
    if (!(Test-Path -LiteralPath $checkout)) {
        & git clone $url $checkout
        if ($LASTEXITCODE -ne 0) { throw "Git clone failed. Local report preserved." }
    }
    function Invoke-ReportGit {
        param([string[]]$Arguments)
        $ErrorActionPreference = "Continue"
        & git -C $checkout @Arguments
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($Arguments[0]). Local report preserved." }
    }
    $origin = (Invoke-ReportGit -Arguments @("remote","get-url","origin")).Trim()
    if ($origin -notmatch '^https://github\.com/iwerry/daic-lab-reports(?:\.git)?/?$') { throw "Unexpected report repository." }
    $branch = (Invoke-ReportGit -Arguments @("branch","--show-current")).Trim()
    if ($branch -ne "main") { throw "Report checkout must use main." }
    $status = @(Invoke-ReportGit -Arguments @("status","--porcelain"))
    if ($status.Count) { throw "Report checkout has pending changes. Local report preserved." }
    Invoke-ReportGit -Arguments @("pull","--ff-only","origin","main")
    $ahead = (Invoke-ReportGit -Arguments @("rev-list","--count","origin/main..HEAD")).Trim()
    if ([int]$ahead -ne 0) { throw "Unpushed commits exist. Review the report checkout." }
    $runs = Join-Path $checkout "docs\runs"
    New-Item -ItemType Directory -Path $runs -Force | Out-Null
    $dest = Join-Path $runs "$id.txt"
    if (Test-Path -LiteralPath $dest) { throw "Report ID already exists." }
    [IO.File]::WriteAllText($dest,$publicText,$utf8)
    $indexPath = Join-Path $runs "index.json"
    $existing = @()
    if (Test-Path -LiteralPath $indexPath) {
        $existing = Get-Content -LiteralPath $indexPath -Raw -Encoding UTF8 | ConvertFrom-Json
    }
    $entry = [pscustomobject]@{id=$id; file="$id.txt"; task=$Task; version=$version; started=$started.ToString("o"); exit_code=$exitCode}
    $entries = @($entry) + @($existing)
    [IO.File]::WriteAllText($indexPath,(ConvertTo-Json -InputObject $entries -Depth 5),$utf8)
    Invoke-ReportGit -Arguments @("add","--","docs/runs/$id.txt","docs/runs/index.json")
    Invoke-ReportGit -Arguments @("commit","-m","DAIC $Task $version $id")
    Invoke-ReportGit -Arguments @("push","origin","HEAD:main")
    Write-Host "Published: https://iwerry.github.io/daic-lab-reports/runs/$id.txt"
}
exit $exitCode
