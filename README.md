<p align="center"><img src="Assets/AppIcon.png" width="128" alt="AUV app icon"></p>

# AUV — Agent Usage Viewer

**Check your AI allowance, prepare coding-team instructions, and manage a development volume from one app.**

| Platform | Download | Requirements |
| --- | --- | --- |
| macOS | [Download for Mac — 1.0.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.dmg) | macOS 14+ · Apple silicon and Intel · Universal app · DMG · signed and notarized |
| Windows | [Download for Windows — 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/AUV_Win_0.18.7.zip) | Windows 11 · x64 · portable ZIP · **unsigned** |

[Install or upgrade](docs/INSTALLATION.md) · [User manual](docs/USER_MANUAL.md) · [Mac release notes](docs/releases/AUV_Mac_1.0.7.md) · [Mac compatibility](docs/MAC_COMPATIBILITY.md) · [Watch the 56-second video](https://shaotinghe.com/auv/install/) · [中文](#中文)

<p align="center"><img src="docs/images/auv-1.0/auv-en.png" width="720" alt="AUV 1.0 main window: Claude's usage card with 5-hour and 7-day levels"></p>

## Build from source

The source here is **AUV for Mac 1.0.7**, the same code as the download above.

To build and open it you need Xcode 27 or later:

```bash
./script/build_and_run.sh
```

The script quits a running AUV and leaves the built app in `dist/CodexUsageMonitor.app`. It is signed for your own Mac only and does not contain the signed AUV Safari Bridge, so it cannot read agents through Safari. For that, use the download.

## New in 1.0.7

- **Save a theme where you like, and a theme editor that keeps still** (build 2027010111).
- **Much less memory with characters, and posters that keep the face free** (build 2027010108).
- **Grok is read again once you have used it** (build 2026123106).
- **A setup guide and Software Update** (build 2026123103). One window leads through setting up, with a privacy notice first. Later builds can be installed from Settings → Software Update.
- **Thirteen full-page posters and whole themes in one file** (build 2026123103), for the look **Me**.
- **Me, a fourth look** (build 2026122902). Give each agent a character and colours of your own in the theme editor, and share themes as files. Your own AI draws the pictures; AUV cuts them out on your Mac. [How to make one](docs/USER_MANUAL.md#6-menu-bar-order-and-look)
- **Fill Up by hand, moving levels and a simulator** (build 2026122902). Settings → Desktop Assistant and Settings → Simulator.
- **Google Chrome as well as Safari** (build 2026122319). Settings → Browser chooses which one AUV reads web usage through, shows whether its helper is connected, and says which sites need you to sign in. The extension comes inside AUV; you load it once. [How to set up Chrome](docs/USER_MANUAL.md#3-agents-read-through-your-browser)
- **Look & Language has a pane of its own in Settings** (build 2026122401), with a picture of each look.
- **The Chrome extension explains itself** (build 2026122320). Click its icon to see whether AUV is connected and what it reads.
- **A failed read says so** (build 2026122319), instead of leaving old figures looking current.
- **Grok, LibTV and Jimeng.** Grok's included allowance, LibTV's credits with spending by project, and Jimeng's credits, each read from its own web page. All three are off until you turn them on in Settings → Agents → Web Usage.
- **WorkBuddy credits** are read from its web page, with an estimated share for the bar and credits per hour.
- **Ultra Small.** An option for the Desktop Assistant: one small dial per agent, two in a row. You can also cap how many agents it shows and keep the ones running low in view.
- **Break reminders.** Off at first. AUV can remind you after 30 minutes to 2 hours of continuous use.
- **The Safari Bridge looks after itself.** One notice covers every agent that reads through Safari, and AUV restores a missing Bridge.
- **Sectorium checks encrypted volumes** after an unclean removal, before it loads them.

[1.0.7 release notes](docs/releases/AUV_Mac_1.0.7.md)

## New in 1.0

- **One usage card everywhere.** The main window, the menu bar drop-down and the desktop assistant show the same card: the 5-hour level on top, the 7-day level beneath, each with its reset time.
- **Appearance packs.** Settings → Look & Language: **Standard**, **Wabi-sabi** or **Brutalist**, each with its own welcome sound. A pack changes only how AUV looks.
- **The bar beside the window buttons.** Navigation and actions sit next to the traffic lights, and the window is one colour.
- **Gemini and Antigravity.** Gemini's usage is read through the Safari Bridge; Antigravity's from its official command-line tool.
- **Turned-off agents come back from Settings.** An agent whose monitoring you turn off is listed in Settings → Agents → Turned Off, with **Turn On** beside it.

| Standard | Wabi-sabi | Brutalist |
| --- | --- | --- |
| ![Standard look](docs/images/auv-1.0/look-standard-en.png) | ![Wabi-sabi look](docs/images/auv-1.0/look-wabisabi-en.png) | ![Brutalist look](docs/images/auv-1.0/look-brutalist-en.png) |

[1.0.0 release notes](docs/releases/AUV_Mac_1.0.0.md)

## Three workspaces

| Workspace | What you can do |
| --- | --- |
| **AUV** | See the account allowance your connected agents provide, along with clearly labelled local estimates. Check it from the main window, menu bar or desktop assistant. |
| **ThreadOS** | Choose models and thinking levels for your coding team. Copy the generated instruction into your Leader conversation to apply it. |
| **Sectorium** | On Mac, create or register a file-based APFS development volume, load it for work, unload it, or safely disconnect its external drive. |

Supports English and Chinese, light and dark appearance, three looks (Standard, Wabi-sabi, Brutalist), and keyboard navigation. Available data depends on the connected provider and account. AUV shows unknown values honestly; a local cost estimate is not a subscription bill.

## Get started on Mac

1. [Download the DMG](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.dmg) and double-click it to open it.
2. Drag **`AUV.app`** onto the **Applications** shortcut beside it, so it goes to Applications on your Mac's internal disk. A [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.zip) is also available. An older `UMA.app` in Applications goes to the Trash when the new AUV first opens.
3. Open AUV. To see Codex allowance, install and sign in to the official Codex app with your ChatGPT account, then allow the local connection in AUV and choose **Scan for Agents**, then **Refresh All**.

Upgrading? Quit the old AUV before replacing it. Keep your saved settings. Version **1.0.7**, build **2027010111**, is Developer ID signed and Apple notarized.

The package includes Apple silicon and Intel versions. Package checks ran on macOS 27.2 on Apple silicon, including the Intel executable through Rosetta 2. Physical Intel Macs and macOS 14/15 have not yet been tested. [Compatibility details](docs/MAC_COMPATIBILITY.md).

### Codex usage

AUV reads the allowance reported by the Codex app on this Mac. It does not count messages on the ChatGPT website. Version 0.17.2 improves compatibility with Codex versions that return fewer connection details. An unavailable optional token statistic does not hide an otherwise valid account allowance.

Already signed in but no usage appears? Follow [First connection and troubleshooting](docs/FIRST_INSTALL_TROUBLESHOOTING.md). Each provider still needs its own supported account and setup.

### Claude usage

Claude quota bars turn red when little remains and green when plenty does. Claude does not report which plan you are on and AUV does not guess, so set **Claude plan** to Pro or Max in the Claude agent's settings; until then the bars stay neutral grey. Turn on **Token Cost Estimate** in the Claude agent's settings and, when this Mac has local Claude Code activity, the Claude page also shows an API-equivalent cost estimate for the last seven days and lifetime, calculated here from token totals and public list prices. It is an estimate, not a subscription bill, and no billing or payment information is read.

### ThreadOS: choose, copy, apply

On Mac, open ThreadOS from Codex's settings. Set each role's model and thinking level, review the instruction, then choose **Generate and Copy**. Paste it into the Leader responsible for your project. AUV does not dispatch work or change another app's settings by itself.

[ThreadOS guide](https://shaotinghe.com/threados/)

### Sectorium: Load, Unload, Disconnect

A development volume is an APFS disk image stored on your drive. Creating one does not repartition or format the physical drive. You can register an existing image instead.

| Action | What happens |
| --- | --- |
| **Load** | Mount the development volume so you can work in it. |
| **Unload** | Unmount the development volume; keep the parent drive connected. You can load it again. |
| **Disconnect** | Safely eject the entire external drive so you can unplug it. |

Sectorium remembers registered volumes across page changes. It listens for macOS disk changes and checks consistency every five minutes. If an app is holding the drive open, resolve that occupancy before retrying; wait for successful disconnection before unplugging.

The basic Load → Unload → Load and Disconnect cycle has been confirmed on the tested external-drive setup. This does not establish compatibility with every drive or filesystem. Keep a backup of important data. [Sectorium guide](https://shaotinghe.com/sectorium/).

## Windows 0.18.7

Extract the entire ZIP and run **AUV.exe**; verify **0.18.7** in AUV.exe → Properties → Details → Product version. The .NET desktop runtime is included. WorkBuddy's optional connection needs WebView2 Runtime. **Refresh All** refreshes every agent, and automatic refresh runs every 5–60 minutes. Drag agents to arrange them. ThreadOS opens from Codex settings. The interface is in English and Chinese. Claude's exact plan limits come through the **AUV Browser Companion** for Chrome or Edge: choose **Connect Claude** on the Claude page, then follow the three-step checklist to load the extension from `BrowserCompanion\extension` in the AUV folder and sign in to claude.ai. Claude's bars use the same colours as Codex. **Ctrl+Shift+Q** quits completely. Preserve **%LOCALAPPDATA%\AUV.Windows.UI.Preview** during upgrades; 0.18.6, 0.18.5, 0.18.4 and 0.16.x settings carry over. See the [Windows guide](docs/INSTALLATION.md#windows-installation-guide) for unsigned-build verification and provider limits.

Windows build **20261116.1** is released separately from the Mac app (tag `v0.18.7-win`). Codex read-only usage is available; WorkBuddy Credit sync is experimental and needs WebView2 Runtime. Claude's 5-hour and weekly limits are read from claude.ai's Usage page (English or Chinese) by the browser companion, which is off until you connect it; the sign-in stays in the browser. Claude Code's local estimate and Antigravity have no reading on Windows. ThreadOS generates and copies instructions; receiving-client application and live Ultra execution remain untested. **Sectorium is UI only on Windows; storage operations are disabled.**

[Windows release notes](docs/releases/AUV_Win_0.18.7.md) · [Claude browser companion](windows/docs/claude-browser-companion.md) · [Windows source and build instructions](windows/README.md) · [Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

---

## Thanks

AUV owes thanks to two people:

- **[@ower93](https://github.com/ower93)** contributed to the first version of a drop-down Codex usage monitor in July 2026, which inspired AUV.
- **[@eros69991-beep](https://github.com/eros69991-beep)** (Kai) wrote the readers for Grok's and Jimeng's usage pages in December 2026, with tests that run without Xcode.

### Character art

The four agent characters AUV's custom themes are made and tried out with are based on designs by **ZipZipPipe** ([original post on Bilibili](https://www.bilibili.com/opus/1233069202138464289)). They are used for non-commercial purposes only and are not part of the app; all rights stay with the artist.

## 中文

**查看 AI 额度、生成开发团队指令，在 Mac 上管理开发卷。**

| 平台 | 下载 | 要求 |
| --- | --- | --- |
| macOS | [下载 Mac 版 · 1.0.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.dmg) | macOS 14 及以上 · Apple silicon 和 Intel · 通用包 · DMG · 已签名并通过公证 |
| Windows | [下载 Windows 版 · 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v0.18.7-win/AUV_Win_0.18.7.zip) | Windows 11 · x64 · 便携 ZIP · **未签名** |

[安装与升级](docs/INSTALLATION.md#中文安装指南) · [用户手册](docs/USER_MANUAL.md#中文) · [Mac 更新说明](docs/releases/AUV_Mac_1.0.7.md#中文) · [Mac 兼容性](docs/MAC_COMPATIBILITY.md#中文) · [看 56 秒介绍视频](https://shaotinghe.com/auv/install/#中文安装指南)

<p align="center"><img src="docs/images/auv-1.0/auv-zh.png" width="720" alt="AUV 1.0 主窗口：Claude 的用量卡片，含 5 小时与 7 天额度"></p>

### 从源码构建

这里的源码是 **AUV Mac 1.0.7**，与上方可下载的版本是同一份代码。

构建并打开需要 Xcode 27 或更高版本：

```bash
./script/build_and_run.sh
```

脚本会先退出正在运行的 AUV，构建好的应用在 `dist/CodexUsageMonitor.app`。它只为你自己的 Mac 签名，不含已签名的 AUV Safari 助手，因此不能通过 Safari 读取智能体；需要时请使用下载版。

### 1.0.7 新功能

- **主题可以另存到您选的位置，主题编辑器不再闪烁**（构建 2027010111）。
- **带角色时内存占用少了很多，海报上的数字不再挡脸**（构建 2027010108）。
- **用过额度以后，Grok 又能读到了**（构建 2026123106）。
- **设置向导和软件更新**（构建 2026123103）。一个窗口走完全部设置，先看隐私声明。以后的新构建可以在 设置 → 软件更新 里安装。
- **十三种整页海报，一个文件装下整套主题**（构建 2026123103），用于外观“我”。
- **第四种外观“我”**（构建 2026122902）。在主题编辑器里给每个智能体配上自己的角色和颜色，主题能存成文件分享。图由你自己的 AI 画，AUV 在你的 Mac 上抠图。[制作方法](docs/USER_MANUAL.md#6-菜单栏顺序和外观)
- **手动加满、会动的用量条和模拟器**（构建 2026122902）。在 设置 → 桌面助手 和 设置 → 模拟器 里。
- **Safari 之外，也支持 Google Chrome**（构建 2026122319）。在 设置 → 浏览器 里选 AUV 用哪个读取网页用量，并查看助手是否连上、哪些网站需要登录。扩展随 AUV 附带，只需加载一次。[Chrome 设置方法](docs/USER_MANUAL.md#3-通过浏览器读取的智能体)
- **设置里有了单独的“语言与外观”**（构建 2026122401），每种外观都有预览图。
- **Chrome 扩展会说明自己在做什么**（构建 2026122320）。点它的图标，就能看到 AUV 有没有连上、它读取什么。
- **读取失败会直接说明**（构建 2026122319），不再让旧数字看起来像新的。
- **Grok、LibTV 和即梦。** Grok 的套餐自带额度、LibTV 的积分和按项目的消耗、即梦的积分，都从各自的网页读取。默认关闭，在 设置 → 智能体 → 网页用量 里打开。
- **WorkBuddy 积分**从它的网页读取，用量条显示估算比例，另有每小时积分用量。
- **超小模式。** 桌面助手的一个选项：每个智能体一个小表盘，两个一排。还可以限制最多显示几个，并让快用完的始终显示。
- **休息提醒。** 默认关闭。连续使用 30 分钟到 2 小时后提醒你歇一会儿。
- **Safari 助手会自己恢复。** 所有通过 Safari 读取的智能体共用一条提示，助手缺失时 AUV 会装回。
- **分区工会检查加密的开发卷：** 硬盘没有正常断开过时，先检查再装载。

[1.0.7 更新说明](docs/releases/AUV_Mac_1.0.7.md#中文)

### 1.0 新功能

- **处处同一张用量卡片。** 主窗口、菜单栏下拉面板和桌面助手显示同一张卡片：上方 5 小时额度，下方 7 天额度，各带重置时间。
- **外观。** 设置 → 语言与外观：**标准**、**侘寂**、**粗野主义**，各有自己的欢迎音。外观只改变 AUV 的样子。
- **顶栏挪到窗口按钮旁。** 导航和操作紧挨红绿灯，整个窗口一个颜色。
- **Gemini 与 Antigravity。** 通过 Safari 助手读取 Gemini 用量；通过官方命令行工具读取 Antigravity 额度。
- **关掉的智能体可从设置找回。** 关闭监控的智能体列在 设置 → 智能体 → 已关闭，旁边有“打开”按钮。

| 标准 | 侘寂 | 粗野主义 |
| --- | --- | --- |
| ![标准外观](docs/images/auv-1.0/look-standard-zh.png) | ![侘寂外观](docs/images/auv-1.0/look-wabisabi-zh.png) | ![粗野主义外观](docs/images/auv-1.0/look-brutalist-zh.png) |

[1.0.0 更新说明](docs/releases/AUV_Mac_1.0.0.md#中文)

### 三个功能区

| 功能区 | 能做什么 |
| --- | --- |
| **AUV** | 查看已连接智能体提供的账户额度，以及明确标注的本地估算。支持主窗口、菜单栏和桌面助手。 |
| **ThreadOS · 线程工** | 为开发团队选择模型与思考档位，生成一条指令，复制给项目的 Leader 执行。 |
| **Sectorium · 分区工** | 在 Mac 上创建或登记文件型 APFS 开发卷，装载、卸载开发卷，或安全断开整个外接硬盘。 |

支持中英文、明暗主题、三种外观（标准、侘寂、粗野主义）和键盘操作。可显示的数据取决于智能体及账户；取不到的数值保持未知，本地费用估算不等于订阅账单。

### Mac 快速开始

1. [下载 DMG](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.dmg)，双击打开。
2. 将 **`AUV.app`** 拖到旁边的 **Applications** 快捷方式上，即放入 Mac 内置盘的**“应用程序”**文件夹。也可下载 [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2027010111/AUV_Mac_1.0.7_Universal.zip)。“应用程序”里旧的 `UMA.app` 会在新版第一次打开时移到废纸篓。
3. 打开 AUV。查看 Codex 额度时，先安装官方 Codex 并用 ChatGPT 账户登录，再在 AUV 中允许本机连接，点击**“扫描智能体”**，再点**“全部刷新”**。

升级前先正常退出旧版，再替换应用，保留已有设置。当前 Mac 版本为 **1.0.7**，构建号 **2027010111**，已完成 Developer ID 签名和 Apple 公证。

通用包包含 Apple silicon 与 Intel 版本。包验证在 macOS 27.2 的 Apple silicon Mac 上进行，并通过 Rosetta 2 运行 Intel 程序。尚未在 Intel 实机或 macOS 14/15 上测试。[兼容性详情](docs/MAC_COMPATIBILITY.md#中文)。

### Codex 用量

AUV 显示本机 Codex 返回的账户额度，不统计 ChatGPT 网页消息数。0.17.2 改善了不同 Codex 版本的连接兼容性；缺少可选 token 统计时，已取得的账户额度仍能显示。

已经登录却看不到额度时，请查看[首次连接与排错](docs/FIRST_INSTALL_TROUBLESHOOTING.md#中文)。各智能体仍需自己的受支持账户与连接设置。

### Claude 用量

Claude 额度条在余量偏低时变红、充足时变绿。Claude 不报告订阅方案，AUV 也不猜测，请在 Claude 智能体设置中将 **Claude 方案**设为 Pro 或 Max；未设置前保持中性灰色。在 Claude 智能体设置中打开 **Token 费用估算**，且本机存在本地 Claude Code 活动时，Claude 页面还会显示近 7 天与累计的 API 等效费用估算，依据令牌总量和公开价目表在本机计算。该数值属于估算而非订阅账单，也不会读取任何账单或支付信息。

### 线程工：选择、复制、执行

在 Mac 上，从 Codex 的设置中打开线程工。分别设置各角色的模型与思考档位，查看指令后点击**“生成并复制”**，粘贴给负责项目的 Leader。AUV 不会自行派发任务或修改其他应用的设置。

[线程工指南](https://shaotinghe.com/threados/)

### 分区工：装载、卸载、断开

开发卷是存放在硬盘上的 APFS 镜像文件，创建时不会重新分区或格式化物理硬盘。已有镜像可以直接登记使用。

| 操作 | 含义 |
| --- | --- |
| **Load · 装载** | 挂载开发卷，开始工作。 |
| **Unload · 卸载** | 卸载开发卷，母盘保持连接，之后可以再次装载。 |
| **Disconnect · 断开** | 安全弹出整个外接硬盘，完成后可以拔线。 |

切换页面不会丢失已登记的开发卷。分区工使用 macOS 磁盘变化通知，并每五分钟检查状态一致性。若应用仍占用硬盘，先处理占用再重试；断开成功前请保持硬盘连接。

基本的装载→卸载→再次装载及断开流程，已在本次外接硬盘环境中确认可用。这不代表所有硬盘和文件系统都经过测试。请保留重要数据备份。[分区工指南](https://shaotinghe.com/sectorium/)。

### Windows 0.18.7

构建号 **20261116.1**。全部解压 ZIP 后运行 **AUV.exe**，在 AUV.exe 文件属性 → 详细信息确认 0.18.7。已包含 .NET 桌面运行时；可选 WorkBuddy 连接需 WebView2 Runtime。**全部刷新**会刷新所有智能体，也可每 5–60 分钟自动刷新；拖动智能体即可排序；线程工从 Codex 设置进入；界面支持中英文。Claude 的精确额度通过 Chrome 或 Edge 中的 **AUV 浏览器伴侣**读取：在 Claude 页面选择“连接 Claude”，按三步清单从 AUV 文件夹中的 `BrowserCompanion\extension` 加载扩展并登录 claude.ai 即可。Claude 额度条与 Codex 颜色相同。**Ctrl+Shift+Q** 完全退出。升级请保留 **%LOCALAPPDATA%\AUV.Windows.UI.Preview**，0.18.6、0.18.5、0.18.4 和 0.16.x 的设置会原样沿用。

Codex 只读用量已接入；WorkBuddy 同步为试验功能；Claude 的 5 小时与每周额度由浏览器伴侣从 claude.ai 用量页读取（支持英文或中文界面），默认关闭，登录状态留在浏览器中；Claude Code 本地估算和 Antigravity 在 Windows 上没有读数。线程工可生成和复制，接收端与真实 Ultra 执行未验证。分区工**仅为界面，存储后台未实现，磁盘操作禁用**。详见[Windows 安装指南](docs/INSTALLATION.md#windows-中文安装指南)。

[Windows 更新说明](docs/releases/AUV_Win_0.18.7.md#中文) · [浏览器伴侣使用说明](windows/docs/claude-browser-companion.md#中文) · [反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

## 致谢

感谢两位朋友：

- **[@ower93](https://github.com/ower93)**：2026 年 7 月参与了一个下拉式 Codex 用量监视器的最初版本，给了 AUV 灵感。
- **[@eros69991-beep](https://github.com/eros69991-beep)**（Kai）：2026 年 12 月写了读取 Grok 和即梦用量的部分，以及不用 Xcode 就能运行的测试。

### 角色形象

制作和试用自定义主题时用到的四个智能体角色，形象出自 **ZipZipPipe**（[B 站原帖](https://www.bilibili.com/opus/1233069202138464289)）。仅用于非商业用途，不随应用分发；权利归原作者所有。
