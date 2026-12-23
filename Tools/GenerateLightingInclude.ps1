param([switch]$Check)
$ErrorActionPreference = 'Stop'
$repoPath = Split-Path -Parent $PSScriptRoot
foreach ($name in @('Lighting', 'LightingVertex', 'ShadowFactor')) {
  $sourcePath = Join-Path $repoPath "VulkanShaders\$name.glsl"
  $targetPath = Join-Path $repoPath "RunTime_Src\$name.inc"
  $lines = [System.IO.File]::ReadAllLines($sourcePath)
  $quoted = foreach ($line in $lines) { "  '" + $line.Replace("'", "''") + "' + #10" }
  $text = '{ Generated from VulkanShaders/' + $name + '.glsl. Run Tools/GenerateLightingInclude.ps1. }' + "`r`n" + ($quoted -join " +`r`n") + ";`r`n"
  if ($Check) {
    if (-not (Test-Path -LiteralPath $targetPath) -or [System.IO.File]::ReadAllText($targetPath) -cne $text) {
      throw "$name.inc differs from its canonical GLSL source"
    }
  } else { [System.IO.File]::WriteAllText($targetPath, $text, [System.Text.UTF8Encoding]::new($false)) }
}
