# SPDX-License-Identifier: MIT
[CmdletBinding()]
param(
    [ValidateSet("Check","Build","Install","Remove")] [string]$Mode = "Check",
    [string]$GameDir,
    [string]$CacheDir = [IO.Path]::Combine($env:LOCALAPPDATA, 'SidestepShogun', 'cache'),
    [switch]$Offline,
    [switch]$ReplaceLegacy
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$stamp = '52b9775fe08eb7344068fb2ea161482cd78fdccbbe921603271cd60aaaec5964'
$leaf = 'python-3.14.11-embed-amd64.zip'
$base = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$nonce = 'sidestep-' + [Guid]::NewGuid().ToString('N')
$work = [IO.Path]::Combine($base, $nonce)
$originalModulePath = $env:PSModulePath
$status = 1
try {
    # A launcher nested under pwsh can inherit modules for another PowerShell version.
    # Use the matching inbox utilities for the installer and its children only.
    $env:PSModulePath = [IO.Path]::Combine($PSHOME, 'Modules')
    if (![Environment]::Is64BitProcess) { throw '請使用 64 位元 Windows PowerShell。' }
    if (($Mode -in @('Install','Remove')) -and (Get-Process -Name ShogunShowdown -ErrorAction SilentlyContinue)) {
        throw '請先儲存進度並關閉將軍對決，再執行安裝或移除。'
    }
    [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    $CacheDir = [IO.Path]::GetFullPath($CacheDir)
    [IO.Directory]::CreateDirectory($CacheDir) | Out-Null
    if (Test-Path -LiteralPath $work) { throw '暫存資料夾已存在，請重試。' }
    [IO.Directory]::CreateDirectory($work) | Out-Null
    $created = $true
    $zip = Join-Path $CacheDir $leaf
    if (!(Test-Path -LiteralPath $zip -PathType Leaf) -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $stamp) {
        if ($Offline) { throw '本機缺少已驗證的 Python 套件，請先連線執行一次。' }
        Write-Host '正在下載 Windows 可攜版 Python 3.14.11，這不會修改系統 Python。'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $download = Join-Path $work $leaf
        Invoke-WebRequest -UseBasicParsing -Uri ('https://www.python.org/ftp/python/3.14.11/' + $leaf) -OutFile $download -TimeoutSec 150
        if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne $stamp) { throw 'Python 套件驗證失敗。' }
        [IO.File]::Copy($download, $zip, $true)
    }
    $local = Join-Path $work 'verified.zip'
    [IO.File]::Copy($zip, $local)
    if ((Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash -ne $stamp) { throw 'Python 暫存檔案驗證失敗。' }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $runtime = Join-Path $work 'runtime'
    [IO.Compression.ZipFile]::ExtractToDirectory($local, $runtime)
    $python = Join-Path $runtime 'python.exe'
    $options = @('-I','-B','-X','utf8',(Join-Path $PSScriptRoot 'install\setup.py'),$Mode,'--cache',$CacheDir)
    if ($GameDir) { $options += @('--game',[IO.Path]::GetFullPath($GameDir)) }
    if ($Offline) { $options += '--offline' }
    if ($ReplaceLegacy) { $options += '--replace-legacy' }
    & $python @options
    $status = $LASTEXITCODE
}
catch {
    Write-Host ('無法完成。' + $_.Exception.Message) -ForegroundColor Red
}
finally {
    if ($created -and (Test-Path -LiteralPath $work)) {
        $dir = Get-Item -LiteralPath $work -Force
        if ($dir.Parent.FullName.TrimEnd('\') -eq $base -and $dir.Name -ceq $nonce -and
            !($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    $env:PSModulePath = $originalModulePath
}
exit $status
