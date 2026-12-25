<#
.SYNOPSIS
    SteamClonePortable - U 盘便携 Steam 客户端克隆工具（Windows）

.DESCRIPTION
    两大板块：
    ① 克隆/复制（在已装 Steam 的电脑上）：把客户端剔除个人信息后增量复制到 U 盘，
       显示已复制文件的日期，并提供「更新（重新复制）」一键同步 Steam 更新。
    ② 安装（在新电脑上）：把 U 盘快照安装到本机磁盘，写入注册表与 steam:// 协议、
       创建桌面/开始菜单快捷方式。打开 Steam 图标直接进入登录界面，最多检查更新。

    本工具不包含也不分发任何 Valve 二进制文件，仅协助搬运用户本机已有的合法客户端。

.LICENSE
    MIT License - 详见同目录 LICENSE 文件。
#>
param(
    [switch]$Elevated,
    [switch]$SelfTest,
    [switch]$HeadlessExport,
    [string]$SourcePath,
    [switch]$IncludeGames,
    [switch]$ForceFullCopy,
    [switch]$IgnoreRunningSteam,
    [switch]$HeadlessClone,
    [string]$TargetPath,
    [switch]$NoSystemIntegration,
    [switch]$GuiSmokeTest,
    [string]$GuiScreenshot,
    [string]$GuiScreenshotInstall,
    [switch]$HeadlessDeploy,
    [string]$DeployPath,
    [switch]$ForceUsbLayout,
    [switch]$ForceSelfOnUsb,
    [string]$UsbRoot,
    [string]$PayloadDirOverride
)

$ErrorActionPreference = 'Stop'
$APP_TITLE     = 'Steam 便携克隆工具'
$APP_VERSION   = '1.0.3'
$SCRIPT_DIR    = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
# exe 封装模式：自解压启动器会把真实的 exe 所在目录注入进来，
# 避免把 IExpress 的临时解压目录误当成程序目录（设置、默认快照、本体部署都会用到它）
if ($env:STEAMCLONE_ROOT -and (Test-Path -LiteralPath $env:STEAMCLONE_ROOT -PathType Container)) {
    $SCRIPT_DIR = [System.IO.Path]::GetFullPath($env:STEAMCLONE_ROOT).TrimEnd('\')
}
$script:LauncherExe  = if ($env:STEAMCLONE_EXE -and (Test-Path -LiteralPath $env:STEAMCLONE_EXE -PathType Leaf)) { [string]$env:STEAMCLONE_EXE } else { $null }
$script:LauncherName = if ($script:LauncherExe) { [System.IO.Path]::GetFileName($script:LauncherExe) } else { 'SteamClone.cmd' }
$SETTINGS_PATH = Join-Path $SCRIPT_DIR 'SteamClone.settings.json'
$LOG_DIR       = Join-Path $env:TEMP 'SteamClone'

$script:PayloadDir      = Join-Path $SCRIPT_DIR 'Steam'
$script:ManifestPath    = Join-Path $script:PayloadDir 'SteamClone.manifest.json'
$script:InfoPath        = Join-Path $script:PayloadDir 'SteamClone-Info.txt'
$script:UiLogBox        = $null
$script:UiProgressBar   = $null
$script:UiStatusLabel   = $null
$script:CancelRequested = $false
$script:ConsoleMode     = $false
$script:SmokeTimer      = $null

# ---------- 隐私与安全过滤规则 ----------
$ExcludedRootDirs = @(
    'userdata', 'config', 'logs', 'dumps', 'appcache',
    '$recycle.bin', 'system volume information', '_steamclone_old'
)
$ExcludedAnyDirs = @(
    'userdata', 'logs', 'dumps', 'httpcache', 'librarycache',
    'avatarcache', 'shadercache', 'downloading', '.git', '__pycache__',
    '_steamclone_old'
)
$ExcludedFileNames = @(
    '.crash', 'update_hosts_cached.vdf', 'thumbs.db', 'desktop.ini',
    'steamclone.manifest.json', 'steamclone-info.txt', 'steamclone.settings.json'
)
$ExcludedFilePatterns = @('*.old', '*.log', '*.tmp', '*.bak', '*.dmp', '*.pdb')

# ---------- 配置与通用工具 ----------
$PAYLOAD_MARKERS = @('SteamClone.manifest.json', 'SteamClone-Info.txt')
$SELF_FILES      = @('SteamClone.ps1', 'SteamClone.cmd', 'README.md', 'LICENSE', '.gitignore')
$script:SizeCache = @{}

function Test-PayloadDirOwned {
    <# 判断目录是否「由本工具拥有」：不存在、为空，或含有本工具标记文件 #>
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $true }
    $entries = @([System.IO.Directory]::EnumerateFileSystemEntries($Path))
    if ($entries.Count -eq 0) { return $true }
    foreach ($m in $PAYLOAD_MARKERS) {
        if (Test-Path -LiteralPath (Join-Path $Path $m) -PathType Leaf) { return $true }
    }
    return $false
}

function Assert-SafePayloadDir {
    <# 快照目录安全断言：绝不允许指向磁盘根目录或含有外来文件的目录 #>
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Join-Path $SCRIPT_DIR 'Steam' }
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $root = [System.IO.Path]::GetPathRoot($full).TrimEnd('\')
    if ($full -ieq $root) {
        throw "不能把整个磁盘根目录（$full）设为快照位置。`n请在 U 盘里新建一个专用文件夹（例如 ${root}\SteamClient），本工具只会在该文件夹内写文件。"
    }
    if ($full -ieq $SCRIPT_DIR.TrimEnd('\')) {
        throw "不能把程序所在目录（$full）设为快照位置，请新建一个专用子文件夹。"
    }
    $protected = @(
        (Join-Path $env:USERPROFILE ''),
        (Join-Path $env:WINDIR ''),
        $env:ProgramFiles,
        [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    ) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    if ($protected -contains $full) {
        throw "不能把系统或用户目录（$full）设为快照位置。"
    }
    if (-not (Test-PayloadDirOwned $full)) {
        throw "所选目录里已有其他文件，且不是本工具创建的快照目录：`n$full`n`n为避免覆盖你的文件，已拒绝写入。请新建一个空文件夹，或选择已有的 SteamClone 快照文件夹。"
    }
    return $full
}

function Set-PayloadDir {
    param([string]$Path, [switch]$SkipSafetyCheck)
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Join-Path $SCRIPT_DIR 'Steam' }
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    if (-not $SkipSafetyCheck) { $full = Assert-SafePayloadDir $full }
    $script:PayloadDir   = $full
    $script:ManifestPath = Join-Path $script:PayloadDir 'SteamClone.manifest.json'
    $script:InfoPath     = Join-Path $script:PayloadDir 'SteamClone-Info.txt'
}

function Copy-SelfToWorkspace {
    <# 把程序本体复制到 U 盘工作区（不含任何设置/清单/快照数据） #>
    param([string]$WorkDir)
    New-EmptyDir $WorkDir
    if ($script:LauncherExe) {
        # exe 封装模式：把单个 exe 作为程序本体复制到工作区
        Copy-Item -LiteralPath $script:LauncherExe -Destination (Join-Path $WorkDir $script:LauncherName) -Force
    } else {
        foreach ($n in $SELF_FILES) {
            $src = Join-Path $SCRIPT_DIR $n
            if (Test-Path -LiteralPath $src -PathType Leaf) {
                Copy-Item -LiteralPath $src -Destination (Join-Path $WorkDir $n) -Force
            }
        }
    }
    # U 盘上的副本使用相对路径，盘符变化后仍能找到同级 Steam 快照文件夹
    $json = @{ payloadDir = 'Steam' } | ConvertTo-Json
    [System.IO.File]::WriteAllText((Join-Path $WorkDir 'SteamClone.settings.json'), $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Resolve-WorkspacePath {
    <#
      根据「浏览...」所选位置解析出真正的快照目录：
      · 选到可移动磁盘（U 盘）时，统一使用 <盘>\SteamClone 工作区，
        程序本体放在工作区内，快照放在 <盘>\SteamClone\Steam 内。
        若程序本体本来就在这个 U 盘上，则直接以程序所在目录为工作区，不再复制本体。
      · 选到本地磁盘目录时，沿用该目录，但仍走安全断言。
      只返回路径；-ReadOnly 时不创建任何目录、不复制任何文件。
    #>
    param(
        [string]$SelectedPath,
        [switch]$DeploySelf,
        [switch]$ReadOnly,
        [switch]$ForceUsbLayout,
        [switch]$ForceSelfOnUsb,
        [string]$ForceUsbRoot
    )
    if ([string]::IsNullOrWhiteSpace($SelectedPath)) { $SelectedPath = Join-Path $SCRIPT_DIR 'Steam' }
    $full = [System.IO.Path]::GetFullPath($SelectedPath).TrimEnd('\')
    $root = [System.IO.Path]::GetPathRoot($full).TrimEnd('\')
    # 仅供离线自检：把任意本地目录当作「U 盘根目录」来演练目录结构
    if (-not [string]::IsNullOrWhiteSpace($ForceUsbRoot)) {
        $root = [System.IO.Path]::GetFullPath($ForceUsbRoot).TrimEnd('\')
    }

    $selDrive  = Get-DriveInfo $full
    $selfDrive = Get-DriveInfo $SCRIPT_DIR
    $isUsb     = ($null -ne $selDrive -and [int]$selDrive.DriveType -eq 2) -or $ForceUsbLayout
    $selfOnUsb = ($null -ne $selfDrive -and [int]$selfDrive.DriveType -eq 2)
    $selfRoot  = [System.IO.Path]::GetPathRoot($SCRIPT_DIR).TrimEnd('\')
    $simSelf   = $false
    if ($ForceSelfOnUsb) { $selfOnUsb = $true; $selfRoot = $root; $simSelf = $true }

    if (-not $isUsb) {
        $p = Assert-SafePayloadDir $full
        if (-not $ReadOnly) { New-EmptyDir $p }
        return $p
    }

    if ($selfOnUsb -and ($selfRoot -ieq $root -or $ForceUsbLayout)) {
        # 本体已在该 U 盘：与自己同级的 Steam 文件夹，不重复复制本体
        $work = if ($simSelf) { Join-Path $root 'SteamClone' } else { $SCRIPT_DIR.TrimEnd('\') }
    } else {
        $work = Join-Path $root 'SteamClone'
        if (-not $ReadOnly -and $DeploySelf) { Copy-SelfToWorkspace $work }
    }
    if (-not $ReadOnly) { New-EmptyDir $work }
    $payload = Join-Path $work 'Steam'
    if (-not $ReadOnly) { New-EmptyDir $payload }
    return $payload
}

function Load-Settings {
    if (-not (Test-Path -LiteralPath $SETTINGS_PATH -PathType Leaf)) { return }
    try {
        $s = Get-Content -LiteralPath $SETTINGS_PATH -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($s -and $s.payloadDir) {
            $p = [string]$s.payloadDir
            if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $SCRIPT_DIR $p }
            # U 盘已拔出或盘符变化时，不再使用失效的绝对路径，避免误写其他磁盘
            if ([System.IO.Path]::IsPathRooted($p) -and -not (Test-Path -LiteralPath $p -PathType Container)) {
                throw "上次保存的快照目录已不可访问：$p"
            }
            Set-PayloadDir $p
        }
    } catch {
        Write-Log "已忽略不安全的快照位置设置，改用默认位置：$($_.Exception.Message)" 'WARN'
        Set-PayloadDir (Join-Path $SCRIPT_DIR 'Steam') -SkipSafetyCheck
        Save-Settings
    }
}

function Save-Settings {
    $rel = $script:PayloadDir
    if ($rel.StartsWith($SCRIPT_DIR, [StringComparison]::OrdinalIgnoreCase)) {
        $rel = $rel.Substring($SCRIPT_DIR.Length).TrimStart('\')
        if ([string]::IsNullOrWhiteSpace($rel)) { $rel = 'Steam' }
    }
    try {
        $json = @{ payloadDir = $rel } | ConvertTo-Json
        [System.IO.File]::WriteAllText($SETTINGS_PATH, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch { }
}

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    if ($script:ConsoleMode) { Write-Host $line }
    if ($null -ne $script:UiLogBox) {
        $box = $script:UiLogBox
        try {
            $box.AppendText($line + [Environment]::NewLine)
            if ($box.Lines.Count -gt 400) {
                $box.ReadOnly = $false
                $box.Select(0, $box.Text.Length)
                $box.SelectedText = ''
                $box.ReadOnly = $true
            }
            $box.ScrollToCaret()
        } catch { }
    }
    if ($null -ne $script:UiProgressBar) {
        try { [System.Windows.Forms.Application]::DoEvents() } catch { }
    }
}

function Set-Status {
    param([string]$Text)
    if ($null -ne $script:UiStatusLabel) {
        try {
            $script:UiStatusLabel.Text = $Text
            [System.Windows.Forms.Application]::DoEvents()
        } catch { }
    }
    if ($script:ConsoleMode) { Write-Host "  -> $Text" }
}

function Set-Progress {
    param([int]$Value, [int]$Maximum = 100)
    if ($null -ne $script:UiProgressBar -and $Maximum -gt 0) {
        $bar = $script:UiProgressBar
        if ($bar.Maximum -ne $Maximum) { $bar.Maximum = $Maximum }
        $bar.Value = [Math]::Min([Math]::Max($Value, 0), $Maximum)
    }
}

function Test-Cancel {
    if ($script:CancelRequested) { throw '用户已取消操作' }
}

function ConvertTo-SlashPath {
    param([string]$Path)
    return ($Path -replace '\\', '/').TrimEnd('/')
}

function Format-Size {
    param([double]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} KB' -f ($Bytes / 1KB)) }
    return ('{0} B' -f [int64]$Bytes)
}

function Format-Date {
    param($Value)
    if ($null -eq $Value) { return '—' }
    try { return ([DateTime]$Value).ToString('yyyy-MM-dd HH:mm') } catch { return '—' }
}

function Get-FileSha256 {
    param([string]$Path)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        try {
            $hash = $sha.ComputeHash($fs)
            return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        } finally { $fs.Dispose() }
    } finally { $sha.Dispose() }
}

function Get-DriveInfo {
    param([string]$Path)
    $root = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($Path))
    if (-not $root) { return $null }
    $letter = $root.TrimEnd('\')
    $info = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$letter'" -ErrorAction SilentlyContinue
    $fs = if ($info) { [string]$info.FileSystem } else { 'UNKNOWN' }
    $type = if ($info) { [int]$info.DriveType } else { -1 }
    $free = [long]0
    try { $free = (New-Object System.IO.DriveInfo($letter)).AvailableFreeSpace } catch { }
    return [pscustomobject]@{ Root = $root; FileSystem = $fs; DriveType = $type; FreeBytes = $free }
}

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-ExcludedRelativePath {
    param([string]$RelPath)
    $parts = $RelPath -split '\\'
    foreach ($p in $parts) {
        if ($ExcludedAnyDirs -contains $p.ToLowerInvariant()) { return $true }
    }
    $name = $parts[-1].ToLowerInvariant()
    if ($ExcludedFileNames -contains $name) { return $true }
    foreach ($pat in $ExcludedFilePatterns) {
        if ($name -like $pat) { return $true }
    }
    return $false
}

function Test-ValidSteamDir {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    if (-not (Test-Path -LiteralPath (Join-Path $Path 'steam.exe') -PathType Leaf)) { return $false }
    $markers = @(
        'package\steam_client_win32.manifest',
        'package\steam_client_win64.manifest',
        'steamclient.dll',
        'steamclient64.dll'
    )
    foreach ($m in $markers) {
        if (Test-Path -LiteralPath (Join-Path $Path $m)) { return $true }
    }
    return $false
}

function Get-SteamVersion {
    param([string]$SteamDir)
    try {
        $k = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Steam' -ErrorAction Stop
        if ($k.DisplayVersion) { return [string]$k.DisplayVersion }
    } catch { }
    try {
        $vi = (Get-Item -LiteralPath (Join-Path $SteamDir 'steam.exe')).VersionInfo
        if ($vi.FileVersion) { return [string]$vi.FileVersion }
    } catch { }
    return '未知'
}

function Find-SteamInstalls {
    <# 借鉴 MIT 项目 Zucker-jex/SteamMigrator 的多来源定位思路 #>
    $candidates = New-Object System.Collections.Generic.List[string]
    $regPaths = @(
        @{ Hive = 'HKCU:\Software\Valve\Steam'; Name = 'SteamPath' },
        @{ Hive = 'HKCU:\Software\Valve\Steam'; Name = 'SteamExe' },
        @{ Hive = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'; Name = 'InstallPath' },
        @{ Hive = 'HKLM:\SOFTWARE\Valve\Steam'; Name = 'InstallPath' }
    )
    foreach ($r in $regPaths) {
        try {
            $v = (Get-ItemProperty -LiteralPath $r.Hive -Name $r.Name -ErrorAction Stop).$($r.Name)
            if ($v) {
                if ($r.Name -eq 'SteamExe') { $v = Split-Path -Parent $v }
                $candidates.Add([string]$v)
            }
        } catch { }
    }
    foreach ($drive in (Get-PSDrive -PSProvider FileSystem)) {
        $root = $drive.Root
        foreach ($sub in @('Steam', 'Program Files\Steam', 'Program Files (x86)\Steam', 'Games\Steam', 'SteamClient')) {
            $candidates.Add((Join-Path $root $sub))
        }
    }
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($c in $candidates) {
        try { $full = [System.IO.Path]::GetFullPath($c) } catch { continue }
        if ($found -contains $full) { continue }
        if (Test-ValidSteamDir $full) { $found.Add($full) }
    }
    return $found.ToArray()
}

function Get-SteamClientFiles {
    <# 生成客户端文件清单（相对路径 + 字节数 + 修改日期）。不含账号、存档、日志与缓存。 #>
    param(
        [Parameter(Mandatory)][string]$Root,
        [bool]$IncludeGames = $false
    )
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
    $result = New-Object System.Collections.Generic.List[object]

    function Add-File {
        param([string]$FullPath)
        $rel = $FullPath.Substring($rootFull.Length).TrimStart('\')
        if (Test-ExcludedRelativePath $rel) { return }
        try {
            $fi = Get-Item -LiteralPath $FullPath -Force
            $result.Add([pscustomobject]@{
                Rel = $rel; Full = $FullPath; Size = [long]$fi.Length
                ModifiedUtc = $fi.LastWriteTimeUtc
            })
        } catch { }
    }

    function Walk-Dir {
        param([string]$Dir)
        foreach ($f in [System.IO.Directory]::EnumerateFiles($Dir)) { Add-File $f }
        foreach ($d in [System.IO.Directory]::EnumerateDirectories($Dir)) {
            $name = (Split-Path $d -Leaf).ToLowerInvariant()
            if ($ExcludedAnyDirs -contains $name) { continue }
            try { Walk-Dir $d } catch { Write-Log "跳过无法读取的目录: $d" 'WARN' }
        }
    }

    foreach ($f in [System.IO.Directory]::EnumerateFiles($rootFull)) { Add-File $f }
    foreach ($d in [System.IO.Directory]::EnumerateDirectories($rootFull)) {
        $name = (Split-Path $d -Leaf).ToLowerInvariant()
        if ($ExcludedRootDirs -contains $name) { continue }
        if ($name -eq 'steamapps') {
            foreach ($child in [System.IO.Directory]::EnumerateDirectories($d)) {
                $cname = (Split-Path $child -Leaf).ToLowerInvariant()
                if ($cname -eq 'sourcemods') { Walk-Dir $child }
                elseif ($IncludeGames -and $cname -eq 'common') { Walk-Dir $child }
            }
            foreach ($f in [System.IO.Directory]::EnumerateFiles($d)) {
                $fname = (Split-Path $f -Leaf).ToLowerInvariant()
                if ($IncludeGames -and $fname -like 'appmanifest_*.acf') { Add-File $f }
            }
        } else {
            try { Walk-Dir $d } catch { Write-Log "跳过无法读取的目录: $d" 'WARN' }
        }
    }
    return $result.ToArray()
}

function Load-Manifest {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try {
        return (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        Write-Log "清单文件读取失败，将按完整复制处理: $($_.Exception.Message)" 'WARN'
        return $null
    }
}

function ConvertTo-FileMap {
    param($Manifest)
    $map = @{}
    if ($null -eq $Manifest -or $null -eq $Manifest.files) { return $map }
    foreach ($prop in $Manifest.files.PSObject.Properties) {
        $map[$prop.Name.ToLowerInvariant()] = $prop.Value
    }
    return $map
}

function Save-Manifest {
    param(
        [string]$Path, [string]$SourceVersion, [bool]$IncludeGames,
        [hashtable]$FileMap, [long]$TotalBytes, [string]$LatestFileDate
    )
    $data = [ordered]@{
        app            = 'SteamClonePortable'
        schema         = 2
        exportedAt     = (Get-Date).ToString('o')
        sourceVersion  = $SourceVersion
        latestFileDate = $LatestFileDate
        includeGames   = $IncludeGames
        fileCount      = $FileMap.Count
        totalBytes     = $TotalBytes
        files          = $FileMap
    }
    $json = $data | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-Fat32LargeFile {
    param([object]$Drive, [object[]]$Files)
    if ($null -eq $Drive -or $Drive.FileSystem -ne 'FAT32') { return }
    $big = @($Files | Where-Object { $_.Size -gt 4GB } | Select-Object -First 3)
    if ($big.Count -gt 0) {
        $desc = ($big | ForEach-Object { $_.Rel + ' (' + (Format-Size $_.Size) + ')' }) -join '; '
        throw ("目标磁盘为 FAT32，不支持超过 4GB 的单个文件：$desc。请改用 exFAT 或 NTFS 磁盘。")
    }
}

function New-EmptyDir {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $Path -Force)
    }
}

function Get-SelfSizeBytes {
    <# 一份程序本体的总字节数（exe 模式为 exe 自身，否则为那几个源码文件） #>
    if ($script:LauncherExe) {
        try { return [long](Get-Item -LiteralPath $script:LauncherExe -Force).Length } catch { return [long]0 }
    }
    $sum = [long]0
    foreach ($n in $SELF_FILES) {
        $p = Join-Path $SCRIPT_DIR $n
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            try { $sum += [long](Get-Item -LiteralPath $p -Force).Length } catch { }
        }
    }
    return $sum
}

function Get-EstimatedSize {
    <# 预计打包体积 = 需要复制的客户端文件 + 可能复制的一份程序本体 #>
    param([string]$Source, [bool]$IncludeGames = $false)
    $key = ("$Source|$IncludeGames").ToLowerInvariant()
    if ($script:SizeCache.ContainsKey($key)) { return $script:SizeCache[$key] }
    $files = @(Get-SteamClientFiles -Root $Source -IncludeGames $IncludeGames)
    $clientBytes = [long](($files | Measure-Object -Property Size -Sum).Sum)
    $selfBytes = Get-SelfSizeBytes
    $r = [pscustomobject]@{
        ClientBytes = $clientBytes
        SelfBytes   = $selfBytes
        FileCount   = $files.Count
        TotalBytes  = $clientBytes + $selfBytes
    }
    $script:SizeCache[$key] = $r
    return $r
}

# ---------- 克隆/复制（源电脑 -> U 盘快照目录） ----------
function Export-SteamPayload {
    param(
        [Parameter(Mandatory)][string]$Source,
        [string]$PayloadDir = $script:PayloadDir,
        [bool]$IncludeGames = $false,
        [bool]$MakeHash = $true,
        [bool]$ForceFullCopy = $false,
        [bool]$RequireSteamClosed = $true
    )
    $script:CancelRequested = $false
    if (-not (Test-ValidSteamDir $Source)) {
        throw "不是有效的 Steam 客户端目录（未找到 steam.exe 与客户端特征文件）：$Source"
    }
    if ($RequireSteamClosed -and (Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) {
        throw '检测到 Steam 正在运行。请先完全退出 Steam（包括右下角托盘图标），再执行复制，避免文件占用或复制到一半的更新状态。'
    }
    $Source     = [System.IO.Path]::GetFullPath($Source).TrimEnd('\')
    $PayloadDir = Assert-SafePayloadDir ([System.IO.Path]::GetFullPath($PayloadDir).TrimEnd('\'))
    $manifestFile = Join-Path $PayloadDir 'SteamClone.manifest.json'
    $infoFile     = Join-Path $PayloadDir 'SteamClone-Info.txt'

    Write-Log "开始扫描客户端目录：$Source"
    $files = @(Get-SteamClientFiles -Root $Source -IncludeGames $IncludeGames)
    if ($files.Count -eq 0) { throw '未筛选到任何客户端文件，请检查所选目录。' }
    $totalBytes = [long](($files | Measure-Object -Property Size -Sum).Sum)
    $latestDate = (($files | Measure-Object -Property ModifiedUtc -Maximum).Maximum).ToString('o')
    Write-Log ("筛选完成：{0} 个文件，共 {1}，客户端文件最新日期 {2}" -f $files.Count, (Format-Size $totalBytes), (Format-Date $latestDate))
    if ($IncludeGames) { Write-Log '已勾选包含已安装游戏，体量可能非常大，请耐心等待。' 'WARN' }
    if ($ForceFullCopy) { Write-Log '已选择强制完整重新复制，将忽略现有快照逐文件重拷。' 'WARN' }

    New-EmptyDir $PayloadDir
    $drive = Get-DriveInfo $PayloadDir
    if ($null -ne $drive -and $drive.FreeBytes -lt $totalBytes) {
        throw ("U 盘/目标目录所在磁盘空间不足：需要 {0}，可用 {1}" -f (Format-Size $totalBytes), (Format-Size $drive.FreeBytes))
    }
    Test-Fat32LargeFile -Drive $drive -Files $files

    $oldMap  = ConvertTo-FileMap (Load-Manifest $manifestFile)   # 仅用于判定「本工具上次写过哪些文件」
    $copyMap = if ($ForceFullCopy) { @{} } else { $oldMap }        # 增量比对用的旧清单
    $newMap = @{}
    $copied = 0; $skipped = 0; $failed = 0; $doneBytes = [long]0
    Set-Progress 0 $files.Count

    for ($i = 0; $i -lt $files.Count; $i++) {
        Test-Cancel
        $f = $files[$i]
        $rel = $f.Rel
        $dest = Join-Path $PayloadDir $rel
        $parent = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-EmptyDir $parent }
        $needCopy = $true
        $hash = ''
        $key = $rel.ToLowerInvariant()
        $oldEntry = if ($copyMap.ContainsKey($key)) { $copyMap[$key] } else { $null }

        if (-not $ForceFullCopy -and (Test-Path -LiteralPath $dest -PathType Leaf)) {
            $di = Get-Item -LiteralPath $dest -Force
            $timeOk = [Math]::Abs(($di.LastWriteTimeUtc - $f.ModifiedUtc).TotalSeconds) -le 3
            if ($di.Length -eq $f.Size -and $timeOk -and $oldEntry -and $oldEntry.size -eq $f.Size -and $oldEntry.sha256) {
                $needCopy = $false
                $hash = [string]$oldEntry.sha256
                $skipped++
            }
        }
        if ($needCopy) {
            try {
                Copy-Item -LiteralPath $f.Full -Destination $dest -Force
                $copied++
            } catch {
                $failed++
                Write-Log ("复制失败: {0} ({1})" -f $rel, $_.Exception.Message) 'ERROR'
                continue
            }
            if ($MakeHash -and $f.Size -le 300MB) {
                try { $hash = Get-FileSha256 $dest } catch { $hash = '' }
            }
        }
        $newMap[$key] = [ordered]@{ rel = $rel; size = [long]$f.Size; sha256 = [string]$hash }
        $doneBytes += $f.Size
        if (($i % 12) -eq 0 -or $i -eq ($files.Count - 1)) {
            Set-Progress ($i + 1) $files.Count
            Set-Status ("复制中 {0}/{1} · 已跳过 {2} · {3}" -f ($i + 1), $files.Count, $skipped, (Format-Size $doneBytes))
        }
    }

    # ---- 失效旧文件清理 ----
    # 严格只作用于快照目录（Steam 文件夹）内、且「上一次清单由本工具记录过」的文件。
    # 不再枚举整个目录删除非清单文件，也不永久删除：旧文件搬移到同级 _SteamClone_Old 备份目录。
    $keep = @{}
    foreach ($k in $newMap.Keys) { $keep[$k] = $true }
    $removed = 0
    $trashRoot = Join-Path (Split-Path -Parent $PayloadDir) '_SteamClone_Old'
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    foreach ($k in $oldMap.Keys) {
        if ($keep.ContainsKey($k)) { continue }
        $rel = [string]($oldMap[$k].rel)
        if ([string]::IsNullOrWhiteSpace($rel)) { $rel = $k }
        $full = [System.IO.Path]::GetFullPath((Join-Path $PayloadDir $rel))
        if (-not $full.StartsWith($PayloadDir + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
        if (Test-ExcludedRelativePath $rel) { continue }
        try {
            $dest = Join-Path (Join-Path $trashRoot $stamp) $rel
            New-EmptyDir (Split-Path -Parent $dest)
            if (Test-Path -LiteralPath $dest -PathType Leaf) { [System.IO.File]::Delete($dest) }
            [System.IO.File]::Move($full, $dest)
            $removed++
        } catch { Write-Log ("旧文件搬移失败（已保留原文件）：{0} ({1})" -f $rel, $_.Exception.Message) 'WARN' }
    }
    if ($removed -gt 0) { Write-Log "已将 $removed 个失效旧文件移入备份目录（不永久删除）：$trashRoot\$stamp" }
    # 只清理快照目录内因搬移而变空的目录，绝不触碰备份目录
    $dirs = @([System.IO.Directory]::EnumerateDirectories($PayloadDir, '*', [System.IO.SearchOption]::AllDirectories)) |
            Sort-Object { $_.Length } -Descending
    foreach ($d in $dirs) {
        $rel = $d.Substring($PayloadDir.Length).TrimStart('\')
        if (Test-ExcludedRelativePath $rel) { continue }
        try {
            $en = [System.IO.Directory]::EnumerateFileSystemEntries($d).GetEnumerator()
            if (-not $en.MoveNext()) { [System.IO.Directory]::Delete($d) }
        } catch { }
    }

    $version = Get-SteamVersion $Source
    Save-Manifest -Path $manifestFile -SourceVersion $version -IncludeGames $IncludeGames -FileMap $newMap -TotalBytes $totalBytes -LatestFileDate $latestDate
    $info = @"
SteamClonePortable 客户端快照
复制日期   : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
客户端版本 : $version
客户端文件最新日期 : $(Format-Date $latestDate)
文件数量   : $($newMap.Count)
总大小     : $(Format-Size $totalBytes)
包含游戏   : $(if ($IncludeGames) { '是' } else { '否（仅客户端）' })
隐私说明   : 未包含 userdata、config、logs、dumps、appcache 及任何账号/登录信息
"@
    [System.IO.File]::WriteAllText($infoFile, $info, (New-Object System.Text.UTF8Encoding($false)))
    Set-Progress 100 100
    Write-Log ("复制完成：新增/更新 {0} 个，跳过 {1} 个，清理旧文件 {2} 个，失败 {3} 个" -f $copied, $skipped, $removed, $failed)
    return [pscustomobject]@{ Copied=$copied; Skipped=$skipped; Removed=$removed; Failed=$failed; Version=$version; TotalBytes=$totalBytes; LatestFileDate=$latestDate }
}

# ---------- 完整性校验 ----------
function Test-PayloadIntegrity {
    param([string]$PayloadDir = $script:PayloadDir, [string]$ManifestFile = $script:ManifestPath)
    $m = Load-Manifest $ManifestFile
    if (-not $m) { throw '未找到清单文件，请先执行「克隆 / 复制」。' }
    $map = ConvertTo-FileMap $m
    $bad = New-Object System.Collections.Generic.List[string]
    $i = 0
    Set-Progress 0 $map.Count
    foreach ($kv in $map.GetEnumerator()) {
        Test-Cancel
        $rel = $kv.Value.rel
        $p = Join-Path $PayloadDir $rel
        $ok = Test-Path -LiteralPath $p -PathType Leaf
        if ($ok) {
            $item = Get-Item -LiteralPath $p -Force
            if ($item.Length -ne [long]$kv.Value.size) { $ok = $false }
            elseif ($kv.Value.sha256 -and $item.Length -le 300MB) {
                if ((Get-FileSha256 $p) -ne [string]$kv.Value.sha256) { $ok = $false }
            }
        }
        if (-not $ok) { $bad.Add($rel) }
        $i++
        if (($i % 25) -eq 0 -or $i -eq $map.Count) {
            Set-Progress $i $map.Count
            Set-Status ("校验中 {0}/{1} · 异常 {2}" -f $i, $map.Count, $bad.Count)
        }
    }
    Write-Log ("校验完成：{0} 个文件，异常 {1} 个" -f $map.Count, $bad.Count)
    if ($bad.Count -gt 0) {
        Write-Log ('异常示例: ' + (($bad | Select-Object -First 5) -join '; ')) 'WARN'
    }
    return [pscustomobject]@{ Total=$map.Count; Bad=$bad.Count; BadFiles=$bad.ToArray() }
}

# ---------- 注册表与快捷方式 ----------
function Backup-SteamRegistry {
    $dir = Join-Path $LOG_DIR 'backup'
    New-EmptyDir $dir
    $file = Join-Path $dir ('HKCU-Steam-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.reg')
    try {
        & reg.exe export 'HKCU\Software\Valve\Steam' $file /y | Out-Null
        if (Test-Path -LiteralPath $file) { Write-Log "已备份原有 HKCU Steam 注册表：$file" }
    } catch { Write-Log "注册表备份跳过：$($_.Exception.Message)" 'WARN' }
}

function Set-RegValue {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'String')
    if (-not (Test-Path -LiteralPath $Path)) { [void](New-Item -Path $Path -Force) }
    if ([string]::IsNullOrEmpty($Name)) {
        Set-Item -LiteralPath $Path -Value $Value
    } else {
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    }
}

function Write-UninstallEntry {
    <# 按 Steam 官方卸载项格式写入；普通权限写 HKCU（当前用户可见），管理员写 HKLM（全机可见） #>
    param(
        [Parameter(Mandatory)][string]$Key,
        [string]$Target, [string]$SteamExe, [string]$Version
    )
    $icon = Join-Path $Target 'uninstall.exe'
    if (-not (Test-Path -LiteralPath $icon)) { $icon = $SteamExe }
    $sizeKb = 1387312
    try {
        $sum = (Get-ChildItem -LiteralPath $Target -Recurse -File -Force -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
        if ($sum -gt 0) { $sizeKb = [int][Math]::Min([Math]::Round($sum / 1KB), 4194303) }
    } catch { }
    $ver = $Version
    if (-not $ver -or $ver -eq '未知') {
        try { $ver = [string](Get-Item -LiteralPath $SteamExe).VersionInfo.FileVersion } catch { $ver = '1.0.0' }
    }
    Set-RegValue $Key 'DisplayName'     'Steam'
    Set-RegValue $Key 'DisplayVersion'  $ver
    Set-RegValue $Key 'Publisher'       'Valve Corporation'
    Set-RegValue $Key 'URLInfoAbout'    'http://www.steampowered.com/'
    Set-RegValue $Key 'HelpLink'        'http://support.steampowered.com/'
    Set-RegValue $Key 'DisplayIcon'     $icon
    Set-RegValue $Key 'UninstallString' "`"$icon`""
    Set-RegValue $Key 'InstallLocation' $Target
    Set-RegValue $Key 'InstallDate'     (Get-Date -Format 'yyyyMMdd')
    Set-RegValue $Key 'NoModify'        1 'DWord'
    Set-RegValue $Key 'NoRepair'        1 'DWord'
    Set-RegValue $Key 'EstimatedSize'   $sizeKb 'DWord'
}

function Write-SteamRegistry {
    param(
        [string]$Target, [string]$SteamExe, [string]$Version,
        [bool]$RegisterProtocol = $true, [bool]$RegisterUninstall = $true
    )
    $slashDir = ConvertTo-SlashPath $Target
    $slashExe = ConvertTo-SlashPath $SteamExe
    Backup-SteamRegistry

    $hkcu = 'HKCU:\Software\Valve\Steam'
    Set-RegValue $hkcu 'SteamPath' $slashDir
    Set-RegValue $hkcu 'SteamExe'   $slashExe
    Set-RegValue $hkcu 'Language'   'schinese'
    try { Remove-ItemProperty -LiteralPath $hkcu -Name 'AutoLoginUser' -ErrorAction SilentlyContinue } catch { }
    Write-Log '已写入 HKCU\Software\Valve\Steam（SteamPath / SteamExe）'

    if ($RegisterProtocol) {
        $cls = 'HKCU:\Software\Classes\steam'
        Set-RegValue $cls '' 'URL:steam protocol'
        Set-RegValue $cls 'URL Protocol' ''
        Set-RegValue (Join-Path $cls 'DefaultIcon') '' "`"$SteamExe`",0"
        Set-RegValue (Join-Path $cls 'Shell\Open\Command') '' "`"$SteamExe`" -- `"%1`""
        Write-Log '已注册 steam:// 协议（当前用户）'
    }

    # 卸载项必须写，否则「设置 → 应用」与控制面板/卸载工具里看不到 Steam。
    # 管理员优先写全机 HKLM；普通权限退而写当前用户 HKCU，两者都不会漏。
    if ($RegisterUninstall) {
        $hkcuU = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Steam'
        if (Test-IsAdmin) {
            $hklmU = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Steam'
            Write-UninstallEntry -Key $hklmU -Target $Target -SteamExe $SteamExe -Version $Version
            if (Test-Path -LiteralPath $hkcuU) {
                try { Remove-Item -LiteralPath $hkcuU -Recurse -Force; Write-Log '已移除旧的当前用户卸载项，避免应用列表重复显示' } catch { }
            }
            Write-Log '已写入全机卸载项（HKLM）：设置 → 应用、控制面板与卸载工具均可看到 Steam'
        } else {
            Write-UninstallEntry -Key $hkcuU -Target $Target -SteamExe $SteamExe -Version $Version
            Write-Log '已写入当前用户卸载项（HKCU）：设置 → 应用与卸载工具可见；若需全机可见，请点「以管理员运行」后重新安装' 'WARN'
        }
    }

    if (-not (Test-IsAdmin)) {
        Write-Log '当前非管理员：跳过 HKLM\Valve\Steam 安装信息（不影响 Steam 启动与登录）' 'WARN'
        return
    }
    $hklmV = 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam'
    Set-RegValue $hklmV 'InstallPath' $Target
    Set-RegValue $hklmV 'Language' 'schinese'
    Set-RegValue $hklmV 'Universe' 'Public'
    Set-RegValue $hklmV 'ClientLauncherType' 0 'DWord'
    if ($Version -and $Version -ne '未知') { Set-RegValue $hklmV 'Version' $Version }
    Write-Log '已写入 HKLM 安装信息'
}

function New-Shortcut {
    param([string]$LnkPath, [string]$SteamExe, [string]$WorkDir)
    $ws = New-Object -ComObject WScript.Shell
    try {
        $lnk = $ws.CreateShortcut($LnkPath)
        try {
            $lnk.TargetPath = $SteamExe
            $lnk.Arguments = ''
            $lnk.WorkingDirectory = $WorkDir
            $lnk.IconLocation = "$SteamExe,0"
            $lnk.Description = 'Steam'
            $lnk.Save()
        } finally {
            [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($lnk)
        }
    } finally {
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ws)
    }
}

function Rewrite-GameManifest {
    param([string]$Target, [string]$SteamExe)
    $apps = Join-Path $Target 'steamapps'
    if (-not (Test-Path -LiteralPath $apps -PathType Container)) { return }
    $slashExe = ConvertTo-SlashPath $SteamExe
    foreach ($acf in [System.IO.Directory]::EnumerateFiles($apps, 'appmanifest_*.acf')) {
        try {
            $txt = [System.IO.File]::ReadAllText($acf)
            $txt = [regex]::Replace($txt, '("LauncherPath"\s+")[^"]*(")', ('$1' + $slashExe.Replace('$', '$$') + '$2'))
            [System.IO.File]::WriteAllText($acf, $txt)
        } catch { Write-Log "更新 ACF 失败: $acf" 'WARN' }
    }
    $vdf = @"
"libraryfolders"
{
	"0"
	{
		"path"		"$($Target.Replace('\', '\\'))"
		"label"		""
		"contentid"		"0"
		"totalsize"		"0"
		"update_clean_bytes_tally"		"0"
		"time_last_update_verified"		"0"
		"apps"
		{
		}
	}
}
"@
    [System.IO.File]::WriteAllText((Join-Path $apps 'libraryfolders.vdf'), $vdf, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------- 安装（U 盘快照 -> 新电脑） ----------
function Install-SteamPayload {
    param(
        [Parameter(Mandatory)][string]$Target,
        [string]$PayloadDir = $script:PayloadDir,
        [string]$ManifestFile = $script:ManifestPath,
        [bool]$CreateDesktop = $true,
        [bool]$CreateStartMenu = $true,
        [bool]$RegisterProtocol = $true,
        [bool]$RegisterUninstall = $true,
        [bool]$LaunchAfter = $false,
        [bool]$SystemIntegration = $true
    )
    $script:CancelRequested = $false
    $PayloadDir = [System.IO.Path]::GetFullPath($PayloadDir).TrimEnd('\')
    if (-not (Test-Path -LiteralPath (Join-Path $PayloadDir 'steam.exe') -PathType Leaf)) {
        throw "在快照目录中未找到 steam.exe，请先在已安装 Steam 的电脑上执行「克隆 / 复制」：`n$PayloadDir"
    }
    $Target = [System.IO.Path]::GetFullPath($Target).TrimEnd('\')
    if ($Target.StartsWith($PayloadDir, [StringComparison]::OrdinalIgnoreCase)) {
        throw '安装目标不能位于 U 盘快照目录内部，请选择本机磁盘上的目录（如 C:\Program Files (x86)\Steam 或 D:\Steam）。'
    }
    if ([System.IO.Path]::GetPathRoot($Target) -eq $Target) {
        throw '请选择一个具体的文件夹，而不是整个磁盘根目录。'
    }
    $drive = Get-DriveInfo $Target
    if ($null -ne $drive -and $drive.DriveType -eq 2) {
        Write-Log '目标位于可移动磁盘：Steam 官方不推荐安装在外置盘上，速度较慢且盘符变化可能影响游戏库。' 'WARN'
    }
    $manifest = Load-Manifest $ManifestFile
    $map = ConvertTo-FileMap $manifest
    $files = @(Get-SteamClientFiles -Root $PayloadDir -IncludeGames ($null -ne $manifest -and $manifest.includeGames))
    if ($files.Count -eq 0) { throw '快照目录为空或结构异常。' }
    $totalBytes = [long](($files | Measure-Object -Property Size -Sum).Sum)
    if ($null -ne $drive -and $drive.FreeBytes -lt $totalBytes) {
        throw ("目标磁盘空间不足：需要 {0}，可用 {1}" -f (Format-Size $totalBytes), (Format-Size $drive.FreeBytes))
    }
    Test-Fat32LargeFile -Drive $drive -Files $files

    if (Test-Path -LiteralPath $Target -PathType Container) {
        if (-not (Test-Path -LiteralPath (Join-Path $Target 'steam.exe') -PathType Leaf)) {
            $ans = [System.Windows.Forms.MessageBox]::Show(
                "目标目录已存在且不是 Steam 客户端：`n$Target`n`n是否继续把客户端文件复制进去？",
                $APP_TITLE, [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { throw '用户已取消安装。' }
        }
    }
    New-EmptyDir $Target
    Write-Log ("开始安装到：$Target（{0} 个文件，{1}）" -f $files.Count, (Format-Size $totalBytes))

    $copied = 0; $skipped = 0; $failed = 0; $doneBytes = [long]0
    Set-Progress 0 $files.Count
    for ($i = 0; $i -lt $files.Count; $i++) {
        Test-Cancel
        $f = $files[$i]
        $dest = Join-Path $Target $f.Rel
        $parent = Split-Path -Parent $dest
        if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-EmptyDir $parent }
        $needCopy = $true
        $entry = $null
        $key = $f.Rel.ToLowerInvariant()
        if ($map.ContainsKey($key)) { $entry = $map[$key] }
        if (Test-Path -LiteralPath $dest -PathType Leaf) {
            $di = Get-Item -LiteralPath $dest -Force
            if ($di.Length -eq $f.Size) {
                $hashOk = $true
                if ($entry -and $entry.sha256 -and $f.Size -le 300MB) {
                    $hashOk = ((Get-FileSha256 $dest) -eq [string]$entry.sha256)
                } else {
                    $hashOk = [Math]::Abs(($di.LastWriteTimeUtc - $f.ModifiedUtc).TotalSeconds) -le 3
                }
                if ($hashOk) { $needCopy = $false; $skipped++ }
            }
        }
        if ($needCopy) {
            try {
                Copy-Item -LiteralPath $f.Full -Destination $dest -Force
                $copied++
            } catch {
                $failed++
                Write-Log ("复制失败: {0} ({1})" -f $f.Rel, $_.Exception.Message) 'ERROR'
                continue
            }
        }
        $doneBytes += $f.Size
        if (($i % 12) -eq 0 -or $i -eq ($files.Count - 1)) {
            Set-Progress ($i + 1) $files.Count
            Set-Status ("安装中 {0}/{1} · 已跳过 {2} · {3}" -f ($i + 1), $files.Count, $skipped, (Format-Size $doneBytes))
        }
    }
    if ($failed -gt 0) { throw "复制过程中有 $failed 个文件失败，请检查权限/杀毒软件后重试。" }

    New-EmptyDir (Join-Path $Target 'config')
    New-EmptyDir (Join-Path $Target 'steamapps\common')
    $steamExe = Join-Path $Target 'steam.exe'
    if ($null -ne $manifest -and $manifest.includeGames) { Rewrite-GameManifest -Target $Target -SteamExe $steamExe }

    $version = if ($manifest) { [string]$manifest.sourceVersion } else { '未知' }
    if ($SystemIntegration) {
        Write-SteamRegistry -Target $Target -SteamExe $steamExe -Version $version -RegisterProtocol $RegisterProtocol -RegisterUninstall $RegisterUninstall
        if ($CreateDesktop) {
            $desktop = [Environment]::GetFolderPath('Desktop')
            New-Shortcut -LnkPath (Join-Path $desktop 'Steam.lnk') -SteamExe $steamExe -WorkDir $Target
            Write-Log "已创建桌面快捷方式：$desktop\Steam.lnk"
        }
        if ($CreateStartMenu) {
            $sm = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
            New-EmptyDir $sm
            New-Shortcut -LnkPath (Join-Path $sm 'Steam.lnk') -SteamExe $steamExe -WorkDir $Target
            Write-Log '已创建开始菜单快捷方式'
        }
    } else {
        Write-Log '已跳过注册表与快捷方式集成（仅复制模式）' 'WARN'
    }

    Set-Progress 100 100
    Write-Log ("安装完成：新增/更新 {0} 个，跳过 {1} 个，目标 {2}" -f $copied, $skipped, $Target)
    if ($LaunchAfter) {
        Start-Process -FilePath $steamExe
        Write-Log '已启动 Steam'
    }
    return [pscustomobject]@{ Copied=$copied; Skipped=$skipped; Target=$Target }
}

function Get-DefaultInstallPath {
    $pf = ${env:ProgramFiles(x86)}
    if ($pf) {
        $cand = Join-Path $pf 'Steam'
        if (Test-Path -LiteralPath (Join-Path $cand 'steam.exe')) { return $cand }
        if (Test-IsAdmin) { return $cand }
    }
    foreach ($d in @('C:\Steam', 'D:\Steam', 'D:\Program Files\Steam', 'E:\Steam')) {
        if (Test-Path -LiteralPath ([System.IO.Path]::GetPathRoot($d))) { return $d }
    }
    return (Join-Path $env:USERPROFILE 'Steam')
}

# ================= GUI =================
function New-Label {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W = 300, [int]$H = 24, [bool]$Bold = $false)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text; $l.Location = New-Object System.Drawing.Point($X, $Y)
    $l.Size = New-Object System.Drawing.Size($W, $H)
    if ($Bold) { $l.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold) }
    $Parent.Controls.Add($l)
    return $l
}

function New-Button {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W = 110, [int]$H = 32, [bool]$Primary = $false)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text; $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size = New-Object System.Drawing.Size($W, $H)
    if ($Primary) {
        $b.BackColor = [System.Drawing.Color]::FromArgb(23, 101, 210)
        $b.ForeColor = [System.Drawing.Color]::White
        $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $b.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9, [System.Drawing.FontStyle]::Bold)
    }
    $Parent.Controls.Add($b)
    return $b
}

function New-CheckBox {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W = 360, [bool]$Checked = $true)
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $Text; $c.Location = New-Object System.Drawing.Point($X, $Y)
    $c.Size = New-Object System.Drawing.Size($W, 24)
    $c.Checked = $Checked
    $Parent.Controls.Add($c)
    return $c
}

function New-TextBox {
    param($Parent, [string]$Text = '', [int]$X, [int]$Y, [int]$W = 500, [int]$H = 26)
    $t = New-Object System.Windows.Forms.TextBox
    $t.Text = $Text; $t.Location = New-Object System.Drawing.Point($X, $Y)
    $t.Size = New-Object System.Drawing.Size($W, $H)
    $Parent.Controls.Add($t)
    return $t
}

function Run-GuiAction {
    param([scriptblock]$Action, [string]$SuccessMessage)
    try {
        & $Action | Out-Null
        if ($SuccessMessage) { [System.Windows.Forms.MessageBox]::Show($SuccessMessage, $APP_TITLE, 'OK', 'Information') }
    } catch {
        Write-Log ($_.Exception.Message) 'ERROR'
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "$APP_TITLE - 操作未完成", 'OK', 'Error')
    } finally {
        Set-Status '就绪'
    }
}

function Show-MainForm {
    param([switch]$SmokeTest, [string]$ScreenshotPath, [string]$StartSection = 'clone')
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [void][System.Windows.Forms.Application]::EnableVisualStyles()
    [System.Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)

    # 全局异常捕获：把堆栈写入日志，避免不友好的默认错误框
    $script:ErrorLogPath = Join-Path $LOG_DIR 'error.log'
    New-EmptyDir $LOG_DIR
    [System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)
    $exHandler = [System.Threading.ThreadExceptionEventHandler]{
        param($sender, $e)
        $detail = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $e.Exception.ToString()
        try { [System.IO.File]::AppendAllText($script:ErrorLogPath, $detail + [Environment]::NewLine) } catch { }
        try {
            [System.Windows.Forms.MessageBox]::Show(
                "程序遇到问题：$($e.Exception.Message)`n`n详细堆栈已写入：`n$script:ErrorLogPath",
                "$APP_TITLE - 异常", 'OK', 'Error')
        } catch { }
    }
    [System.Windows.Forms.Application]::add_ThreadException($exHandler)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "$APP_TITLE v$APP_VERSION  ·  U 盘便携 / 免安装"
    $form.Size = New-Object System.Drawing.Size(970, 800)
    $form.MinimumSize = New-Object System.Drawing.Size(920, 720)
    $form.StartPosition = 'CenterScreen'
    $form.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
    $form.BackColor = [System.Drawing.Color]::FromArgb(240, 244, 249)

    # 顶部横幅
    $banner = New-Object System.Windows.Forms.Panel
    $banner.Dock = 'Top'; $banner.Height = 62
    # 仅顶部介绍横幅使用绿色背景，其余配色保持原样
    $banner.BackColor = [System.Drawing.Color]::FromArgb(24, 138, 88)
    $form.Controls.Add($banner)
    $titleLbl = New-Label $banner "$APP_TITLE  v$APP_VERSION" 18 8 500 30 $true
    $titleLbl.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 15, [System.Drawing.FontStyle]::Bold)
    $titleLbl.ForeColor = [System.Drawing.Color]::White
    $subLbl = New-Label $banner 'U 盘便携 · 剔除个人信息 · 增量更新 · 新电脑免下载安装 Steam 客户端' 18 36 760 22
    $subLbl.ForeColor = [System.Drawing.Color]::FromArgb(220, 235, 255)
    $adminLbl = New-Object System.Windows.Forms.Label
    $adminLbl.Location = New-Object System.Drawing.Point(770, 10)
    $adminLbl.Size = New-Object System.Drawing.Size(175, 42)
    $adminLbl.ForeColor = [System.Drawing.Color]::White
    $adminLbl.TextAlign = 'MiddleRight'
    $banner.Controls.Add($adminLbl)
    $btnAdmin = New-Button $banner '以管理员运行' 790 18 145 28
    $btnAdmin.Add_Click({
        if (Test-IsAdmin) {
            [System.Windows.Forms.MessageBox]::Show('当前已经以管理员权限运行。', $APP_TITLE, 'OK', 'Information')
            return
        }
        try {
            Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Elevated'
            )
        } catch { Write-Log "提权失败或已取消：$($_.Exception.Message)" 'WARN' }
    })

    # 底部状态栏
    $statusBar = New-Object System.Windows.Forms.Panel
    $statusBar.Dock = 'Bottom'; $statusBar.Height = 56
    $statusBar.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($statusBar)
    $statusLbl = New-Object System.Windows.Forms.Label
    $statusLbl.Text = '就绪'
    $statusLbl.Location = New-Object System.Drawing.Point(14, 6)
    $statusLbl.Size = New-Object System.Drawing.Size(740, 22)
    $statusBar.Controls.Add($statusLbl)
    $script:UiStatusLabel = $statusLbl
    $bar = New-Object System.Windows.Forms.ProgressBar
    $bar.Location = New-Object System.Drawing.Point(14, 30)
    $bar.Size = New-Object System.Drawing.Size(925, 16)
    $bar.Style = 'Continuous'
    $statusBar.Controls.Add($bar)
    $script:UiProgressBar = $bar
    $btnCancel = New-Button $statusBar '取消' 878 4 62 22
    $btnCancel.Add_Click({ $script:CancelRequested = $true; Set-Status '正在取消...' })

    # 两个显眼的大板块切换按钮
    $navBar = New-Object System.Windows.Forms.Panel
    $navBar.Dock = 'Top'; $navBar.Height = 52
    $navBar.BackColor = [System.Drawing.Color]::White
    $form.Controls.Add($navBar)
    $btnNavClone = New-Button $navBar '①  克隆 / 复制    在已装 Steam 的电脑上，把客户端复制到 U 盘' 12 8 460 36
    $btnNavInstall = New-Button $navBar '②  安装    在新电脑上，把 U 盘快照装到本机并创建图标' 482 8 460 36
    $btnNavClone.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnNavInstall.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnNavClone.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)
    $btnNavInstall.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)

    # 主内容容器：两个独立面板
    $main = New-Object System.Windows.Forms.Panel
    $main.Dock = 'Fill'
    $form.Controls.Add($main)
    $panelClone = New-Object System.Windows.Forms.Panel
    $panelClone.Dock = 'Fill'
    $panelInstall = New-Object System.Windows.Forms.Panel
    $panelInstall.Dock = 'Fill'
    $panelInstall.Visible = $false
    $main.Controls.Add($panelClone)
    $main.Controls.Add($panelInstall)

    function Set-ActiveSection {
        param([string]$Section)
        $isClone = ($Section -eq 'clone')
        $panelClone.Visible = $isClone
        $panelInstall.Visible = (-not $isClone)
        if ($isClone) {
            $btnNavClone.BackColor = [System.Drawing.Color]::FromArgb(23, 101, 210)
            $btnNavClone.ForeColor = [System.Drawing.Color]::White
            $btnNavInstall.BackColor = [System.Drawing.Color]::FromArgb(235, 239, 245)
            $btnNavInstall.ForeColor = [System.Drawing.Color]::FromArgb(70, 80, 95)
            if ($null -ne $script:UiLogBox) { $logGroup1.Controls.Add($script:UiLogBox); Resize-LogBox1 }
        } else {
            $btnNavInstall.BackColor = [System.Drawing.Color]::FromArgb(23, 101, 210)
            $btnNavInstall.ForeColor = [System.Drawing.Color]::White
            $btnNavClone.BackColor = [System.Drawing.Color]::FromArgb(235, 239, 245)
            $btnNavClone.ForeColor = [System.Drawing.Color]::FromArgb(70, 80, 95)
            if ($null -ne $script:UiLogBox) { $logGroup2.Controls.Add($script:UiLogBox); Resize-LogBox2 }
        }
    }
    $btnNavClone.Add_Click({ Set-ActiveSection 'clone' })
    $btnNavInstall.Add_Click({ Set-ActiveSection 'install' })

    # ===== 板块 ①：克隆 / 复制 =====
    $hdr1 = New-Object System.Windows.Forms.Panel
    $hdr1.Location = New-Object System.Drawing.Point(0, 0); $hdr1.Size = New-Object System.Drawing.Size(950, 38)
    $hdr1.BackColor = [System.Drawing.Color]::FromArgb(227, 237, 252)
    $panelClone.Controls.Add($hdr1)
    $h1 = New-Label $hdr1 '① 克隆 / 复制  —  在已安装 Steam 的电脑上，剔除个人信息后复制到 U 盘' 16 7 900 24 $true
    $h1.ForeColor = [System.Drawing.Color]::FromArgb(20, 70, 150)
    $h1.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)

    $g1 = New-Object System.Windows.Forms.GroupBox
    $g1.Text = 'Steam 客户端来源'
    $g1.Location = New-Object System.Drawing.Point(16, 46); $g1.Size = New-Object System.Drawing.Size(918, 118)
    $panelClone.Controls.Add($g1)
    [void](New-Label $g1 '已检测到的安装位置：' 14 22 170)
    $cmbSrc = New-Object System.Windows.Forms.ComboBox
    $cmbSrc.DropDownStyle = 'DropDown'
    $cmbSrc.Location = New-Object System.Drawing.Point(180, 18); $cmbSrc.Size = New-Object System.Drawing.Size(630, 26)
    $g1.Controls.Add($cmbSrc)
    $btnBrowseSrc = New-Button $g1 '浏览...' 820 18 84 28
    $btnBrowseSrc.Add_Click({
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = '选择已安装的 Steam 客户端文件夹（包含 steam.exe）'
        if ($d.ShowDialog($form) -eq 'OK') {
            $cmbSrc.Text = $d.SelectedPath
            $lblSrcInfo.Text = if (Test-ValidSteamDir $d.SelectedPath) { '✓ 有效的 Steam 客户端目录' } else { '✗ 未找到 steam.exe 或客户端特征文件' }
            Update-SizeEstimate
        }
    })
    $btnAuto = New-Button $g1 '自动搜索 Steam' 180 54 130 30 $true
    $btnAuto.Add_Click({
        Run-GuiAction -Action {
            Set-Status '正在搜索 Steam 安装目录...'
            $found = @(Find-SteamInstalls)
            $cmbSrc.Items.Clear()
            if ($found.Count -gt 0) {
                foreach ($p in $found) { [void]$cmbSrc.Items.Add($p) }
                $cmbSrc.SelectedIndex = 0
                $v = Get-SteamVersion $cmbSrc.Text
                $lblSrcInfo.Text = "✓ 找到 $($found.Count) 处安装 · 当前版本 $v · 客户端目录有效"
                Write-Log "自动搜索完成，找到 $($found.Count) 处：$($found -join ' | ')"
            } else {
                $lblSrcInfo.Text = '✗ 未自动找到 Steam，请点击「浏览...」手动选择'
                Write-Log '自动搜索未找到有效的 Steam 安装目录' 'WARN'
            }
            Update-SizeEstimate
        }
    })
    $lblSrcInfo = New-Label $g1 '点击「自动搜索 Steam」或手动选择目录。' 322 56 560 26
    [void](New-Label $g1 '源目录要求：包含 steam.exe 与 package\bin 等客户端文件。' 180 88 700 20)

    $gPay1 = New-Object System.Windows.Forms.GroupBox
    $gPay1.Text = '选择 U 盘（自动建立 SteamClone 工作区）'
    $gPay1.Location = New-Object System.Drawing.Point(16, 170); $gPay1.Size = New-Object System.Drawing.Size(918, 78)
    $panelClone.Controls.Add($gPay1)
    [void](New-Label $gPay1 '快照目录：' 14 24 90)
    $txtPayload = New-TextBox $gPay1 $script:PayloadDir 104 20 650 26
    $btnBrowsePay = New-Button $gPay1 '选择 U 盘...' 764 18 96 28
    $btnBrowsePay.Add_Click({
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = '选择 U 盘（或 U 盘内任意文件夹），将自动建立 SteamClone 工作区'
        $d.SelectedPath = $script:PayloadDir
        if ($d.ShowDialog($form) -eq 'OK') { Apply-PayloadDir $d.SelectedPath -DeployUsb }
    })
    $btnResetPay = New-Button $gPay1 '默认' 866 18 46 28
    $btnResetPay.Add_Click({ Apply-PayloadDir (Join-Path $SCRIPT_DIR 'Steam') })
    $lblUsbSpace = New-Label $gPay1 '选中 U 盘后：<盘>\SteamClone 放程序本体，<盘>\SteamClone\Steam 放客户端快照；本工具只写这两个文件夹。' 14 52 880 20

    $gSnap = New-Object System.Windows.Forms.GroupBox
    $gSnap.Text = '已复制到 U 盘的快照与文件日期'
    $gSnap.Location = New-Object System.Drawing.Point(16, 254); $gSnap.Size = New-Object System.Drawing.Size(918, 96)
    $panelClone.Controls.Add($gSnap)
    $lblSnapDate = New-Label $gSnap '快照日期：尚未复制' 14 20 470 22 $true
    $lblSnapDetail = New-Label $gSnap '已复制：— 个文件 · 总大小 — · 客户端版本 —' 14 44 470 22
    $lblSnapFiles = New-Label $gSnap '客户端文件最新日期：—' 14 68 470 22
    $lstRecent = New-Object System.Windows.Forms.ListBox
    $lstRecent.Location = New-Object System.Drawing.Point(500, 18); $lstRecent.Size = New-Object System.Drawing.Size(310, 68)
    $lstRecent.BorderStyle = 'FixedSingle'
    $gSnap.Controls.Add($lstRecent)
    $btnRefreshSnap = New-Button $gSnap '刷新状态' 820 38 84 28
    $btnRefreshSnap.Add_Click({ Refresh-SnapshotStats })

    $g2 = New-Object System.Windows.Forms.GroupBox
    $g2.Text = '复制选项'
    $g2.Location = New-Object System.Drawing.Point(16, 356); $g2.Size = New-Object System.Drawing.Size(918, 112)
    $panelClone.Controls.Add($g2)
    $chkGames = New-CheckBox $g2 '同时打包已安装游戏（steamapps\common + appmanifest，体积可能达数十 GB）' 16 18 860 $false
    $chkHash  = New-CheckBox $g2 '生成 SHA-256 校验清单（推荐，安装时可校验 U 盘文件完整性）' 16 42 860 $true
    $chkProc  = New-CheckBox $g2 '复制前检查 Steam 是否正在运行（强烈建议保持勾选）' 16 64 860 $true
    $lblSizeEstimate = New-Label $g2 '预计需要：尚未识别 Steam 安装位置' 16 88 880 20 $true
    $lblSizeEstimate.ForeColor = [System.Drawing.Color]::FromArgb(20, 70, 150)
    $chkGames.Add_CheckedChanged({ Update-SizeEstimate })

    $btnExport = New-Button $panelClone '更新（重新复制）' 16 478 220 40 $true
    $btnExport.Add_Click({
        Run-GuiAction -Action {
            if (-not (Update-CapacityInfo)) { return }
            if (-not (Test-ValidSteamDir $cmbSrc.Text)) { throw '请先选择有效的 Steam 客户端目录（需包含 steam.exe）。' }
            if ($chkProc.Checked -and (Get-Process -Name 'steam' -ErrorAction SilentlyContinue)) {
                throw 'Steam 正在运行，请先完全退出（包括托盘图标）后再复制。'
            }
            $r = Export-SteamPayload -Source $cmbSrc.Text -PayloadDir $script:PayloadDir -IncludeGames $chkGames.Checked -MakeHash $chkHash.Checked
            Refresh-SnapshotStats
            "更新完成：新增/更新 $($r.Copied) 个文件，跳过 $($r.Skipped) 个，共 $(Format-Size $r.TotalBytes)。`n保存位置：$script:PayloadDir`n`n把 U 盘带到新电脑后，切换到「② 安装」即可。"
        }
    })
    $btnForce = New-Button $panelClone '强制完整重复制' 246 478 140 40
    $btnForce.Add_Click({
        $ans = [System.Windows.Forms.MessageBox]::Show('将忽略现有快照、逐文件完整重新复制（耗时更长），确定继续？', $APP_TITLE, 'YesNo', 'Question')
        if ($ans -ne 'Yes') { return }
        Run-GuiAction -Action {
            if (-not (Update-CapacityInfo)) { return }
            if (-not (Test-ValidSteamDir $cmbSrc.Text)) { throw '请先选择有效的 Steam 客户端目录。' }
            if (Get-Process -Name 'steam' -ErrorAction SilentlyContinue) { throw '请先完全退出 Steam 再复制。' }
            $r = Export-SteamPayload -Source $cmbSrc.Text -PayloadDir $script:PayloadDir -IncludeGames $chkGames.Checked -MakeHash $chkHash.Checked -ForceFullCopy $true
            Refresh-SnapshotStats
            "已完成完整重复制：$($r.Copied) 个文件，$(Format-Size $r.TotalBytes)。"
        }
    })
    $btnOpenDir = New-Button $panelClone '打开快照目录' 396 478 120 40
    $btnOpenDir.Add_Click({ try { Start-Process 'explorer.exe' -ArgumentList "`"$script:PayloadDir`"" } catch { } })
    [void](New-Label $panelClone 'Steam 更新后点「更新（重新复制）」：只复制变化文件；失效旧文件仅从 Steam 快照文件夹移到 _SteamClone_Old 备份，不永久删除。' 16 524 910 20)

    # ===== 板块 ②：安装 =====
    $hdr2 = New-Object System.Windows.Forms.Panel
    $hdr2.Location = New-Object System.Drawing.Point(0, 0); $hdr2.Size = New-Object System.Drawing.Size(950, 38)
    $hdr2.BackColor = [System.Drawing.Color]::FromArgb(225, 243, 236)
    $panelInstall.Controls.Add($hdr2)
    $h2 = New-Label $hdr2 '② 安装  —  在新电脑上运行，把 U 盘快照装到本机并创建 Steam 图标' 16 7 900 24 $true
    $h2.ForeColor = [System.Drawing.Color]::FromArgb(16, 100, 72)
    $h2.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10, [System.Drawing.FontStyle]::Bold)

    $g3 = New-Object System.Windows.Forms.GroupBox
    $g3.Text = 'U 盘上的客户端快照位置'
    $g3.Location = New-Object System.Drawing.Point(16, 46); $g3.Size = New-Object System.Drawing.Size(918, 118)
    $panelInstall.Controls.Add($g3)
    [void](New-Label $g3 '快照目录：' 14 22 90)
    $txtPayload2 = New-TextBox $g3 $script:PayloadDir 104 18 650 26
    $btnBrowsePay2 = New-Button $g3 '浏览...' 764 16 136 28
    $btnBrowsePay2.Add_Click({
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = '选择 U 盘（或其上的 SteamClone / Steam 文件夹）'
        $d.SelectedPath = $script:PayloadDir
        if ($d.ShowDialog($form) -eq 'OK') { Apply-PayloadDir $d.SelectedPath -ReadOnly }
    })
    $lblPayloadInfo = New-Label $g3 '' 14 54 740 24
    $btnVerify = New-Button $g3 '校验完整性' 780 50 120 30
    $btnVerify.Add_Click({
        Run-GuiAction -Action {
            $r = Test-PayloadIntegrity
            if ($r.Bad -gt 0) { throw "校验发现 $($r.Bad) 个文件异常，建议重新执行「克隆 / 复制」。" }
        } -SuccessMessage '已通过完整性校验：U 盘客户端文件全部正常。'
    })
    [void](New-Label $g3 "U 盘上直接运行 $script:LauncherName 即可；盘符变化或找不到快照时，用「浏览...」重新选择 U 盘。" 14 88 860 20)

    $g4 = New-Object System.Windows.Forms.GroupBox
    $g4.Text = '安装到本机'
    $g4.Location = New-Object System.Drawing.Point(16, 170); $g4.Size = New-Object System.Drawing.Size(918, 156)
    $panelInstall.Controls.Add($g4)
    [void](New-Label $g4 '目标目录（客户端会复制到本机磁盘，不直接从 U 盘运行）：' 16 20 780)
    $txtDst = New-TextBox $g4 (Get-DefaultInstallPath) 16 46 650 26
    $btnBrowseDst = New-Button $g4 '浏览...' 676 44 84 28
    $btnBrowseDst.Add_Click({
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = '选择新电脑上 Steam 的安装目录（建议本机固定磁盘）'
        if ($d.ShowDialog($form) -eq 'OK') { $txtDst.Text = $d.SelectedPath }
    })
    $btnRec = New-Button $g4 '推荐路径' 770 44 120 28
    $btnRec.Add_Click({ $txtDst.Text = Get-DefaultInstallPath })
    [void](New-Label $g4 '写入 Program Files 需要管理员权限；否则可选 D:\Steam 等目录，不影响登录与自更新。' 16 78 860 22)
    $chkDesk   = New-CheckBox $g4 '创建桌面「Steam」快捷方式' 16 104 280 $true
    $chkMenu   = New-CheckBox $g4 '创建开始菜单快捷方式' 306 104 240 $true
    $chkProto  = New-CheckBox $g4 '注册 steam:// 链接协议' 556 104 240 $true
    $chkUninst = New-CheckBox $g4 '写入卸载信息（应用和功能可见）' 16 128 300 $true
    $chkLaunch = New-CheckBox $g4 '完成后立即启动 Steam' 306 128 240 $false

    $btnClone = New-Button $panelInstall '开始安装（一键完成）' 16 338 260 42 $true
    $btnClone.Add_Click({
        Run-GuiAction -Action {
            if ([string]::IsNullOrWhiteSpace($txtDst.Text)) { throw '请选择安装目标目录。' }
            $r = Install-SteamPayload -Target $txtDst.Text -PayloadDir $script:PayloadDir -ManifestFile $script:ManifestPath -CreateDesktop $chkDesk.Checked -CreateStartMenu $chkMenu.Checked -RegisterProtocol $chkProto.Checked -RegisterUninstall $chkUninst.Checked -LaunchAfter $chkLaunch.Checked
            $msg = "安装完成！`nSteam 已安装到：$($r.Target)`n现在双击桌面上的 Steam 图标，即可直接进入登录界面（最多检查一次更新）。"
            if ($chkUninst.Checked) {
                if (Test-IsAdmin) { $msg += "`n`n已写入全机卸载项：设置 → 应用、控制面板与卸载工具中均可看到 Steam。" }
                else { $msg += "`n`n已写入当前用户卸载项：设置 → 应用中可看到 Steam。`n若需所有账户可见，请点右上角「以管理员运行」后重新安装一次。" }
            }
            $msg
        }
    })
    [void](New-Label $panelInstall '安装完成后打开桌面 Steam 图标，直接弹出登录界面，最多检查更新，不需要重新下载客户端。' 16 388 900 20)

    # 共享日志框
    $logGroup1 = New-Object System.Windows.Forms.GroupBox
    $logGroup1.Text = '运行日志'
    $logGroup1.Location = New-Object System.Drawing.Point(16, 524); $logGroup1.Size = New-Object System.Drawing.Size(918, 106)
    $logGroup1.Anchor = 'Top,Left,Right,Bottom'
    $panelClone.Controls.Add($logGroup1)
    $logGroup2 = New-Object System.Windows.Forms.GroupBox
    $logGroup2.Text = '运行日志'
    $logGroup2.Location = New-Object System.Drawing.Point(16, 416); $logGroup2.Size = New-Object System.Drawing.Size(918, 214)
    $logGroup2.Anchor = 'Top,Left,Right,Bottom'
    $panelInstall.Controls.Add($logGroup2)
    $logBox = New-Object System.Windows.Forms.TextBox
    $logBox.Multiline = $true; $logBox.ReadOnly = $true; $logBox.ScrollBars = 'Vertical'
    $logBox.Location = New-Object System.Drawing.Point(10, 22)
    $logBox.Size = New-Object System.Drawing.Size(898, 76)
    $logBox.BackColor = [System.Drawing.Color]::White
    $logBox.Font = New-Object System.Drawing.Font('Consolas', 9)
    $logBox.WordWrap = $false
    $logGroup1.Controls.Add($logBox)
    $script:UiLogBox = $logBox

    function Resize-LogBox1 {
        if ($null -eq $logBox -or $null -eq $logGroup1) { return }
        try { $logBox.Size = New-Object System.Drawing.Size([Math]::Max(100, $logGroup1.ClientSize.Width - 20), [Math]::Max(40, $logGroup1.ClientSize.Height - 30)) } catch { }
    }
    function Resize-LogBox2 {
        if ($null -eq $logBox -or $null -eq $logGroup2) { return }
        try { $logBox.Size = New-Object System.Drawing.Size([Math]::Max(100, $logGroup2.ClientSize.Width - 20), [Math]::Max(40, $logGroup2.ClientSize.Height - 30)) } catch { }
    }
    $logGroup1.Add_Resize({ Resize-LogBox1 })
    $logGroup2.Add_Resize({ Resize-LogBox2 })

    $script:EstimatedTotal = [long]0

    function Get-CapacityState {
        $drive = Get-DriveInfo $script:PayloadDir
        $free = if ($null -ne $drive) { [long]$drive.FreeBytes } else { [long]0 }
        $kind = if ($null -ne $drive -and [int]$drive.DriveType -eq 2) { 'U 盘' } else { '目标磁盘' }
        return [pscustomobject]@{ Drive = $drive; Free = $free; Kind = $kind }
    }

    function Update-CapacityInfo {
        <# 显示目标磁盘剩余空间；预计体积已知且不足时弹提示，返回是否足够 #>
        $st = Get-CapacityState
        $freeText = if ($st.Free -gt 0) { Format-Size $st.Free } else { '未知' }
        $lblUsbSpace.Text = "选中 U 盘后：<盘>\SteamClone 放程序本体，<盘>\SteamClone\Steam 放客户端快照；只写这两个文件夹。  ·  $($st.Kind)剩余空间：$freeText"
        if ($script:EstimatedTotal -gt 0 -and $st.Free -gt 0 -and $st.Free -lt $script:EstimatedTotal) {
            [void][System.Windows.Forms.MessageBox]::Show(
                "空间不足：预计需要 $(Format-Size $script:EstimatedTotal)，但$($st.Kind)只剩 $freeText。`n`n请清理 U 盘、取消勾选「同时打包已安装游戏」，或换一个更大的 U 盘。",
                "$APP_TITLE - 空间不足", 'OK', 'Warning')
            return $false
        }
        return $true
    }

    function Update-SizeEstimate {
        <# 识别出 Steam 安装位置后，显示「需要复制的客户端文件 + 可能复制一份程序本体」的总体积 #>
        if (-not (Test-ValidSteamDir $cmbSrc.Text)) {
            $lblSizeEstimate.Text = '预计需要：尚未识别 Steam 安装位置'
            return
        }
        try {
            $est = Get-EstimatedSize -Source $cmbSrc.Text -IncludeGames $chkGames.Checked
            $script:EstimatedTotal = [long]$est.TotalBytes
            $lblSizeEstimate.Text = ("预计需要：客户端 {0}（{1} 个文件） + 程序本体 {2} ≈ 共 {3}" -f (Format-Size $est.ClientBytes), $est.FileCount, (Format-Size $est.SelfBytes), (Format-Size $est.TotalBytes))
            Write-Log ("体积预估：需复制 {0} 个客户端文件 {1}，加程序本体 {2}，合计 {3}" -f $est.FileCount, (Format-Size $est.ClientBytes), (Format-Size $est.SelfBytes), (Format-Size $est.TotalBytes))
        } catch {
            $lblSizeEstimate.Text = "预计需要：计算失败（$($_.Exception.Message)）"
        }
        [void](Update-CapacityInfo)
    }
    $cmbSrc.Add_SelectedIndexChanged({ Update-SizeEstimate })
    $cmbSrc.Add_TextUpdate({ Update-SizeEstimate })

    function Apply-PayloadDir {
        param([string]$Path, [switch]$DeployUsb, [switch]$ReadOnly)
        try {
            $target = Resolve-WorkspacePath -SelectedPath $Path -DeploySelf:$DeployUsb -ReadOnly:$ReadOnly
            Set-PayloadDir $target
            $txtPayload.Text = $script:PayloadDir
            $txtPayload2.Text = $script:PayloadDir
            Save-Settings
            Refresh-SnapshotStats
            [void](Update-CapacityInfo)
            if ($DeployUsb -and -not $ReadOnly) {
                Write-Log "U 盘工作区：$(Split-Path -Parent $target)（已复制程序本体，新电脑可直接运行其中的 $script:LauncherName）"
            }
            Write-Log "快照位置已设为：$script:PayloadDir"
        } catch { Write-Log "设置快照位置失败：$($_.Exception.Message)" 'ERROR' }
    }

    function Refresh-SnapshotStats {
        $m = Load-Manifest $script:ManifestPath
        $hasExe = Test-Path -LiteralPath (Join-Path $script:PayloadDir 'steam.exe') -PathType Leaf
        $lstRecent.Items.Clear()
        if ($hasExe) {
            if ($m) {
                $lblSnapDate.Text = "快照日期（最后复制）：$(Format-Date $m.exportedAt)"
                $lblSnapDetail.Text = "已复制：$($m.fileCount) 个文件 · 总大小 $(Format-Size $m.totalBytes) · 客户端版本 $($m.sourceVersion)"
                $latest = if ($m.latestFileDate) { Format-Date $m.latestFileDate } else { '—' }
                $lblSnapFiles.Text = "客户端文件最新日期：$latest"
                $lblPayloadInfo.Text = "✓ 快照就绪 · 版本 $($m.sourceVersion) · $($m.fileCount) 个文件 · $(Format-Size $m.totalBytes) · 复制于 $(Format-Date $m.exportedAt)"
            } else {
                $lblSnapDate.Text = '快照日期：已找到客户端文件（缺少清单，建议点「更新（重新复制）」）'
                $lblSnapDetail.Text = '已复制：—'
                $lblSnapFiles.Text = '客户端文件最新日期：—'
                $lblPayloadInfo.Text = '✓ 找到客户端文件（无校验清单，建议重新复制以生成）'
            }
            try {
                $recent = @(Get-ChildItem -LiteralPath $script:PayloadDir -Recurse -File -ErrorAction SilentlyContinue |
                            Where-Object { -not (Test-ExcludedRelativePath $_.FullName.Substring($script:PayloadDir.Length).TrimStart('\')) } |
                            Sort-Object LastWriteTime -Descending | Select-Object -First 4)
                foreach ($rf in $recent) {
                    $rel = $rf.FullName.Substring($script:PayloadDir.Length).TrimStart('\')
                    [void]$lstRecent.Items.Add(("{0}   {1}" -f $rf.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), $rel))
                }
            } catch { }
        } else {
            $lblSnapDate.Text = '快照日期：尚未复制（点击「更新（重新复制）」开始）'
            $lblSnapDetail.Text = '已复制：— 个文件 · 总大小 — · 客户端版本 —'
            $lblSnapFiles.Text = '客户端文件最新日期：—'
            $lblPayloadInfo.Text = '✗ 该目录尚未复制客户端：请先切换到「① 克隆 / 复制」'
        }
    }

    # 停靠顺序：索引越大越先停靠；横幅在最上、板块栏其次、状态栏在底、内容区填满剩余
    $form.Controls.SetChildIndex($main, 0)
    $form.Controls.SetChildIndex($navBar, 1)
    $form.Controls.SetChildIndex($banner, 2)
    $form.Controls.SetChildIndex($statusBar, 3)
    Set-ActiveSection $StartSection
    $adminLbl.Text = if (Test-IsAdmin) { '管理员权限 ✓' } else { '普通权限（可提权）' }
    $btnAdmin.Enabled = -not (Test-IsAdmin)
    $form.Add_Shown({
        try {
            $found = @(Find-SteamInstalls)
            foreach ($p in $found) { [void]$cmbSrc.Items.Add($p) }
            if ($found.Count -gt 0) {
                $cmbSrc.SelectedIndex = 0
                $lblSrcInfo.Text = "✓ 自动找到 Steam：$($found[0])（版本 $(Get-SteamVersion $found[0])）"
            }
            Refresh-SnapshotStats
            [void](Update-CapacityInfo)
            Resize-LogBox1
            Write-Log "$APP_TITLE v$APP_VERSION 已启动。程序目录：$SCRIPT_DIR"
            Write-Log '注册表备份仅保存在系统临时目录，不包含任何账号信息。'
        } catch {
            Write-Log ("界面初始化异常：" + $_.Exception.Message) 'ERROR'
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, "$APP_TITLE - 初始化异常", 'OK', 'Error')
        }
        if ($SmokeTest -or $ScreenshotPath) {
            $script:SmokeTimer = New-Object System.Windows.Forms.Timer
            $script:SmokeTimer.Interval = 3500
            $script:SmokeTimer.Add_Tick({
                try {
                    if ($ScreenshotPath) {
                        $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
                        $g = [System.Drawing.Graphics]::FromImage($bmp)
                        $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
                        $bmp.Save($ScreenshotPath, [System.Drawing.Imaging.ImageFormat]::Png)
                        $g.Dispose(); $bmp.Dispose()
                    }
                } catch { Write-Log ("截图失败：" + $_.Exception.Message) 'ERROR' }
                $script:SmokeTimer.Stop()
                $script:SmokeTimer.Dispose()
                $form.Close()
                [System.Windows.Forms.Application]::Exit()
            })
            $script:SmokeTimer.Start()
        }
    })

    [void][System.Windows.Forms.Application]::Run($form)
}

# ================= 入口 =================
Load-Settings
if ($PayloadDirOverride) { Set-PayloadDir $PayloadDirOverride }

if ($SelfTest) {
    $script:ConsoleMode = $true
    Write-Host "=== $APP_TITLE v$APP_VERSION 自检 ==="
    Write-Host ("程序目录: $SCRIPT_DIR")
    Write-Host ("快照位置: $script:PayloadDir")
    Write-Host ("管理员权限: " + (Test-IsAdmin))
    $installs = @(Find-SteamInstalls)
    Write-Host ("自动搜索 Steam: " + $installs.Count + " 处")
    foreach ($p in $installs) {
        Write-Host ("  - $p (版本 " + (Get-SteamVersion $p) + ")")
        $files = @(Get-SteamClientFiles -Root $p -IncludeGames $false)
        $bytes = [long](($files | Measure-Object -Property Size -Sum).Sum)
        Write-Host ("    客户端文件: " + $files.Count + " 个, " + (Format-Size $bytes))
        $privacyHits = @($files | Where-Object { $_.Rel -match '(?i)(^|\\)(userdata|config|logs|dumps|appcache)\\' -or $_.Rel -match '(?i)loginusers\.vdf|config\.vdf|\.old$' })
        Write-Host ("    隐私过滤命中: " + $privacyHits.Count)
        if ($privacyHits.Count -gt 0) {
            $privacyHits | Select-Object -First 5 | ForEach-Object { Write-Host ("      ! " + $_.Rel) }
        }
        $biggest = $files | Sort-Object Size -Descending | Select-Object -First 3
        foreach ($b in $biggest) { Write-Host ("    大文件: " + $b.Rel + " " + (Format-Size $b.Size)) }
    }
    if ($installs.Count -gt 0) {
        $est = Get-EstimatedSize -Source $installs[0] -IncludeGames $false
        Write-Host ("体积预估: 客户端 {0} / {1} 个文件 + 程序本体 {2} = 合计 {3}" -f (Format-Size $est.ClientBytes), $est.FileCount, (Format-Size $est.SelfBytes), (Format-Size $est.TotalBytes))
    }
    exit 0
}

if ($HeadlessDeploy) {
    $script:ConsoleMode = $true
    $r = Resolve-WorkspacePath -SelectedPath $DeployPath -DeploySelf -ForceUsbLayout:$ForceUsbLayout -ForceSelfOnUsb:$ForceSelfOnUsb -ForceUsbRoot $UsbRoot
    Write-Host ("解析出的快照目录: $r")
    exit 0
}

if ($HeadlessExport) {
    $script:ConsoleMode = $true
    $r = Export-SteamPayload -Source $SourcePath -PayloadDir $script:PayloadDir -IncludeGames $IncludeGames -ForceFullCopy $ForceFullCopy -RequireSteamClosed (-not $IgnoreRunningSteam)
    Write-Host ("复制完成: 更新 $($r.Copied), 跳过 $($r.Skipped), 清理 $($r.Removed), 失败 $($r.Failed)")
    exit 0
}

if ($HeadlessClone) {
    $script:ConsoleMode = $true
    $r = Install-SteamPayload -Target $TargetPath -PayloadDir $script:PayloadDir -ManifestFile $script:ManifestPath -SystemIntegration (-not $NoSystemIntegration)
    Write-Host ("安装完成: $($r.Target)")
    exit 0
}

if ($GuiSmokeTest -or $GuiScreenshot -or $GuiScreenshotInstall) {
    $shot = if ($GuiScreenshotInstall) { $GuiScreenshotInstall } else { $GuiScreenshot }
    $sec = if ($GuiScreenshotInstall) { 'install' } else { 'clone' }
    Show-MainForm -SmokeTest -ScreenshotPath $shot -StartSection $sec
    exit 0
}

Show-MainForm
