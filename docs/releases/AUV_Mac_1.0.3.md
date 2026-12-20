# AUV Mac 1.0.3

**Universal · macOS 14+ · signed and notarized · [中文](#中文)**

[Download AUV_Mac_1.0.3_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.3/AUV_Mac_1.0.3_Universal.dmg) · [Install or upgrade](../INSTALLATION.md)

1.0.3 is the installer for the 1.0.3S source published on 15 December 2026: version 1.0.3, build 2026121502, with the AUV Safari Bridge 0.15.4 inside. The main window shows **AUV 1.0.3S**.

## What changed since 1.0.2

- **The app is called AUV everywhere.** `UMA.app` is now `AUV.app`, and the UMA Safari Bridge is now the AUV Safari Bridge. Run from an Applications folder, AUV moves an old `UMA.app` to the Trash. Your settings stay.
- **Claude's 7-day figure is back.** claude.ai changed its usage page in December 2026, and the 7-day figure went missing. AUV reads the new page.
- **More than one Claude account.** When Safari is signed in to another Claude account, AUV clears the earlier account's figures instead of mixing the two. If Claude Code uses a different account from Safari, its figures are left out and the card says so. AUV tells accounts apart only by the moment their week resets; it reads no name or address.
- **Old Safari Bridge copies are replaced cleanly.** A copy that does not quit when asked is ended, so it no longer blocks the update. When Safari does not answer the companion, Claude's page offers **Open Safari Settings** instead of waiting without end.
- **Gemini and Claude wait for each other in Safari**, so one no longer makes the other's read fail.
- **AUV's own mark** is in the header of the menu bar drop-down.
- **The build script makes a complete app.** It used to leave out the agent logos and the helpers behind Claude Local Smart and Sectorium.

## Verification and limits

The full test suite passes on macOS 27.2 on Apple silicon. Physical Intel Macs and macOS 14/15 have not been tested.

---

## 中文

**通用包 · macOS 14 及以上 · 已签名并通过公证**

[下载 AUV_Mac_1.0.3_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.3/AUV_Mac_1.0.3_Universal.dmg) · [安装与升级](../INSTALLATION.md#中文安装指南)

1.0.3 是 2026 年 12 月 15 日公开的 1.0.3S 源码的安装包：版本 1.0.3，构建号 2026121502，内含 AUV Safari 助手 0.15.4。主窗口显示 **AUV 1.0.3S**。

### 自 1.0.2 以来的变化

- **名称统一为 AUV。** `UMA.app` 改为 `AUV.app`，UMA Safari 助手改为 AUV Safari 助手。AUV 从“应用程序”文件夹运行时，会把旧的 `UMA.app` 移到废纸篓。设置保留。
- **Claude 的 7 天额度恢复显示。** claude.ai 在 2026 年 12 月改了用量页，7 天额度因此消失；AUV 已能读取新页面。
- **识别多个 Claude 账号。** Safari 换成另一个 Claude 账号登录后，AUV 会清除前一个账号的读数，不再混在一起。Claude Code 与 Safari 使用不同账号时，卡片会说明，并且不计入 Claude Code 的读数。AUV 只凭每周重置的时刻区分账号，不读取姓名或邮箱。
- **干净地替换旧的 Safari 助手。** 旧助手不响应退出时会被结束，不再妨碍更新。Safari 没有回应时，Claude 页面会提供“打开 Safari 设置”，不再一直等待。
- **Gemini 与 Claude 在 Safari 中互相等待**，不再导致对方读取失败。
- **菜单栏下拉面板的标题** 换成了 AUV 自己的图标。
- **构建脚本现在会生成完整的 App。** 以前会漏掉智能体图标，以及 Claude 本地智能和 Sectorium 所需的组件。

### 验证与限制

完整测试在 macOS 27.2 的 Apple silicon Mac 上通过。尚未在 Intel 实机或 macOS 14/15 上测试。
