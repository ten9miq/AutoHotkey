param([string]$Toolchain = 'C:\ProgramData\mingw64\mingw64\bin')
$ErrorActionPreference = 'Stop'
$probeRoot = $PSScriptRoot
$probeBuild = Join-Path $probeRoot 'build'
New-Item -ItemType Directory -Path $probeBuild -Force | Out-Null
$probeObject = Join-Path $probeBuild 'tsf_probe.o'
& (Join-Path $Toolchain 'g++.exe') -m32 -std=c++17 -O1 -DUNICODE -D_UNICODE -fno-exceptions -fno-rtti -fno-stack-protector -mno-stack-arg-probe -fno-asynchronous-unwind-tables -fno-unwind-tables -ffunction-sections -fdata-sections -c (Join-Path $probeRoot 'src\tsf_probe.cpp') -o $probeObject
if ($LASTEXITCODE -ne 0) { throw '32-bit compilation failed' }
$imports = @(& (Join-Path $Toolchain 'nm.exe') -u $probeObject)
$libraries = @{
    kernel32 = 'CloseHandle|CreateFileW|WriteFile|GetTickCount|GetCurrentProcessId|GetCurrentThreadId|GetModuleFileNameW|HeapAlloc|HeapFree|GetProcessHeap|GetLastError|GetModuleHandleExW|FreeLibrary|DisableThreadLibraryCalls|lstrcpyW|lstrcmpiW'
    user32 = 'wvsprintfA|wsprintfA|GetWindowThreadProcessId|GetClassNameW|GetFocus|GetKeyState|PostMessageW|DefWindowProcW|RegisterClassW|CreateWindowExW|DestroyWindow|SetWindowsHookExW|UnhookWindowsHookEx|CallNextHookEx|IsWindow'
    ole32 = 'CoInitializeEx|CoUninitialize|CoCreateInstance'
    imm32 = 'ImmGetContext|ImmReleaseContext|ImmGetOpenStatus|ImmGetConversionStatus|ImmGetCompositionStringW|ImmSetCompositionStringW|ImmSetConversionStatus|ImmGetVirtualKey|ImmCreateContext|ImmAssociateContext|ImmDestroyContext|ImmSetOpenStatus'
    msctf = 'SetInputScope'
}
$linkLibraries = @()
$mapped = @()
foreach ($libraryName in $libraries.Keys) {
    $exports = @()
    foreach ($line in $imports) {
        if ($line -match '\bU\s+(?:__imp__|_)(.+)$') {
            $symbol = $Matches[1].Trim()
            $baseName = $symbol -replace '@\d+$',''
            if ($baseName -match ('^(' + $libraries[$libraryName] + ')$')) {
                $exports += $symbol
                $mapped += $line
            }
        }
    }
    if (!$exports.Count) { continue }
    $definition = Join-Path $probeBuild ($libraryName + '.def')
    [System.IO.File]::WriteAllText($definition,('LIBRARY ' + $libraryName + '.dll' + "`nEXPORTS`n" + ($exports -join "`n") + "`n"),[System.Text.Encoding]::ASCII)
    $importLibrary = Join-Path $probeBuild ('lib' + $libraryName + '-x86.a')
    & (Join-Path $Toolchain 'dlltool.exe') -m i386 -f '--32' -k -d $definition -l $importLibrary
    if ($LASTEXITCODE -ne 0) { throw "Import library generation failed: $libraryName" }
    $linkLibraries += $importLibrary
}
$unmapped = @($imports | Where-Object { $_ -match '\bU\b' -and $_ -notin $mapped })
if ($unmapped.Count) { $unmapped | Write-Output; throw 'Unmapped dependencies; no implicit CRT will be linked' }
$probeDll = Join-Path $probeRoot 'host\plugins\TsfProbe\tsf_probe.dll'
New-Item -ItemType Directory -Path (Split-Path $probeDll) -Force | Out-Null
& (Join-Path $Toolchain 'g++.exe') -m32 -shared -nostdlib '-Wl,--entry,_DllMain@12' '-Wl,--gc-sections' '-Wl,--kill-at' $probeObject @linkLibraries -o $probeDll
if ($LASTEXITCODE -ne 0) { throw '32-bit DLL linking failed' }
& (Join-Path $Toolchain 'objdump.exe') -f $probeDll
Write-Output "Built $probeDll"
Copy-Item -LiteralPath (Join-Path $probeRoot 'plugin.def') -Destination (Join-Path $probeRoot 'host\plugins\TsfProbe\plugin.def')
