# AUV Mac 1.0.1

**Build 2026120402 · macOS 14+ · Universal for Apple silicon and Intel.**

[Download the Mac app (DMG)](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.1/AUV_Mac_1.0.1_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.1/AUV_Mac_1.0.1_Universal.zip) · [Install or upgrade](../INSTALLATION.md#mac-installation-guide) · [Compatibility](../MAC_COMPATIBILITY.md)

| Standard | Wabi-sabi | Brutalist |
| --- | --- | --- |
| ![Standard look](../images/auv-1.0/look-standard-en.png) | ![Wabi-sabi look](../images/auv-1.0/look-wabisabi-en.png) | ![Brutalist look](../images/auv-1.0/look-brutalist-en.png) |

## What's new

1.0.1 fixes Claude's sign-in loop in Safari. Please update if you use Claude.

- **Claude signed out in Safari no longer loops.** When Safari wasn't signed in to claude.ai, the page AUV opened to read Claude landed on Claude's sign-in page and closed itself while you were signing in, then asked again next time. Now that page closes at once, and Claude's page says **Sign In to Claude in Safari**. Choose it, sign in, and AUV reads the figures by itself within about half a minute. While signed out, AUV checks only every 30 minutes instead of opening claude.ai on every timed sync.
- **The Safari Bridge keeps itself up to date.** The Safari Bridge inside AUV is now **UMA Safari Bridge 0.15.2**. AUV replaces an older Bridge by itself when it starts, and removes any extra copies. Safari may ask you to allow the extension on claude.ai again.
- **Safari Bridge settings.** Claude's and Gemini's pages show the Safari Bridge's version. When it isn't the version AUV needs, **Force Reinstall** and **Force Uninstall** appear there; when it is, they stay hidden.

Everything else is as in [1.0.0](AUV_Mac_1.0.0.md): one usage card on every surface, the Standard, Wabi-sabi and Brutalist looks with their welcome sounds, the bar beside the window buttons, Gemini through the Safari Bridge, Antigravity, and Turned Off in Settings → Agents.

## Verification and limits

Package checks ran on macOS 27.2 on Apple silicon. AUV and the Safari Bridge inside it are each Developer ID signed, Apple notarized and stapled, and so is the DMG. On this Mac, AUV replaced the installed Safari Bridge 0.15.1 with 0.15.2 by itself at launch. The full test suite ran with only known, unrelated failures.

- **Not tried live:** signing in to Claude from a signed-out Safari (covered by automated tests); full screen; physical Intel Macs and macOS 14/15.
- **Window minimum:** with the bar in the title bar, macOS keeps the main window at least 528 points tall.

[Windows is at 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win) and is released separately.

## Download identity

- File: `AUV_Mac_1.0.1_Universal.dmg`
- Size: **18,877,027 bytes**
- SHA-256:

```text
64253df704fa3e5070cbe8afe272becab28c32e20d5d42217ea2678c0b73a017
```

- File: `AUV_Mac_1.0.1_Universal.zip`
- Size: **18,660,081 bytes**
- SHA-256:

```text
7e6c30b498cc1727f313bb59304021b5ad2a30291475150c4bb9ac042b219535
```

[Connection troubleshooting](../FIRST_INSTALL_TROUBLESHOOTING.md) · [Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

---

## 中文

**构建号 2026120402 · macOS 14 及以上 · Apple silicon / Intel 通用包。**

[下载 Mac 应用（DMG）](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.1/AUV_Mac_1.0.1_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.1/AUV_Mac_1.0.1_Universal.zip) · [安装与升级](../INSTALLATION.md#mac-中文安装指南) · [兼容性说明](../MAC_COMPATIBILITY.md#中文)

| 标准 | 侘寂 | Brutalist |
| --- | --- | --- |
| ![标准外观](../images/auv-1.0/look-standard-zh.png) | ![侘寂外观](../images/auv-1.0/look-wabisabi-zh.png) | ![Brutalist 外观](../images/auv-1.0/look-brutalist-zh.png) |

### 本版更新

1.0.1 修复 Safari 里 Claude 反复要求登录的问题。用 Claude 的请更新。

- **Safari 未登录 Claude 时不再循环。** 以前 Safari 没登录 claude.ai 时，AUV 打开的读取页会跳到 Claude 登录页，你登录到一半它就自己关掉，下次又要求登录。现在这个页面会立即关闭，Claude 页显示**“在 Safari 登录 Claude”**。点它，登录后不用再做什么，AUV 大约半分钟内会自己读到数据。未登录期间，AUV 每 30 分钟才检查一次，不再每次定时同步都打开 claude.ai。
- **Safari 助手自动更新。** AUV 内置的 Safari 助手更新为 **UMA Safari 助手 0.15.2**。AUV 启动时会自动替换旧版助手，并删掉多余的副本。Safari 可能会再次要求你允许扩展访问 claude.ai。
- **Safari 助手设置。** Claude 和 Gemini 页会显示 Safari 助手的版本。版本不对时会出现**“强制重装”**和**“强制卸载”**；已是最新版本时不显示。

其余与 [1.0.0](AUV_Mac_1.0.0.md#中文) 相同：处处同一张用量卡片；标准、侘寂、Brutalist 三套外观及各自的欢迎音；顶栏挪到窗口按钮旁；通过 Safari 助手读取 Gemini；Antigravity；设置 → 智能体 →“已关闭”。

### 验证范围与限制

包验证在 macOS 27.2 的 Apple silicon Mac 上完成。AUV 及其内置的 Safari 助手均已完成 Developer ID 签名、Apple 公证与票据装订，DMG 本身也一样。在这台 Mac 上，AUV 启动时自动把已装的 Safari 助手 0.15.1 换成了 0.15.2。全量测试中只有已知、与本版无关的失败。

- **未实测：** 在未登录的 Safari 里登录 Claude（已有自动化测试覆盖）；全屏；Intel 实机；macOS 14/15。
- **窗口最小高度：** 顶栏放进标题栏后，macOS 要求主窗口至少 528 点高。

[Windows 版为 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win)，单独发布。

### 下载文件

- 文件：`AUV_Mac_1.0.1_Universal.dmg`
- 大小：**18,877,027 字节**
- SHA-256：

```text
64253df704fa3e5070cbe8afe272becab28c32e20d5d42217ea2678c0b73a017
```

- 文件：`AUV_Mac_1.0.1_Universal.zip`
- 大小：**18,660,081 字节**
- SHA-256：

```text
7e6c30b498cc1727f313bb59304021b5ad2a30291475150c4bb9ac042b219535
```

[连接排错](../FIRST_INSTALL_TROUBLESHOOTING.md#中文) · [反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)
