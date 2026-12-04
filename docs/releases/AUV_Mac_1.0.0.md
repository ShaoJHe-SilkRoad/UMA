# AUV Mac 1.0.0

**Build 2026120401 · macOS 14+ · Universal for Apple silicon and Intel.**

[Download the Mac app (DMG)](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.0/AUV_Mac_1.0.0_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.0/AUV_Mac_1.0.0_Universal.zip) · [Install or upgrade](../INSTALLATION.md#mac-installation-guide) · [Compatibility](../MAC_COMPATIBILITY.md)

| Standard | Wabi-sabi | Brutalist |
| --- | --- | --- |
| ![Standard look](../images/auv-1.0/look-standard-en.png) | ![Wabi-sabi look](../images/auv-1.0/look-wabisabi-en.png) | ![Brutalist look](../images/auv-1.0/look-brutalist-en.png) |

## What's new

AUV 1.0 shows every agent's allowance as one usage card, adds two appearance packs, and reads Gemini.

This build, published on 3 December, replaces every earlier 1.0 package: 1.0.0 builds 2026112605 and 2026112607, and the 1.0.1 that was withdrawn. It fixes Claude's sign-in loop in Safari (below). In build 2026112605 the main window's content also sat under the title bar, so headings were hidden and clicks could land on the wrong control. If you installed any of them, install this one.

- **One usage card everywhere.** The main window, the menu bar drop-down and the desktop assistant show the same card: the 5-hour level on top, the 7-day level beneath it, each with its reset time, and the remaining share as one large figure. Colours follow how much is left. An estimate carries "≈".
- **Agent pages in one column.** Each agent's page holds its usage card, its figures, its connection and source, and its own settings, so the separate settings sheet is gone.
- **Appearance packs.** Settings → General → Look offers **Standard**, **Wabi-sabi** and **Brutalist**. A pack changes only how AUV is drawn: type, colour, surfaces and controls across the main window, Settings, Sectorium, the drop-down and the desktop assistant. Each pack plays its own welcome sound when you choose it.
  - **Wabi-sabi:** stone and charcoal grounds, natural dyes (moss, ochre, rust), Mincho titles and space instead of boxes; an out-of-date reading fades like patina.
  - **Brutalist:** concrete grounds, 2-point ink rules and heavy figures; the tier shows as a solid block where the level ends, hollow when the reading is out of date.
- **The bar sits beside the window buttons.** The AUV / Sectorium switch, Refresh All and Global Settings are in the title bar next to the traffic lights, and the whole window is one colour. Settings works the same way.
- **A smaller desktop assistant.** The Regular card is 240 × 58 points, 80% of its former size, in every look.
- **Gemini.** Gemini's usage on gemini.google.com is read through the Safari Bridge, and it has its own card. Turn it on in Settings → Agents.
- **Antigravity is back.** Google Antigravity's allowance is read from its official command-line tool.
- **Turned-off agents come back from Settings.** Turning an agent's monitoring off removes it from every surface, its own page included. Settings → Agents now lists it under **Turned Off** with **Turn On** beside it; Gemini keeps its switch under Web Usage.
- **Claude signed out in Safari no longer loops.** When Safari wasn't signed in to claude.ai, the page AUV opened to read Claude landed on Claude's sign-in page and closed itself while you were signing in, then asked again next time. Now that page closes at once, and Claude's page says **Sign In to Claude in Safari**. Choose it, sign in, and AUV reads the figures by itself within about half a minute. While signed out, AUV checks only every 30 minutes instead of opening claude.ai on every timed sync.
- **Safari Bridge settings.** Claude's and Gemini's pages show the Safari Bridge's version. When it isn't the version AUV needs, **Force Reinstall** and **Force Uninstall** appear there; when it is, they stay hidden.

<p align="center"><img src="../images/auv-1.0/settings-agents-en.png" width="480" alt="Settings › Agents with Google Antigravity under Turned Off"></p>

The Safari Bridge inside AUV is now **UMA Safari Bridge 0.15.2**. AUV replaces an older Bridge by itself when it starts, and removes any extra copies. Safari may ask you to allow the extension on claude.ai again.

How usage figures are calculated is unchanged.

## Verification and limits

Package checks ran on macOS 27.2 on Apple silicon. AUV and the Safari Bridge inside it are each Developer ID signed, Apple notarized and stapled, and so is the DMG. The main window and Settings were checked on screen: rows, the scan button, the bar and the settings panes sit and respond where they are drawn, and Turn On brings a turned-off agent back. The full test suite ran with only known, unrelated failures.

- **Not tried live:** full screen; physical Intel Macs and macOS 14/15; signing in to Claude from a signed-out Safari (covered by automated tests).
- **Window minimum:** with the bar in the title bar, macOS keeps the main window at least 528 points tall.

[Windows is at 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win) and is released separately.

## Download identity

- File: `AUV_Mac_1.0.0_Universal.dmg`
- Size: **18,877,017 bytes**
- SHA-256:

```text
da0c1fde8e2a2d4816c3fd60abc0b44dad1ef924dc95dc864bc646c99e208211
```

- File: `AUV_Mac_1.0.0_Universal.zip`
- Size: **18,660,084 bytes**
- SHA-256:

```text
fff82cc31cb65ad57979747fca68963d4b8c932d89dad591c66237ca3c0408f2
```

[Connection troubleshooting](../FIRST_INSTALL_TROUBLESHOOTING.md) · [Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

---

## 中文

**构建号 2026120401 · macOS 14 及以上 · Apple silicon / Intel 通用包。**

[下载 Mac 应用（DMG）](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.0/AUV_Mac_1.0.0_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.0/AUV_Mac_1.0.0_Universal.zip) · [安装与升级](../INSTALLATION.md#mac-中文安装指南) · [兼容性说明](../MAC_COMPATIBILITY.md#中文)

| 标准 | 侘寂 | Brutalist |
| --- | --- | --- |
| ![标准外观](../images/auv-1.0/look-standard-zh.png) | ![侘寂外观](../images/auv-1.0/look-wabisabi-zh.png) | ![Brutalist 外观](../images/auv-1.0/look-brutalist-zh.png) |

### 本版更新

AUV 1.0 用同一张用量卡片显示每个智能体的额度，新增两套外观包，并支持读取 Gemini。

本构建于 12 月 3 日发布，取代之前所有 1.0 安装包：1.0.0 构建号 2026112605 和 2026112607，以及已撤回的 1.0.1。它修复了 Safari 里 Claude 反复要求登录的问题（见下）。构建号 2026112605 中主窗口内容还被压到标题栏下面，标题被遮住，点击也可能落到别的控件上。装过其中任何一个的，请安装本构建。

- **处处同一张用量卡片。** 主窗口、菜单栏下拉面板和桌面助手显示同一张卡片：上方是 5 小时额度，下方是 7 天额度，各带重置时间，剩余比例用一个大数字显示。颜色随剩余多少变化；估算值带“≈”。
- **智能体页改为单栏。** 每个智能体的页面里依次是用量卡片、统计数字、连接与来源，以及它自己的设置；原来单独弹出的设置面板不再需要。
- **外观包。** 设置 → 通用 → 外观包，可选 **标准**、**侘寂**、**Brutalist**。外观包只改变 AUV 的样子：主窗口、设置、分区工、下拉面板和桌面助手的字体、颜色、底色与控件。选中时会播放该外观的欢迎音。
  - **侘寂：** 石色与炭色底，苔绿、赭石、铁锈等天然染色，明朝体标题，用留白代替方框；过期的读数像包浆一样变淡。
  - **Brutalist：** 混凝土底色、2pt 墨线和粗重数字；额度档位用实心色块标在用量尽头，读数过期时变为空心。
- **顶栏挪到红绿灯旁边。** “AUV / 分区工”切换、“全部刷新”和“全局设置”放进标题栏，紧挨窗口按钮，整个窗口一个颜色。设置窗口也一样。
- **桌面助手更小。** 常规卡片为 240 × 58 点，是原来的 80%，三种外观都一样。
- **Gemini。** 通过 Safari 助手读取 gemini.google.com 上的 Gemini 用量，并有自己的卡片。在 设置 → 智能体 中开启。
- **Antigravity 回归。** 通过 Google Antigravity 官方命令行工具读取其额度。
- **关掉的智能体可从设置找回。** 关闭某个智能体的监控后，它会从所有界面消失，包括它自己的页面。现在 设置 → 智能体 会把它列在**“已关闭”**下，旁边有**“打开”**按钮；Gemini 的开关仍在“网页用量”里。
- **Safari 未登录 Claude 时不再循环。** 以前 Safari 没登录 claude.ai 时，AUV 打开的读取页会跳到 Claude 登录页，你登录到一半它就自己关掉，下次又要求登录。现在这个页面会立即关闭，Claude 页显示**“在 Safari 登录 Claude”**。点它，登录后不用再做什么，AUV 大约半分钟内会自己读到数据。未登录期间，AUV 每 30 分钟才检查一次，不再每次定时同步都打开 claude.ai。
- **Safari 助手设置。** Claude 和 Gemini 页会显示 Safari 助手的版本。版本不对时会出现**“强制重装”**和**“强制卸载”**；已是最新版本时不显示。

<p align="center"><img src="../images/auv-1.0/settings-agents-zh.png" width="480" alt="设置 › 智能体，Google Antigravity 位于“已关闭”"></p>

AUV 内置的 Safari 助手更新为 **UMA Safari 助手 0.15.2**。AUV 启动时会自动替换旧版助手，并删掉多余的副本。Safari 可能会再次要求你允许扩展访问 claude.ai。

用量数值的计算方式不变。

### 验证范围与限制

包验证在 macOS 27.2 的 Apple silicon Mac 上完成。AUV 及其内置的 Safari 助手均已完成 Developer ID 签名、Apple 公证与票据装订，DMG 本身也一样。主窗口和设置窗口已在屏幕上检查：列表行、扫描按钮、顶栏和各设置页的位置与点击一致，“打开”能找回已关闭的智能体。全量测试中只有已知、与本版无关的失败。

- **未实测：** 全屏；Intel 实机；macOS 14/15；在未登录的 Safari 里登录 Claude（已有自动化测试覆盖）。
- **窗口最小高度：** 顶栏放进标题栏后，macOS 要求主窗口至少 528 点高。

[Windows 版为 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win)，单独发布。

### 下载文件

- 文件：`AUV_Mac_1.0.0_Universal.dmg`
- 大小：**18,877,017 字节**
- SHA-256：

```text
da0c1fde8e2a2d4816c3fd60abc0b44dad1ef924dc95dc864bc646c99e208211
```

- 文件：`AUV_Mac_1.0.0_Universal.zip`
- 大小：**18,660,084 字节**
- SHA-256：

```text
fff82cc31cb65ad57979747fca68963d4b8c932d89dad591c66237ca3c0408f2
```

[连接排错](../FIRST_INSTALL_TROUBLESHOOTING.md#中文) · [反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)
