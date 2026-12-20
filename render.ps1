# Render sql/*.sql into out/*.sql by replacing ${NAME} placeholders with values from config.env.
# Usage (Windows PowerShell 5.1+):  powershell -ExecutionPolicy Bypass -File .\render.ps1 [config.env]
param([string]$Config = (Join-Path $PSScriptRoot 'config.env'))

if (-not (Test-Path $Config)) { Write-Error "$Config not found: copy config.example.env to config.env and fill it in"; exit 1 }

$cfg = @{}
foreach ($line in Get-Content $Config) {
    $t = $line.Trim()
    if ($t -eq '' -or $t.StartsWith('#')) { continue }
    $i = $t.IndexOf('=')
    if ($i -lt 1) { Write-Error "bad line in config: $t"; exit 1 }
    $cfg[$t.Substring(0, $i).Trim()] = $t.Substring($i + 1).Trim()
}

$unfilled = @($cfg.Keys | Where-Object { $cfg[$_] -eq '' -or $cfg[$_].Contains('<') })
if ($unfilled.Count -gt 0) { Write-Error ("fill these in config.env first: " + ($unfilled -join ', ')); exit 1 }

$out = Join-Path $PSScriptRoot 'out'
New-Item -ItemType Directory -Force $out | Out-Null
$failed = $false
foreach ($src in Get-ChildItem (Join-Path $PSScriptRoot 'sql') -Filter *.sql | Sort-Object Name) {
    $text = [IO.File]::ReadAllText($src.FullName)
    $missing = @([regex]::Matches($text, '\$\{([A-Z0-9_]+)\}') | ForEach-Object { $_.Groups[1].Value } |
                 Where-Object { -not $cfg.ContainsKey($_) } | Sort-Object -Unique)
    if ($missing.Count -gt 0) { Write-Warning "$($src.Name): no value for $($missing -join ', ')"; $failed = $true; continue }
    $rendered = [regex]::Replace($text, '\$\{([A-Z0-9_]+)\}', { param($m) $cfg[$m.Groups[1].Value] })
    [IO.File]::WriteAllText((Join-Path $out $src.Name), $rendered, (New-Object Text.UTF8Encoding($false)))
    Write-Output "rendered out/$($src.Name)"
}
if ($failed) { exit 1 }
