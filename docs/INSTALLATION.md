# Install AUV / 安装 AUV

[English](#english-installation-guide) · [中文](#中文安装指南) · [Mac 1.0.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122319/AUV_Mac_1.0.7_Universal.dmg) · [Windows 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/AUV_Win_0.18.7.zip)

## English installation guide

<a id="mac-installation-guide"></a>

### Mac 1.0.7

**macOS 14+ · Apple silicon or Intel · Universal app · build 2026122319.** This package is Developer ID signed and Apple notarized. See [tested configurations](MAC_COMPATIBILITY.md) for the distinction between the build's requirements and real-device coverage.

#### Install

1. [Download AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122319/AUV_Mac_1.0.7_Universal.dmg). Choose the application DMG, not GitHub's source archive.
2. Double-click the DMG in Finder. A window opens with **`AUV.app`** and an **Applications** shortcut.
3. Drag **`AUV.app`** onto the **Applications** shortcut, so it goes to Applications on your Mac's internal disk. Keeping it there lets Sectorium disconnect an external drive without ejecting the app itself. Then eject the disk image in Finder.
4. Open AUV from Applications and follow the normal macOS first-open prompt. Don't run it from the disk image. AUV plays a sound and says **AUV 1.0.7 is installed**, and offers to eject the disk image. The main window's lower-left corner shows **AUV 1.0.7**.

Prefer a ZIP? [AUV_Mac_1.0.7_Universal.zip](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122319/AUV_Mac_1.0.7_Universal.zip) holds the same app: double-click it, then move **`AUV.app`** to Applications.

#### Upgrade

Quit the old app through its menu before replacing it; closing its window may leave it running. Put `AUV.app` in the same Applications folder and open it; it moves an old `UMA.app` there to the Trash. Keep your saved preferences and registered volumes. You do not need to clear settings or caches.

#### Connect Codex

1. Install the official Codex desktop app and sign in with your ChatGPT account.
2. In AUV, allow the local Codex connection and choose **Scan for Agents**.
3. Choose **Refresh All** to read the allowance available for that account.

Codex is a separate download. AUV reads the allowance supplied by Codex; it does not count ChatGPT website messages. An API-key-only login may not provide a ChatGPT plan allowance. If you are signed in but no usage appears, use the [connection troubleshooting guide](FIRST_INSTALL_TROUBLESHOOTING.md).

#### Agents read from a web page

Claude, Gemini, WorkBuddy, LibTV, Grok and Jimeng are read through Safari or Google Chrome. Choose which in **Settings → Browser** and follow the steps there. The Chrome extension comes inside AUV and is loaded by hand once. [Step by step](USER_MANUAL.md#3-agents-read-through-your-browser)

#### Use the other workspaces

- **ThreadOS:** choose models and thinking levels, then copy the generated instruction to your project's Leader. Copying does not apply settings by itself. [ThreadOS guide](https://shaotinghe.com/threados/).
- **Sectorium:** select a drive and register an existing development image or create one. **Load** mounts the development volume. **Unload** closes it while keeping its parent drive connected. **Disconnect** safely ejects the entire external drive. Allow removable-drive access when macOS requests it for an operation you selected. Wait for successful disconnection before unplugging. [Sectorium guide](https://shaotinghe.com/sectorium/).

#### Troubleshooting

- **The old version opens:** quit it, then open the copy in Applications instead of an older copy in Downloads.
- **macOS blocks the app or reports damage:** download the official DMG again and compare the checksum below. Keep macOS security enabled; [report the complete message](https://github.com/ShaoJHe-SilkRoad/UMA/issues) if it persists.
- **Codex is connected but a statistic is missing:** some statistics are optional and depend on the Codex version and account. Missing token statistics do not invalidate an available account allowance.

#### Optional download check

For the DMG in Downloads, run:

```sh
shasum -a 256 ~/Downloads/AUV_Mac_1.0.7_Universal.dmg
```

Expected SHA-256 (for the ZIP: `2df05cf6ce201b57ce18d0113ac8c6d1f992e3c821bb4e8fb2966900c90dde33`):

```text
4d753c28a51b97a783c311fc42bfdd48c5e25f2ece0c361aac8d9fddbb9dedf2
```

[Mac release notes](releases/AUV_Mac_1.0.7.md) · [Release downloads](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v1.0.7-2026122319)

<a id="windows-installation-guide"></a>

### Windows 0.18.7

**Windows 11 · x64 · portable ZIP · unsigned** — build **20261116.1**.

1. [Download for Windows · v0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/AUV_Win_0.18.7.zip). Choose the application ZIP, not GitHub's source archive.
2. Right-click the ZIP in File Explorer → **Extract All**. Keep the complete extracted folder, including every DLL and runtime file.
3. Run **AUV.exe** from that folder as your normal Windows user. Confirm **AUV 0.18.7** in Properties → Details → Product version, or in the window title.
4. The top bar has AUV and Sectorium. ThreadOS opens from **Codex Settings… → ThreadOS → Open**; **Back to Codex** returns. **Refresh All** (or F5) refreshes every agent. Drag agents in the list to arrange them.
5. **Settings** has six panes: General (language, appearance), Refresh (automatic refresh every 5–60 minutes), Agents (order), System Tray, Desktop Wizard, and Privacy & Data. The AUV tray icon opens the usage/CPU/RAM panel (Windows may put it in the tray overflow).
6. Use **Quit** in the tray or **Ctrl+Shift+Q** to exit completely. Closing the main window can keep the tray running.
7. Optional, for Claude: on the Claude page choose **Connect Claude** and confirm. A three-step checklist follows. Choose **Load in Chrome** or **Load in Edge**: AUV copies the path of `BrowserCompanion\extension` inside the AUV folder and opens the extensions page; turn on **Developer mode**, choose **Load unpacked** and paste the path. Then choose **Open claude.ai** and sign in there yourself. The checklist ticks itself and folds into one line once connected. Keep AUV in a folder you can write to, not under Program Files. See the [browser companion guide](../windows/docs/claude-browser-companion.md) for what it reads, updates and removal.

The **.NET 10 desktop runtime is included**; the portable app does not require a separate .NET SDK/runtime installation. Optional WorkBuddy connection additionally needs **Microsoft Edge WebView2 Runtime**, which is not bundled. Codex data requires the installed Codex client and its existing login. No new provider login is required simply to open AUV.

This Windows build is **not digitally signed** and may trigger Windows or organization security controls. Check the official package checksum; keep protections enabled and [report the exact message](https://github.com/ShaoJHe-SilkRoad/UMA/issues) if blocked. No warning-free or clean-machine certification is claimed.

**Upgrade:** quit the old copy, extract the new package into a separate folder and run its AUV.exe. Preserve **%LOCALAPPDATA%\AUV.Windows.UI.Preview**: it contains settings.v1.json and the separate workbuddy-web-* browser profile. 0.18.7 reads 0.18.6, 0.18.5, 0.18.4 and 0.16.x settings unchanged; new settings start at their defaults, and Claude browser sync stays off until you connect it. The browser companion now stays in `BrowserCompanion\` inside the AUV folder: after moving to a new AUV folder, load `BrowserCompanion\extension` from there once (AUV shows the step again). Coming from 0.18.5, AUV offers to delete its old copy in this folder. Do not delete settings or assume rollback compatibility. Mac preferences are separate.

**Scope:** Codex read-only usage is connected; WorkBuddy Credit sync is experimental. Claude's 5-hour and weekly limits come from claude.ai's Usage page (English or Chinese) through the browser companion, loaded in Developer mode (not from a browser store); its helper is registered for your Windows account only. Claude Code's local estimate and Antigravity have no reading on Windows. Only current readings appear; verified zero stays visible. The Local Cost Estimate is off by default. ThreadOS generates and copies instructions without dispatching work or applying settings. Sectorium is UI only with storage actions disabled. ARM64, installer, signing reputation, receiving-client execution and Windows storage qualification are not included.

Verify in PowerShell:

```powershell
Get-FileHash -Algorithm SHA256 "$env:USERPROFILE\Downloads\AUV_Win_0.18.7.zip"
```

Expected SHA-256: **a16ac520c8a929148eda4086e1ecab27606f630e0b9e413d1310861a60bc38a2**.

[Windows release notes](releases/AUV_Win_0.18.7.md) · [Checksums](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/HASHES.txt) · [Release manifest](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/RELEASE-MANIFEST.json) · [Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

## 中文安装指南

<a id="mac-中文安装指南"></a>

### Mac 1.0.7

**macOS 14 及以上 · Apple silicon 或 Intel · 通用包 · 构建号 2026122319。** 本包已完成 Developer ID 签名和 Apple 公证。安装要求与实机测试范围有所区别，详见[已测试环境](MAC_COMPATIBILITY.md#中文)。

#### 安装

1. [下载 AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122319/AUV_Mac_1.0.7_Universal.dmg)。请选择应用 DMG，不要选 GitHub 的源码压缩包。
2. 在 Finder 中双击 DMG，打开的窗口里有 **`AUV.app`** 和 **Applications** 快捷方式。
3. 将 **`AUV.app`** 拖到 **Applications** 快捷方式上，即放入 Mac 内置盘的**“应用程序”**文件夹。这样分区工弹出外接硬盘时，应用本身仍能正常运行。然后在 Finder 中推出磁盘映像。
4. 从“应用程序”打开 AUV，按 macOS 正常首次启动提示操作；不要直接从磁盘映像运行。AUV 会发出提示音并显示 **“AUV 1.0.7 已安装”**，同时可以推出磁盘映像。主窗口左下角应显示 **AUV 1.0.7**。

更习惯 ZIP？[AUV_Mac_1.0.7_Universal.zip](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122319/AUV_Mac_1.0.7_Universal.zip) 内是同一个应用：双击解压，再把 **`AUV.app`** 移入“应用程序”。

#### 升级

替换前先通过菜单正常退出旧版；只关窗口可能仍会在后台运行。把 `AUV.app` 放进同一个“应用程序”文件夹并打开，它会把那里旧的 `UMA.app` 移到废纸篓。保留已有偏好和已登记开发卷，无需清空设置或缓存。

#### 连接 Codex

1. 安装官方 Codex 桌面应用，并使用 ChatGPT 账户登录。
2. 在 AUV 中允许连接本机 Codex，然后点击**“扫描智能体”**。
3. 点击**“全部刷新”**，读取该账户能够提供的额度。

Codex 需单独安装。AUV 显示 Codex 返回的额度，不统计 ChatGPT 网页消息数。仅使用 API Key 登录时，可能没有 ChatGPT 套餐额度。已登录但没有用量时，请查看[连接排错指南](FIRST_INSTALL_TROUBLESHOOTING.md#中文)。

#### 从网页读取的智能体

Claude、Gemini、WorkBuddy、LibTV、Grok 和即梦通过 Safari 或 Google Chrome 读取。在 **设置 → 浏览器** 里选一个，再按那里的步骤做。Chrome 扩展随 AUV 附带，需要手动加载一次。[详细步骤](USER_MANUAL.md#3-通过浏览器读取的智能体)

#### 使用其他功能区

- **线程工：**选择模型与思考档位，将生成的指令复制给项目的 Leader。复制本身不会应用设置。[线程工指南](https://shaotinghe.com/threados/)。
- **分区工：**选择硬盘，登记已有开发镜像或新建开发卷。**Load · 装载**挂载开发卷；**Unload · 卸载**关闭开发卷，母盘保持连接；**Disconnect · 断开**安全弹出整个外接硬盘。执行所选操作时，按 macOS 提示允许访问移动硬盘。断开成功后再拔线。[分区工指南](https://shaotinghe.com/sectorium/)。

#### 遇到问题

- **打开的仍是旧版：**正常退出后，从“应用程序”打开新版，不要打开“下载”中的旧副本。
- **macOS 阻止启动或提示损坏：**重新下载正式 DMG，核对下方校验值。保持系统安全保护开启；仍有问题时请[反馈完整提示](https://github.com/ShaoJHe-SilkRoad/UMA/issues)。
- **已连接 Codex，但缺少某项统计：**部分统计取决于 Codex 版本和账户。缺少 token 统计，不影响已经取得的账户额度。

#### 可选：校验下载文件

DMG 位于“下载”文件夹时，在终端运行：

```sh
shasum -a 256 ~/Downloads/AUV_Mac_1.0.7_Universal.dmg
```

SHA-256 应为（ZIP 为 `2df05cf6ce201b57ce18d0113ac8c6d1f992e3c821bb4e8fb2966900c90dde33`）：

```text
4d753c28a51b97a783c311fc42bfdd48c5e25f2ece0c361aac8d9fddbb9dedf2
```

[Mac 更新说明](releases/AUV_Mac_1.0.7.md#中文) · [发布下载页](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v1.0.7-2026122319)

<a id="windows-中文安装指南"></a>

### Windows 0.18.7

**Windows 11 · x64 · 便携 ZIP · 未签名**，构建号 **20261116.1**。

1. [下载 Windows 版 · v0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/AUV_Win_0.18.7.zip)。请选择应用 ZIP，不要选 GitHub 的源码压缩包。
2. 在文件资源管理器右键 ZIP → **全部解压**。保留完整文件夹，包含所有 DLL 和运行时文件。
3. 以普通用户运行其中的 **AUV.exe**，在文件属性 → 详细信息或窗口标题中确认 **0.18.7**。
4. 顶部有 AUV 和分区工。线程工从 **Codex 设置… → 线程工 → 打开** 进入，用 **返回 Codex** 回来。**全部刷新**（或 F5）会刷新所有智能体；在列表中拖动智能体即可排序。
5. **设置**分为六个分区：通用（语言、外观）、刷新（每 5–60 分钟自动刷新）、智能体（顺序）、系统托盘、桌面浮窗、隐私与数据。AUV 托盘图标可展开用量与 CPU/内存；图标可能位于托盘折叠菜单。
6. 用托盘 **退出** 或 **Ctrl+Shift+Q** 完全退出；只关闭主窗口可能仍保留托盘。
7. 可选（Claude）：在 Claude 页面选择 **连接 Claude** 并确认，之后会出现三步清单。选择 **在 Chrome 中加载** 或 **在 Edge 中加载**：AUV 会复制 AUV 文件夹中 `BrowserCompanion\extension` 的路径并打开扩展页；开启 **开发者模式**，选择 **加载已解压的扩展程序** 并粘贴该路径。再选择 **打开 claude.ai**，由你自己登录。清单会自动打勾，连接完成后收起为一行。请把 AUV 放在可写的文件夹中，不要放在 Program Files 下。读取内容、更新与移除方法见[浏览器伴侣使用说明](../windows/docs/claude-browser-companion.md#中文)。

**已包含 .NET 10 桌面运行时**，便携包无需另外安装 .NET SDK/运行时。可选 WorkBuddy 连接另需 **Microsoft Edge WebView2 Runtime**，本包不附带。Codex 需已安装的客户端及其现有登录；仅打开 AUV 无需新增代理登录。

Windows 包**未进行数字签名**，可能受到 Windows 或组织安全策略拦截。请核对官方文件校验值，保持安全防护开启；若受阻，请[反馈具体提示](https://github.com/ShaoJHe-SilkRoad/UMA/issues)。不承诺无安全提示，也不宣称通过干净机器认证。

**升级：**先正常退出旧版，将新包全部解压到独立文件夹，再运行新版 AUV.exe。保留 **%LOCALAPPDATA%\AUV.Windows.UI.Preview**，其中含 settings.v1.json 和独立的 workbuddy-web-* 浏览器配置。0.18.7 原样读取 0.18.6、0.18.5、0.18.4 和 0.16.x 的设置，新增设置取默认值，Claude 浏览器同步在你连接之前保持关闭。浏览器伴侣现在留在 AUV 文件夹中的 `BrowserCompanion\`：换用新的 AUV 文件夹后，需要从新文件夹再加载一次 `BrowserCompanion\extension`（AUV 会重新显示这一步）。从 0.18.5 升级时，AUV 会询问是否删除该文件夹中的旧副本。不要删除设置，也不保证回退兼容。Mac 偏好单独保存。

**范围：**Codex 只读用量已接入；WorkBuddy Credit 同步为试验功能。Claude 的 5 小时与每周额度由浏览器伴侣从 claude.ai 用量页读取（支持英文或中文界面），扩展以开发者模式加载（未上架浏览器商店），辅助程序只为你的 Windows 账户注册。Claude Code 本地估算和 Antigravity 在 Windows 上没有读数。只显示当前读数，已确认的零仍显示。本地费用估算默认关闭。线程工生成、复制指令，不代发任务或应用设置。分区工仅为界面，磁盘操作禁用。ARM64、安装器、签名信誉、接收端执行与 Windows 存储认证不在本版范围内。

PowerShell 校验方法同上，SHA-256 应为 **a16ac520c8a929148eda4086e1ecab27606f630e0b9e413d1310861a60bc38a2**。

[Windows 更新说明](releases/AUV_Win_0.18.7.md#中文) · [校验值](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/HASHES.txt) · [发布清单](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/RELEASE-MANIFEST.json) · [反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)
