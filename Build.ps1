$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$opts = @('/nologo','/codepage:65001','/platform:x64','/optimize+','/r:System.Runtime.Serialization.dll','/resource:EdgeParry.lua,edge.lua','/win32icon:EdgeParry.ico')
& $csc @opts /target:winexe /out:EdgeParry.exe Launcher.cs
if ($LASTEXITCODE -ne 0) {throw 'Build failed'}
if ($args -contains '-test') {
    [IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot 'launch-check')) | Out-Null
    & $csc @opts /target:exe /main:EdgeParry.LauncherTest /out:launch-check\test.exe Launcher.cs LauncherTest.cs
    if ($LASTEXITCODE -ne 0) {throw 'Test build failed'}
    & .\launch-check\test.exe
    if ($LASTEXITCODE -ne 0) {throw 'Tests failed'}
}
} finally {
    Pop-Location
}
