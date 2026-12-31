[CmdletBinding()]
param(
    [string]$Root = "D:\WWW\DAIC",
    [string]$Model = "D:\Models\Qwen3-4B-Q4_K_M.gguf",
    [ValidateRange(1,64)][int]$Tokens = 64,
    [switch]$LocalOnly
)
$ErrorActionPreference = "Stop"
$collector = Join-Path $PSScriptRoot "Invoke-DAICReport.ps1"
if (!(Test-Path -LiteralPath $collector -PathType Leaf)) { throw "Collector missing." }
if (!(Get-Content -LiteralPath $collector -Raw).Contains('$Scenario')) { throw "Update the DAIC collector first." }
$cases = @(
    @{
        Id = "logica"
        Title = "Logistica de emergencia"
        Prompt = "Quatro impressoras fazem 48 paginas em 3 minutos. Nos proximos 3 minutos todas funcionam. Nos 3 minutos seguintes apenas duas funcionam. Quantas paginas saem nesses 6 minutos? Responda com o numero e uma conta curta."
        Review = "72 paginas: 48 + 24. Considere apenas os 6 minutos seguintes."
    },
    @{
        Id = "restricoes"
        Title = "Poema com regras"
        Prompt = "Escreva um poema em português de exatamente 3 linhas. Cada linha deve ter exatamente 3 palavras. A primeira palavra das linhas deve começar respectivamente com L, U e A. Tema: uma cidade ao amanhecer. Sem titulo."
        Review = "3 linhas, 3 palavras por linha, iniciais L/U/A e tema coerente."
    },
    @{
        Id = "codigo"
        Title = "Rust sob restricoes"
        Prompt = "Escreva apenas uma função Rust soma_pares(nums: &[i32]) -> i64 que some os números pares, convertendo para i64 antes de somar. Sem explicação e sem markdown."
        Review = "Assinatura correta, filtro de pares, conversão para i64 e soma. Compile separadamente para confirmar."
    },
    @{
        Id = "criatividade"
        Title = "Microficcao"
        Prompt = "Escreva uma microficcao em português de exatamente duas frases. Inclua as palavras relógio, chuva e biblioteca. Na segunda frase revele uma surpresa ligada a primeira. Sem titulo."
        Review = "Duas frases, as tres palavras e uma surpresa coerente com a primeira frase."
    }
)
$stamp = [DateTimeOffset]::Now.ToString("yyyyMMdd-HHmmss") + "-" + [guid]::NewGuid().ToString("N").Substring(0,6)
$out = Join-Path (Join-Path $Root "reports\year-end") $stamp
New-Item -ItemType Directory -Path $out -Force | Out-Null
$results = @()
foreach ($case in $cases) {
    Write-Host ("=== " + $case.Title + " ===")
    $started = [DateTimeOffset]::Now
    $code = 1
    try {
        & $collector -Task session-bench -Root $Root -Model $Model -Prompt $case.Prompt -Scenario $case.Id -Tokens $Tokens -LocalOnly:$LocalOnly
        $code = $LASTEXITCODE
        if ($null -eq $code) { $code = 1 }
    } catch {
        Write-Warning ("Falha na rodada " + $case.Id + ": " + $_.Exception.Message)
    }
    $results += [pscustomobject]@{
        scenario = $case.Id
        title = $case.Title
        started = $started.ToString("o")
        ended = [DateTimeOffset]::Now.ToString("o")
        exit_code = $code
        prompt = $case.Prompt
        review = $case.Review
    }
}
$utf8 = [Text.UTF8Encoding]::new($false)
[IO.File]::WriteAllText((Join-Path $out "summary.json"),(ConvertTo-Json -InputObject $results -Depth 5),$utf8)
Write-Host ("Resumo local: " + $out)
Write-Host "Respostas completas: reports\runs\<id>\raw.txt. Revise os criterios em summary.json."
$results | Select-Object scenario,exit_code | Format-Table -AutoSize
if (@($results | Where-Object { $_.exit_code -ne 0 }).Count) { Write-Warning "Uma ou mais rodadas falharam. Consulte os logs locais." }
