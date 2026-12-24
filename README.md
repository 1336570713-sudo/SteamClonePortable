# SteamClonePortable

U 盘便携的 Steam 客户端克隆 / 安装工具（Windows，免安装，双击即用）。

官方 SteamSetup.exe 只是引导程序，首次运行还要联网下载约 1~2 GB 客户端；网速差时非常耗时。本工具把**本机已安装好的 Steam 客户端**剔除个人信息后复制到 U 盘，再到新电脑上一键「安装」：客户端直接从 U 盘复制到本机磁盘，并写入 Steam 所需的注册表项与桌面/开始菜单图标。之后双击 Steam 图标直接进入登录界面，最多检查更新，**不会重新下载客户端**。

主界面分为两个醒目的板块：

| 板块 | 使用位置 | 功能 |
| --- | --- | --- |
| ① 克隆 / 复制 | 已装 Steam 的电脑 | 自动搜索或手动选择 Steam 目录；点「选择 U 盘...」自动建立工作区；剔除个人信息；显示已复制文件的日期；「更新（重新复制）」增量同步 Steam 更新 |
| ② 安装 | 新电脑 | 选择 U 盘（或 U 盘上的快照目录）与本机安装目录；一键复制客户端、写注册表、注册 `steam://` 协议、创建桌面与开始菜单图标 |

## U 盘上的目录结构

在「① 克隆 / 复制」板块点「选择 U 盘...」选中 U 盘（或 U 盘内任意文件夹）后，工具会在**该 U 盘根目录**自动建立如下结构，并把程序本体复制一份进去：

```
<U 盘>:\SteamClone\            # 工作区：只写这个文件夹
├── SteamClone.cmd           # 程序本体（在新电脑上双击它）
├── SteamClone.ps1
├── SteamClone.settings.json # 相对路径 "Steam"，盘符变化也不受影响
├── README.md / LICENSE / .gitignore
├── Steam\                   # 客户端快照，唯一会被清理/更新的文件夹
│   ├── steam.exe
│   ├── bin\ package\ steamui\ ...
│   ├── SteamClone.manifest.json   # 文件清单、大小、SHA-256、复制日期与客户端文件日期
│   └── SteamClone-Info.txt        # 人类可读的快照信息
└── _SteamClone_Old\         # 失效旧文件的备份（可选，按时间戳分目录）
    └── 20261224-090818\...
```

- 若**程序本体已经在 U 盘上**运行，则直接以程序所在目录为工作区，只在其同级建立 `Steam\` 文件夹，不再复制本体。
- 若选择的是**本地磁盘目录**（非 U 盘），则沿用该目录作为快照目录，但仍需通过安全断言（不能是磁盘根目录，也不能是已有其他文件的目录）。
- 默认（未选择 U 盘）快照目录是程序同目录下的 `Steam\`。

> 本工具**不包含、不分发任何 Valve 二进制文件**。请用它搬运你自己电脑上已合法安装的 Steam 客户端。
> Steam 是 Valve Corporation 的商标，本项目与 Valve 无关联。

## 使用方法

### ① 克隆 / 复制（在已装 Steam 的电脑上）

1. 在电脑上打开 `SteamClone.cmd`（程序本体放电脑或 U 盘都可以）。
2. 默认进入「① 克隆 / 复制」：
   - 点「自动搜索 Steam」自动定位（查注册表 + 常见安装路径），或点「浏览...」手动选择包含 `steam.exe` 的目录。
   - 点「选择 U 盘...」选中 U 盘；工具自动建立 `<U盘>\SteamClone` 工作区、复制程序本体、并建立 `Steam` 快照子文件夹。两个板块共用该路径并自动记住，同时显示**该盘剩余空间**。
   - 识别出 Steam 安装位置后，「复制选项」会显示**预计需要复制的客户端文件（数量 + 体积）加上一份程序本体**的合计体积；勾选「同时打包已安装游戏」会重新估算。若 U 盘剩余空间不足，会弹窗提示并阻止导出。
   - 板块中「已复制到 U 盘的快照与文件日期」显示**快照日期（最后复制时间）**、已复制文件数/大小/版本、**客户端文件最新日期**，以及最近修改的客户端文件列表。
3. 先完全退出 Steam（含托盘图标），点「更新（重新复制）」：
   - 只复制新增/变化的文件；Steam 更新后失效的旧文件**仅从 `Steam` 快照文件夹移入 `_SteamClone_Old` 备份目录**（不永久删除，也不会碰 U 盘上其他文件）。
   - 若怀疑 U 盘文件损坏，可勾选 SHA-256 清单后点「强制完整重复制」。
   - 可选「同时打包已安装游戏」：会把 `steamapps\common` 和 `appmanifest_*.acf` 一并带上（体积可能几十 GB，按需勾选）。
4. 复制完成后把 U 盘拿到新电脑。

### ② 安装（在新电脑上）

1. 在 U 盘上双击 `SteamClone.cmd`，点顶部「② 安装」大按钮。
2. 确认快照目录（U 盘副本会自动指向同目录的 `Steam`；盘符变化或找不到时可点「浏览...」重新选择 U 盘），可先点「校验完整性」用 SHA-256 检查 U 盘文件。
3. 选择安装目标目录（默认推荐 `C:\Program Files (x86)\Steam`），勾选创建桌面图标、开始菜单图标、注册 `steam://` 协议等，点「开始安装（一键完成）」。
4. 完成后双击桌面 Steam 图标，直接弹出登录界面；首次可能只检查/下载少量增量更新，不需要重下整个客户端。

> **权限说明**：写入 `HKCU` 注册表与桌面图标不需要管理员权限；若希望同时在「应用和功能」中显示 Steam 卸载项并写入 `HKLM`，请点右上角「以管理员运行」。

## 安全设计（v1.0.1）

早期版本的「清理失效旧文件」会枚举整个快照目录并删除非清单文件；若把 U 盘根目录设为保存位置，会误删 U 盘上其他文件。v1.0.1 起做了如下约束：

- **绝不把磁盘根目录设为快照目录**；选到 U 盘时自动改为 `<U盘>\SteamClone\Steam`。
- 本地目录若已存在其他文件且没有本工具的清单/信息标记，会**拒绝写入**。
- 失效旧文件清理**只针对 `Steam` 快照文件夹内、且上一次清单由本工具记录过的文件**，不再枚举整个目录删除。
- 旧文件采用**搬移到 `_SteamClone_Old` 备份**，不永久删除（U 盘通常是 exFAT，删除不进回收站）。
- 安装板块的「浏览...」为只读定位，只计算路径，不创建目录、不复制本体。
- 上次保存的快照目录不可访问时（U 盘拔出、盘符变化），自动回退到默认位置，避免误写其他磁盘。
- 复制前预估总体积（客户端文件 + 程序本体）并对比目标盘剩余空间，不足时弹窗提示且不会开始复制。

## 隐私与排除规则

默认**绝不复制**以下内容：

- `userdata`（账号、聊天记录、截图、本地存档）
- `config`（含 `loginusers.vdf`、`config.vdf`、`avatarcache`）
- `logs`、`dumps`、`appcache`（日志、崩溃转储、缓存）
- `*.old`、`*.log`、`*.tmp`、`*.bak`、`*.dmp`、`*.pdb`、`.crash`、`update_hosts_cached.vdf`
- `_SteamClone_Old`（旧文件备份）
- `steamapps\common` 与 `appmanifest_*.acf`（默认不打包游戏，可手动勾选）
- `steamapps\libraryfolders.vdf`（含源电脑其他盘符与库路径，避免带入新电脑）

克隆安装时还会清除 `AutoLoginUser`，确保弹出登录界面且不携带登录账号；覆盖原有 HKCU Steam 注册表前会备份到 `%TEMP%\SteamClone\backup\*.reg`。

## 写入的注册表与快捷方式

- `HKCU\Software\Valve\Steam`：`SteamPath`、`SteamExe`、`Language`（并移除 `AutoLoginUser`）
- `HKCU\Software\Classes\steam`：`steam://` URL 协议、默认图标与打开命令
- 管理员权限下追加：`HKLM\SOFTWARE\WOW6432Node\Valve\Steam\InstallPath` 与 `HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Steam`
- 桌面 `Steam.lnk` 与开始菜单 `Steam.lnk`

## 常见问题

- **为什么 U 盘建议用 exFAT / NTFS？** FAT32 不支持单个超过 4 GB 的文件；工具会在复制前检查并提示。本客户端最大单文件约 210 MB，通常没问题，但勾选游戏后很容易超过 4 GB。
- **Steam 更新后要重做吗？** 不用从头来：回到源电脑重新点「更新（重新复制）」即可，只传变化的文件。
- **U 盘盘符变了怎么办？** U 盘副本里的设置用相对路径 `Steam`，一般无需处理；必要时在「② 安装」板块点「浏览...」重新选一次 U 盘。
- **提示 "Steam 正在运行"？** 请完全退出 Steam，包括右下角托盘图标（必要时任务管理器结束 `steam.exe`）。
- **登录需要 Steam Guard 验证码吗？** 需要。这是账号安全机制，本工具不会也不能绕过；首次在新电脑登录按正常流程验证即可。
- **杀毒软件误报？** 本工具纯 PowerShell 文本脚本，不联网、不注入、不修改系统文件；如被误报，请核对源码后添加信任。
- **系统禁止运行脚本？** `SteamClone.cmd` 只对本进程使用 `-ExecutionPolicy Bypass`，不修改系统执行策略。

## 自检与调试

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\SteamClone.ps1 -SelfTest
```

该命令会输出自动搜索到的 Steam 路径、筛选出的客户端文件数与体积、隐私过滤命中数（应为 0）以及最大单文件。

## 上传到 GitHub

本仓库本身不含任何个人信息或 Valve 客户端文件，可直接分享。上传示例：

```bash
git init
git add .
git commit -m "Initial release: SteamClonePortable"
git branch -M main
git remote add origin https://github.com/<你的用户名>/SteamClonePortable.git
git push -u origin main
```

> 注意：`.gitignore` 已排除 `Steam/`、清单与设置文件；请不要把 U 盘上的客户端快照提交到公开仓库。
> 只需要把 `SteamClone.cmd`、`SteamClone.ps1`、`README.md`、`LICENSE`、`.gitignore` 这 5 个文件放到 U 盘或电脑上；在「① 克隆 / 复制」点「选择 U 盘...」后，工具会自动把程序本体与工作区结构部署到 U 盘。

## 致谢与许可

本项目为 MIT 许可，原创实现。设计与思路参考了以下开源项目（未复制其 GPL 代码）：

- [Zucker-jex/SteamMigrator](https://github.com/Zucker-jex/SteamMigrator)（MIT）：注册表与 `libraryfolders.vdf` 多来源定位、按 NTFS/exFAT/FAT32 设置时间戳容忍度、FAT32 4GB 限制检查。
- [ElyZeng/Steam-batch-recover](https://github.com/ElyZeng/Steam-batch-recover)：以 manifest 清单驱动备份/恢复的结构思路。
- PortableApps.com / [SteamPortable](https://github.com/Ghostwillower/SteamPortable)（GPLv2）：注册表备份与便携环境隔离的思路。
