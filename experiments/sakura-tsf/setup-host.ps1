param([string]$SourceExe = 'C:\Program Files (x86)\sakura\sakura.exe')
$ErrorActionPreference = 'Stop'
$probeSource = (Resolve-Path -LiteralPath $SourceExe).Path
$probeBytes = [System.IO.File]::ReadAllBytes($probeSource)
$probePeOffset = [BitConverter]::ToInt32($probeBytes, 0x3c)
if ([BitConverter]::ToUInt16($probeBytes, $probePeOffset + 4) -ne 0x14c) {
    throw 'This prototype requires 32-bit Sakura Editor (IMAGE_FILE_MACHINE_I386).'
}
$probeHost = Join-Path $PSScriptRoot 'host'
$probeExe = Join-Path $probeHost 'sakura_tsf_probe.exe'
$probePlugin = Join-Path $probeHost 'plugins\TsfProbe'
$probeProfile = Join-Path $probeHost 'TsfProbe20261117'
$probeRunning = @(Get-CimInstance Win32_Process -Filter "Name='sakura_tsf_probe.exe'" |
    Where-Object { $_.ExecutablePath -eq $probeExe })
if ($probeRunning.Count) { throw 'Close the isolated prototype before preparing its files.' }
New-Item -ItemType Directory -Path $probePlugin,$probeProfile -Force | Out-Null
if (!(Test-Path -LiteralPath $probeExe)) {
    Copy-Item -LiteralPath $probeSource -Destination $probeExe
} elseif ((Get-FileHash -LiteralPath $probeExe).Hash -ne (Get-FileHash -LiteralPath $probeSource).Hash) {
    throw 'Existing isolated executable differs; inspect it before replacing it.'
}
$probeConfigurations = @{
    'sakura_tsf_probe.exe.ini' = "[Settings]`r`nMultiUser=0`r`n"
    'sakura_tsf_probe.ini' = "[Common]`r`nbDispTabWnd=0`r`nbExitConfirm=0`r`n[Plugin]`r`nEnablePlugin=1`r`nP[00].Name=TsfProbe`r`nP[00].Id=CodexTsfProbe`r`nP[00].CmdNum=7`r`n"
    'TsfProbe20261117\sakura_tsf_probe.ini' = "[Common]`r`nbDispTabWnd=0`r`nbExitConfirm=0`r`n[Plugin]`r`nEnablePlugin=1`r`nP[00].Name=TsfProbe`r`nP[00].Id=CodexTsfProbe`r`nP[00].CmdNum=7`r`n"
}
foreach ($probeRelative in $probeConfigurations.Keys) {
    $probePath = Join-Path $probeHost $probeRelative
    if (!(Test-Path -LiteralPath $probePath)) {
        [System.IO.File]::WriteAllText($probePath, $probeConfigurations[$probeRelative], [System.Text.Encoding]::ASCII)
    }
}
$probeFixture = Join-Path $probeHost 'fixture.txt'
if (!(Test-Path -LiteralPath $probeFixture)) {
    [System.IO.File]::WriteAllText($probeFixture, '', [System.Text.UTF8Encoding]::new($true))
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'plugin.def') -Destination (Join-Path $probePlugin 'plugin.def')
Write-Output "Prepared isolated host: $probeExe"
Write-Output 'Use -PROF=TsfProbe20261117. A different executable path alone does not isolate Sakura shared memory.'
