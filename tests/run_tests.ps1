param(
    [string]$Godot = $env:GODOT_BIN,
    [string]$Project = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
)

if (-not $Godot) {
    $Godot = "godot"
}

$output = & $Godot --headless --path $Project --script res://tests/test_runner.gd 2>&1 | ForEach-Object { "$_" }
$output | ForEach-Object { Write-Output $_ }
$text = $output -join "`n"
if ($LASTEXITCODE -ne 0 -or $text -notmatch 'RESULT checks=\d+ failures=0' -or $text -match 'SCRIPT ERROR') {
    Write-Error "RAINLINE checks failed. See output above."
    exit 1
}
exit 0
