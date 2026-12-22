# AUV Mac 1.0.7

**Universal · macOS 14+ · signed and notarized · [中文](#中文)**

[Download AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7/AUV_Mac_1.0.7_Universal.dmg) · [Install or upgrade](../INSTALLATION.md) · [User manual](../USER_MANUAL.md)

Version 1.0.7, build 2026122206, with the AUV Safari Bridge 0.15.8 inside. 1.0.7 follows 1.0.3.

## What changed since 1.0.3

- **Grok, LibTV and Jimeng.** Grok's included allowance, LibTV's credits with spending by project, and Jimeng's credits, each read from its own web page in Safari. All three are off until you turn them on in Settings → Agents → Web Usage.
- **WorkBuddy credits** are read through Safari, with an estimated share for the bar and credits per hour.
- **Credits are numbers.** `12k` is 12,000 and `1M` is 1,000,000. A page that writes 1.2万 is read as 12,000.
- **Ultra Small.** An option for the Desktop Assistant: one small dial per agent, two in a row. You can also cap how many agents it shows and keep the ones running low in view.
- **Break reminders.** Off at first. AUV can remind you after 30 minutes to 2 hours of continuous use.
- **The Safari Bridge looks after itself.** One notice covers every agent that reads through Safari, and AUV restores a missing Bridge.
- **Refresh All** no longer skips agents that wait for Safari, and starts them one right after another.
- **Sectorium checks encrypted volumes** after an unclean removal, before it loads them.
- **A user manual**, in English and Chinese.

After the update, Safari may ask you to tick the AUV extension again, and to allow it on the websites of agents you add.

## Verification and limits

The full test suite passes on macOS 27.2 on Apple silicon. AUV, the Safari Bridge inside it and the DMG are signed and notarized by Apple.

- **Jimeng:** its page gives no total and no reset time, so the card shows only what is left.
- **Grok:** extra usage you buy is not counted.
- Physical Intel Macs and macOS 14/15 have not been tested.

---

## 中文

**通用包 · macOS 14 及以上 · 已签名并通过公证**

[下载 AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7/AUV_Mac_1.0.7_Universal.dmg) · [安装与升级](../INSTALLATION.md#中文安装指南) · [用户手册](../USER_MANUAL.md#中文)

版本 1.0.7，构建号 2026122206，内含 AUV Safari 助手 0.15.8。上一个版本是 1.0.3。

### 自 1.0.3 以来的变化

- **Grok、LibTV 和即梦。** Grok 的套餐自带额度、LibTV 的积分和按项目的消耗、即梦的积分，都从各自的网页通过 Safari 读取。默认关闭，在 设置 → 智能体 → 网页用量 里打开。
- **WorkBuddy 积分**通过 Safari 读取，用量条显示估算比例，另有每小时积分用量。
- **积分显示为数字。** `12k` 是 12,000，`1M` 是 1,000,000；网页上写 1.2万 的，按 12,000 读取。
- **超小模式。** 桌面助手的一个选项：每个智能体一个小表盘，两个一排。还可以限制最多显示几个，并让快用完的始终显示。
- **休息提醒。** 默认关闭。连续使用 30 分钟到 2 小时后提醒你歇一会儿。
- **Safari 助手会自己恢复。** 所有通过 Safari 读取的智能体共用一条提示，助手缺失时 AUV 会装回。
- **全部刷新**不再漏掉排队等 Safari 的智能体，读完一个立刻读下一个。
- **分区工会检查加密的开发卷：** 硬盘没有正常断开过时，先检查再装载。
- **用户手册**，中英文都有。

更新后，Safari 可能要你重新勾选 AUV 扩展，并允许它访问你新加的智能体网站。

### 验证与限制

完整测试在 macOS 27.2 的 Apple silicon Mac 上通过。AUV、内含的 Safari 助手和 DMG 都已签名并通过 Apple 公证。

- **即梦：** 网页不给总额和重置时间，卡片只显示剩余。
- **Grok：** 另外购买的用量不算在内。
- 尚未在 Intel 实机或 macOS 14/15 上测试。
