# Only build a separate test assembly. The installed game is a read-only input.
param([Parameter(Mandatory=$true)][string]$Original,
      [Parameter(Mandatory=$true)][string]$Lab)
$ErrorActionPreference = 'Stop'
$labPath = (Resolve-Path -LiteralPath $Lab).ProviderPath
$originalPath = (Resolve-Path -LiteralPath $Original).ProviderPath
$gameAssembly = 'ShogunShowdown_Data\Managed\Assembly-CSharp.dll'
$target = Join-Path $labPath $gameAssembly
$profile = Join-Path $labPath 'test-profile'
if (!$labPath -or $labPath -eq $originalPath -or (Test-Path -LiteralPath $target) -or
    !(Test-Path -LiteralPath (Join-Path $labPath 'sidestep-lab.flag')) -or !(Test-Path -LiteralPath $profile -PathType Container)) {
    throw 'A new isolated test folder is required.'
}
[void][System.Reflection.Assembly]::LoadFrom((Join-Path $labPath 'BepInEx\core\Mono.Cecil.dll'))
$assembly = [Mono.Cecil.AssemblyDefinition]::ReadAssembly((Join-Path $originalPath $gameAssembly))
$module = $assembly.MainModule
$redirects = 0
$achievementCalls = 0
$publisher = $null
foreach ($type in $module.GetTypes()) {
    foreach ($method in $type.Methods) {
        if (!$method.HasBody) { continue }
        foreach ($op in $method.Body.Instructions) {
            if ($op.OpCode.Code -ne 'Call' -and $op.OpCode.Code -ne 'Callvirt') { continue }
            $fn = $op.Operand.FullName
            if ($fn -match 'UnityEngine.Application::get_persistentDataPath') {
                if ($type.FullName -ne 'FileManager') { throw "Unrecognized profile access in $method" }
                $op.OpCode = [Mono.Cecil.Cil.OpCodes]::Ldstr
                $op.Operand = $profile
                ++$redirects
            }
            if ($fn -match 'Steamworks.SteamUserStats::|Steamworks.SteamRemoteStorage::|UnityEngine.PlayerPrefs::') {
                if ($type.FullName -ne 'Quest' -or $method.Name -ne 'SetSteamAchievementIfNotAlreadyObtained') {
                    throw "Unrecognized stats, cloud or preference access in $method"
                }
                $publisher = $method
                ++$achievementCalls
            }
        }
    }
}
if ($redirects -ne 6 -or $achievementCalls -ne 3 -or $null -eq $publisher -or
    $publisher.ReturnType.FullName -ne 'System.Void') { throw 'Game profile / achievement API mismatch.' }
$publisher.Body = New-Object Mono.Cecil.Cil.MethodBody($publisher)
$publisher.Body.GetILProcessor().Emit([Mono.Cecil.Cil.OpCodes]::Ret)
$assembly.Write($target)
$assembly.Dispose()
$again = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($target)
$refs = 0
foreach ($type in $again.MainModule.GetTypes()) {
    foreach ($method in $type.Methods) {
        if (!$method.HasBody) { continue }
        foreach ($op in $method.Body.Instructions) {
            if ($op.OpCode.Code -eq 'Ldstr' -and $op.Operand -eq $profile) { ++$refs }
            if (($op.OpCode.Code -eq 'Call' -or $op.OpCode.Code -eq 'Callvirt') -and
                $op.Operand.FullName -match '::get_persistentDataPath|Steamworks.SteamUserStats::|Steamworks.SteamRemoteStorage::|UnityEngine.PlayerPrefs::') {
                throw "Unisolated call in $method"
            }
        }
    }
}
$again.Dispose()
if ($refs -ne $redirects) { throw 'Profile isolation verification failed.' }
Write-Output "Verified $refs profile redirects and suppressed $achievementCalls achievement calls in test copy."
