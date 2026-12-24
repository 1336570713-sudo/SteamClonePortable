# SteamClone.exe 自解压启动器（由 IExpress 打包进 exe）
# 职责：找到真正的 exe 所在目录 -> 注入环境变量 -> 以隐藏控制台的方式启动主脚本。
# 注意：IExpress 会把文件解压到 %TEMP%\IXPxxx.TMP 并在结束后删除，
#       因此必须把 exe 的真实目录传给主脚本，不能让临时目录成为程序目录。

$ErrorActionPreference = 'SilentlyContinue'

# 沿父进程链向上找自解压 stub（它的进程名/可执行路径就是 SteamClone.exe）
$exePath = $null
try {
    $p = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
    for ($i = 0; $i -lt 6 -and $p; $i++) {
        if ($p.Name -ieq 'SteamClone.exe' -and $p.ExecutablePath) { $exePath = $p.ExecutablePath; break }
        if ($p.CommandLine -match '([A-Za-z]:\\[^"]*?SteamClone\.exe)') { $exePath = $Matches[1]; break }
        if (-not $p.ParentProcessId) { break }
        $p = Get-CimInstance Win32_Process -Filter ("ProcessId=" + $p.ParentProcessId)
    }
} catch { }

if ($exePath -and (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    $root = Split-Path -Parent $exePath
} else {
    # 找不到 exe 时的降级：用一个稳定的用户目录存设置，功能不受影响
    $root = Join-Path $env:LOCALAPPDATA 'SteamClone'
    [void](New-Item -ItemType Directory -Path $root -Force)
    $exePath = $null
}

$env:STEAMCLONE_ROOT = $root
if ($exePath) { $env:STEAMCLONE_EXE = $exePath }
else { Remove-Item Env:STEAMCLONE_EXE -ErrorAction SilentlyContinue }

$script = Join-Path $PSScriptRoot 'SteamClone.ps1'
$ps     = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path -LiteralPath $script -PathType Leaf)) { exit 1 }

try {
    Start-Process -FilePath $ps -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $script + '"') -WindowStyle Hidden -Wait
} catch {
    & $ps -NoProfile -ExecutionPolicy Bypass -File $script
}
