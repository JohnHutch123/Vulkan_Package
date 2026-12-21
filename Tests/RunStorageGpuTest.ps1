param(
  [string]$Test = 'StorageGpuTest',
  [string]$BdsPath = $env:BDS,
  [string]$PasVulkanPath = $env:PASVULKAN
)

$ErrorActionPreference = 'Stop'
$repoPath = Split-Path -Parent $PSScriptRoot
if (-not $BdsPath) {
  foreach ($version in @('37.0', '23.0', '22.0')) {
    $candidate = Join-Path ${env:ProgramFiles(x86)} "Embarcadero\Studio\$version"
    if (Test-Path -LiteralPath (Join-Path $candidate 'bin\dcc64.exe')) {
      $BdsPath = $candidate
      break
    }
  }
}
if (-not $PasVulkanPath -and $env:PASVULKAN_DIR) { $PasVulkanPath = $env:PASVULKAN_DIR }
if (-not $PasVulkanPath -and (Test-Path -LiteralPath (Join-Path $repoPath 'Dependencies.local.props'))) {
  [xml]$localProps = Get-Content -LiteralPath (Join-Path $repoPath 'Dependencies.local.props')
  $PasVulkanPath = [string]$localProps.Project.PropertyGroup.PASVULKAN_DIR
}
if (-not $PasVulkanPath) {
  foreach ($candidate in @((Join-Path (Split-Path -Parent $repoPath) 'Vulkan'), 'D:\Vulkan', 'C:\Vulkan')) {
    if (Test-Path -LiteralPath (Join-Path $candidate 'src\PasVulkan.Math.pas')) {
      $PasVulkanPath = $candidate
      break
    }
  }
}
if (-not $BdsPath) { throw 'Set BDS or pass -BdsPath pointing to an installation with dcc64.exe.' }
if (-not $PasVulkanPath) { throw 'Set PASVULKAN or pass -PasVulkanPath pointing to PasVulkan.' }
$outPath = Join-Path $PSScriptRoot 'Win64'
New-Item -ItemType Directory -Path $outPath -Force | Out-Null
$unitPaths = @(
  (Join-Path $BdsPath 'lib\win64\release'),
  (Join-Path $PasVulkanPath 'src'), $PasVulkanPath,
  (Join-Path $PasVulkanPath 'externals\pasmp\src'),
  (Join-Path $PasVulkanPath 'externals\pucu\src'),
  (Join-Path $PasVulkanPath 'externals\pasdblstrutils\src'),
  (Join-Path $PasVulkanPath 'externals\pasjson\src'),
  (Join-Path $repoPath 'RunTime_Src')
)
$compilerArgs = @(
  '-Q', '-B', '--no-config', '-NSSystem;System.Win;Winapi;Vcl;Vcl.Imaging;Data;Xml',
  ('-U' + ($unitPaths -join ';')), ('-I' + (Join-Path $repoPath 'RunTime_Src')),
  ('-N' + $outPath), ('-E' + $outPath), (Join-Path $PSScriptRoot "$Test.dpr")
)
$buildLog = Join-Path $outPath "$Test.build.log"
& (Join-Path $BdsPath 'bin\dcc64.exe') @compilerArgs *> $buildLog
if ($LASTEXITCODE -ne 0) {
  Get-Content -LiteralPath $buildLog
  exit 1
}
& (Join-Path $outPath "$Test.exe")
exit $LASTEXITCODE
