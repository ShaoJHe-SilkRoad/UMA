# AUV Mac 1.0.2

**Build 2026120501 · macOS 14+ · Universal for Apple silicon and Intel.**

[Download the Mac app (DMG)](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.2/AUV_Mac_1.0.2_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.2/AUV_Mac_1.0.2_Universal.zip) · [Install or upgrade](../INSTALLATION.md#mac-installation-guide) · [Compatibility](../MAC_COMPATIBILITY.md)

| Standard | Wabi-sabi | Brutalist |
| --- | --- | --- |
| ![Standard look](../images/auv-1.0/look-standard-en.png) | ![Wabi-sabi look](../images/auv-1.0/look-wabisabi-en.png) | ![Brutalist look](../images/auv-1.0/look-brutalist-en.png) |

## What's new

1.0.2 fixes Gemini turning itself off. Please update if you use Gemini.

- **Gemini stays on.** On some Macs, agent settings saved by an earlier build could no longer be read. AUV then started every agent with its default settings, and Gemini is off by default: it was missing from the sidebar, its switch was off after every launch, and turning it on didn't stick. AUV now reads those saved settings, corrects them and saves them again, so Gemini and your other agent settings stay as you left them.

Everything else is as in [1.0.1](AUV_Mac_1.0.1.md): the Claude sign-in fix, the self-updating UMA Safari Bridge 0.15.2 with Force Reinstall and Force Uninstall, and everything in [1.0.0](AUV_Mac_1.0.0.md).

## Verification and limits

Package checks ran on macOS 27.2 on Apple silicon. AUV and the Safari Bridge inside it are each Developer ID signed, Apple notarized and stapled, and so is the DMG. On this Mac, 1.0.2 was installed over 1.0.0 with the affected saved settings: Gemini came back on, appeared in the sidebar and read its 5-hour and 7-day figures through the Safari Bridge. The full test suite passed.

- **Not tried:** full screen; physical Intel Macs and macOS 14/15.
- **Known limit:** if Gemini's first read after launch fails (for example, Safari isn't open), AUV doesn't try Gemini again on its own timer. Choose **Refresh All** or **Sync Now** on Gemini's page.
- **Window minimum:** with the bar in the title bar, macOS keeps the main window at least 528 points tall.

[Windows is at 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win) and is released separately.

## Download identity

- File: `AUV_Mac_1.0.2_Universal.dmg`
- Size: **18,883,557 bytes**
- SHA-256:

```text
cfa458e376474eb501e0b99f8153bac07585577d620fef51531aad74b237bf68
```

- File: `AUV_Mac_1.0.2_Universal.zip`
- Size: **18,662,009 bytes**
- SHA-256:

```text
a3dad8df1d870b4817c0d6b3703b78709fb68bf0c2c14d78a343ba3e774320c2
```

[Connection troubleshooting](../FIRST_INSTALL_TROUBLESHOOTING.md) · [Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

---

## 中文

**构建号 2026120501 · macOS 14 及以上 · Apple silicon / Intel 通用包。**

[下载 Mac 应用（DMG）](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.2/AUV_Mac_1.0.2_Universal.dmg) · [ZIP](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.2/AUV_Mac_1.0.2_Universal.zip) · [安装与升级](../INSTALLATION.md#mac-中文安装指南) · [兼容性说明](../MAC_COMPATIBILITY.md#中文)

| 标准 | 侘寂 | Brutalist |
| --- | --- | --- |
| ![标准外观](../images/auv-1.0/look-standard-zh.png) | ![侘寂外观](../images/auv-1.0/look-wabisabi-zh.png) | ![Brutalist 外观](../images/auv-1.0/look-brutalist-zh.png) |

### 本版更新

1.0.2 修复 Gemini 自己关掉的问题。用 Gemini 的请更新。

- **Gemini 保持开启。** 在部分 Mac 上，旧版保存的智能体设置读不出来，AUV 就让所有智能体都用默认设置启动，而 Gemini 默认是关的：侧边栏里没有它，每次启动开关都是关的，打开了也保存不住。现在 AUV 能读出这些设置，修正后重新保存，Gemini 和其他智能体的设置都会保持你上次的样子。

其余与 [1.0.1](AUV_Mac_1.0.1.md#中文) 相同：Claude 登录修复、会自动更新的 UMA Safari 助手 0.15.2 及“强制重装”“强制卸载”，以及 [1.0.0](AUV_Mac_1.0.0.md#中文) 的全部内容。

### 验证范围与限制

包验证在 macOS 27.2 的 Apple silicon Mac 上完成。AUV 及其内置的 Safari 助手均已完成 Developer ID 签名、Apple 公证与票据装订，DMG 本身也一样。在这台 Mac 上，把 1.0.2 装在带有受影响设置的 1.0.0 之上：Gemini 恢复开启，出现在侧边栏，并通过 Safari 助手读到了 5 小时和 7 天的数据。全量测试通过。

- **未实测：** 全屏；Intel 实机；macOS 14/15。
- **已知限制：** 如果启动后 Gemini 的第一次读取失败（比如 Safari 没开），AUV 的定时刷新不会再自动读 Gemini。请点**“全部刷新”**，或在 Gemini 页点**“立即同步”**。
- **窗口最小高度：** 顶栏放进标题栏后，macOS 要求主窗口至少 528 点高。

[Windows 版为 0.18.7](https://github.com/ShaoJHe-SilkRoad/UMA/releases/tag/v0.18.7-win)，单独发布。

### 下载文件

- 文件：`AUV_Mac_1.0.2_Universal.dmg`
- 大小：**18,883,557 字节**
- SHA-256：

```text
cfa458e376474eb501e0b99f8153bac07585577d620fef51531aad74b237bf68
```

- 文件：`AUV_Mac_1.0.2_Universal.zip`
- 大小：**18,662,009 字节**
- SHA-256：

```text
a3dad8df1d870b4817c0d6b3703b78709fb68bf0c2c14d78a343ba3e774320c2
```

[连接排错](../FIRST_INSTALL_TROUBLESHOOTING.md#中文) · [反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)
