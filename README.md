# SteamClonePortable

U 盘便携的 Steam 客户端克隆 / 安装工具（Windows，免安装，双击即用）。

官方 SteamSetup.exe 只是引导程序，首次运行还要联网下载约 1~2 GB 客户端；网速差时非常耗时。本工具把**本机已安装好的 Steam 客户端**剔除个人信息后复制到 U 盘，再到新电脑上一键「安装」：客户端直接从 U 盘复制到本机磁盘，并写入 Steam 所需的注册表项与桌面/开始菜单图标。之后双击 Steam 图标直接进入登录界面，最多检查更新，**不会重新下载客户端**。

主界面分为两个醒目的板块：

| 板块        | 使用位置         | 功能                                                                               |
| --------- | ------------ | -------------------------------------------------------------------------------- |
| ① 克隆 / 复制 | 已装 Steam 的电脑 | 自动搜索或手动选择 Steam 目录；点「选择 U 盘...」自动建立工作区；剔除个人信息；显示已复制文件的日期；「更新（重新复制）」增量同步 Steam 更新 |
| ② 安装      | 新电脑          | 选择 U 盘（或 U 盘上的快照目录）与本机安装目录；一键复制客户端、写注册表、注册 `steam://` 协议、创建桌面与开始菜单图标             |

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

> **权限说明**：写入 `HKCU` 注册表、桌面图标与**当前用户卸载项**都不需要管理员权限，普通权限安装后即可在「设置 → 应用」里看到 Steam，也能正常卸载。若希望卸载项对**所有账户**可见、并在「控制面板 → 程序和功能」显示，请点右上角「以管理员运行」后再安装一次（此时改写 `HKLM` 卸载项并自动删掉旧的 HKCU 项，避免重复显示）。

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
- **卸载项（v1.0.3 起始终写入，不再要求管理员）**：
  - 普通权限 → `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Steam`
  - 管理员权限 → `HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Steam`（与官方一致，并清理旧的 HKCU 项）
  - 字段按官方格式：`DisplayName`、`DisplayVersion`、`Publisher`、`URLInfoAbout`、`HelpLink`、`DisplayIcon`、`UninstallString`（指向快照中的 `uninstall.exe`）、`InstallLocation`、`InstallDate`、`NoModify`、`NoRepair`、`EstimatedSize`（按实际安装体积动态计算，KB）
- 管理员权限下追加：`HKLM\SOFTWARE\WOW6432Node\Valve\Steam` 的 `InstallPath`、`Version` 等
- 桌面 `Steam.lnk` 与开始菜单 `Steam.lnk`

## 常见问题

- **为什么 U 盘建议用 exFAT / NTFS？** FAT32 不支持单个超过 4 GB 的文件；工具会在复制前检查并提示。本客户端最大单文件约 210 MB，通常没问题，但勾选游戏后很容易超过 4 GB。
- **装完在「设置 → 应用」里看不到 Steam / 卸载工具里也找不到？** 早期版本只有以管理员运行时才写卸载项，普通权限会静默跳过。v1.0.3 起普通权限也会写入当前用户卸载项（`HKCU\...\Uninstall\Steam`）。用新版再点一次「开始安装」即可补上；若想让所有账户和控制面板也显示，点右上角「以管理员运行」后再装一次。卸载项里的 `UninstallString` 指向快照中自带的 `uninstall.exe`，可正常卸载。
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

## 封装成单个 exe（可选）

有两条路，**推荐「通过 GitHub Release 自动构建」**（见本节末尾，得到原生编译 exe、不依赖本机权限）；若不想用 GitHub Actions，也可在本地用 IExpress 自解压方案：

仓库里带 `build_exe.cmd` 与 `bootstrap.ps1`。在**你自己的 Windows 桌面**双击 `build_exe.cmd`，它会调用系统自带的 **IExpress**（`%WINDIR%\System32\iexpress.exe`，Win10/11 原生自带，无需安装 Visual Studio / .NET SDK / Python，也不用联网和管理员权限），把 `SteamClone.ps1`、`SteamClone.cmd`、`bootstrap.ps1` 打成一个自解压包 **`SteamClone.exe`**，输出到脚本同目录。

- 双击 `SteamClone.exe` 即启动图形界面；`bootstrap.ps1` 会找到 exe 的真实目录并注入 `STEAMCLONE_ROOT` / `STEAMCLONE_EXE`，因此设置文件写在 exe 同目录，选 U 盘时把 **exe 自身**复制到 `<U盘>\SteamClone\` 工作区（而不是 5 个源码文件）。
- 拷给别人时只需这一个 exe；U 盘工作区里出现的是 `SteamClone.exe` 而不是 `SteamClone.cmd`。

**必须知道的局限**：

- 这是 **Windows 自解压包，不是原生编译程序**：运行时把脚本释放到 `%TEMP%\IXPxxx.TMP`，由 `bootstrap.ps1` 以隐藏控制台的方式调用 PowerShell，退出后自动清理。
- 内部仍使用 `-ExecutionPolicy Bypass`，加上「自解压包内含 PowerShell 脚本」这一特征，**杀毒软件 / SmartScreen 误报概率明显高于原来的 `.cmd` 方式**，拷给别人时可能需要对方添加信任或直接改用脚本版。
- 每次启动多一次解压，比 `.cmd` 略慢；生成的 exe 通常只有几十 KB（脚本被 CAB 压缩）。
- 构建脚本须在交互式桌面会话运行；若静默模式 30 秒未产出，会自动改用 IExpress 图形模式重试并给出提示。
- 若需要**原生 .NET exe**，得在有 C# 编译环境（Visual Studio / .NET SDK / 允许调用 `csc.exe`）的机器上编译一个 WinForms 启动器并把脚本作为资源内嵌；本仓库刻意不依赖该环境，故采用 IExpress 方案。

> 构建生成的 `SteamClone.exe` 是产物，已由 `.gitignore` 排除，**不要提交到源码仓库**；要分发可以把它作为 GitHub Release 的附件上传。

### 通过 GitHub Release 自动构建（推荐）

`Launcher.cs` 与 `.github/workflows/release.yml` 组成 Release 策略：在 GitHub 的 **Windows 云端 runner** 上用系统自带 `csc.exe` 把 `Launcher.cs` 编译成 `/target:winexe` 的原生 .NET Framework 程序，并把 `SteamClone.ps1` 作为**嵌入资源**打进去，生成单个 `SteamClone.exe`，再由 workflow 自动挂到对应 tag 的 Release 上。

- 源码仓库永远只有纯文本文件，不含任何二进制；exe 只出现在 Release 的 Assets 里。
- Windows 10/11 自带 .NET Framework 4.x，对方无需安装任何运行环境。
- 启动器把 exe 真实目录注入 `STEAMCLONE_ROOT` / `STEAMCLONE_EXE`，复用主脚本的 exe 模式；脚本覆盖写入 `%TEMP%\SteamClone\launcher`，不产生自解压临时目录。
- 相比 IExpress 自解压包：这是**原生编译的 exe**，没有自解压壳，误报风险更低、启动更快、构建可复现。

**触发方式**（不需要本地 git，网页操作即可）：

1. 把 `Launcher.cs` 和 `.github/workflows/release.yml` 上传到仓库（见下一节）。
2. 仓库 **Actions** 页 → 左侧 *Build release exe* → **Run workflow** → tag 填已有的 `v1.0.3` → 运行。约 1~2 分钟后 `v1.0.3` 的 Release 下多出 `SteamClone.exe`，不会改动已写好的 Release 说明。
3. 以后发新版时推送 `v*` 开头的 tag（或创建 Release），workflow 会自动构建并附加 exe。

**发布 v1.0.3 的最短路径（把「应用和功能里看不到 Steam」的修复推上线）**：

1. 网页进仓库根目录 → 点 `SteamClone.ps1` → 铅笔 Edit → 全选粘贴本地 `_github_upload\SteamClone.ps1` 的内容 → Commit；`README.md` 同样覆盖一次（其余 7 个文件与 v1.0.2 相同，不用动）。
2. Releases → **Draft a new release** → tag 填 `v1.0.3`、标题 `SteamClonePortable v1.0.3` → Publish release。
3. Actions → *Build release exe* → Run workflow → tag 填 `v1.0.3` → 运行；成功后 `v1.0.3` 下出现 `SteamClone.exe`。
4. 用新版程序（或新版 exe）在新电脑上再点一次「开始安装（一键完成）」，卸载项即会补上，无需重新复制 1.57 GB 客户端。

**给别人的固定下载直链**（永远指向最新版）：

```
https://github.com/<你的用户名>/SteamClonePortable/releases/latest/download/SteamClone.exe
```

> 即便原生编译，内嵌 PowerShell 脚本仍可能触发少数杀软的启发式误报；彻底解决需要代码签名证书。误报时让对方核对源码或改用脚本版。公开仓库的 GitHub Actions 免费额度足够，`permissions: contents: write` 仅用于上传 Release 资产。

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

> 注意：`.gitignore` 已排除 `Steam/`、清单、设置文件以及构建产物 `SteamClone.exe`；请不要把 U 盘上的客户端快照或生成的 exe 提交到源码仓库。  
> 源码仓库共 9 个纯文本文件：`SteamClone.cmd`、`SteamClone.ps1`、`README.md`、`LICENSE`、`.gitignore`，加上 exe 相关的 `build_exe.cmd`、`bootstrap.ps1`、`Launcher.cs`、`.github/workflows/release.yml`。  
> 带子目录的 workflow 文件可在网页端点 **Add file → Create new file**，文件名直接填 `.github/workflows/release.yml`（GitHub 会自动建目录）后粘贴内容提交。  
> 只需要把前 5 个文件放到 U 盘或电脑上；在「① 克隆 / 复制」点「选择 U 盘...」后，工具会自动把程序本体与工作区结构部署到 U 盘。

## 致谢与许可

本项目为 MIT 许可，原创实现。设计与思路参考了以下开源项目（未复制其 GPL 代码）：

- [Zucker-jex/SteamMigrator](https://github.com/Zucker-jex/SteamMigrator)（MIT）：注册表与 `libraryfolders.vdf` 多来源定位、按 NTFS/exFAT/FAT32 设置时间戳容忍度、FAT32 4GB 限制检查。
- [ElyZeng/Steam-batch-recover](https://github.com/ElyZeng/Steam-batch-recover)：以 manifest 清单驱动备份/恢复的结构思路。
- PortableApps.com / [SteamPortable](https://github.com/Ghostwillower/SteamPortable)（GPLv2）：注册表备份与便携环境隔离的思路。
