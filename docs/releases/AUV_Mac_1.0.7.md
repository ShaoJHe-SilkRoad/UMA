# AUV Mac 1.0.7

**Universal · macOS 14+ · signed and notarized · [中文](#中文)**

[Download AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122401/AUV_Mac_1.0.7_Universal.dmg) · [Install or upgrade](../INSTALLATION.md) · [User manual](../USER_MANUAL.md)

Version 1.0.7, build 2026122401, with the AUV Safari Bridge 0.15.8 inside. 1.0.7 follows 1.0.3. The first build of 1.0.7, 2026122206, came out on 22 December 2026.

## New in build 2026122401 (24 December 2026)

- **Look & Language has a pane of its own in Settings.** The three looks are shown side by side, each with a picture of its cards. Light or dark is below them, and so is the language, which used to be under General.
- Nothing else changes, and your settings stay as they are. The Chrome extension is still 1.3.0 and the Safari Bridge 0.15.8, so there is nothing to set up again.

## New in build 2026122320 (24 December 2026)

- **The Chrome extension explains itself.** Click its icon to see whether AUV is connected and what it reads. It is now 1.3.0, and [has a privacy policy of its own](https://shaotinghe.com/auv/privacy/extension/). If you already use it, it updates by itself: there is nothing to load again.
- **Ready for the Chrome Web Store.** AUV also accepts the extension's Chrome Web Store copy. It is not available there yet; loading the copy that comes inside AUV works as before.

## New in build 2026122319 (23 December 2026)

- **Google Chrome as well as Safari.** Settings → Browser chooses which one AUV reads through; it uses one, never both. The AUV Browser Companion extension comes inside AUV and is loaded by hand once, in Chrome's Developer mode. It is not in the Chrome Web Store. Microsoft Edge, Arc and Brave are not supported on the Mac. [How to set up Chrome](../USER_MANUAL.md#3-agents-read-through-your-browser)
- **A failed read says so.** A refresh that brings no new figures is shown as failed, instead of leaving the old ones looking current.
- **Up to three web pages are read at once** through Chrome.
- **Reset times on Claude's usage page** are read in Chinese and English through Chrome.
- **LibTV's bar counts bought credits.** It is all your credits over a month's credits, and full at a month's worth or more.
- **Safari Bridge** is unchanged: 0.15.8. If you stay with Safari, there is nothing to set up again.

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

A full run of all 2,288 Mac tests passed on macOS 27.2 on Apple silicon. The Chrome extension's 37 checks pass too, and build 2026122320, whose page readers are the same, has read Claude, Gemini and LibTV through Chrome on our Mac. WorkBuddy, Grok and Jimeng were last read with build 2026122319. AUV, the Safari Bridge inside it and the DMG are signed and notarized by Apple.

- **Jimeng:** its page gives no total and no reset time, so the card shows only what is left.
- **Grok:** extra usage you buy is not counted.
- **Sectorium's settings:** one layout check, in English at the smallest window size, passes on some runs and fails on others, in this build and the one before. When it fails, the page can move sideways by the width of a scroll bar.
- Physical Intel Macs and macOS 14/15 have not been tested.

---

## 中文

**通用包 · macOS 14 及以上 · 已签名并通过公证**

[下载 AUV_Mac_1.0.7_Universal.dmg](https://github.com/ShaoJHe-SilkRoad/UMA/releases/download/v1.0.7-2026122401/AUV_Mac_1.0.7_Universal.dmg) · [安装与升级](../INSTALLATION.md#中文安装指南) · [用户手册](../USER_MANUAL.md#中文)

版本 1.0.7，构建号 2026122401，内含 AUV Safari 助手 0.15.8。上一个版本是 1.0.3。1.0.7 的第一个构建 2026122206 于 2026 年 12 月 22 日发布。

### 构建 2026122401 新增（2026 年 12 月 24 日）

- **设置里有了单独的“语言与外观”。** 三种外观并排显示，各有卡片预览图。下面是深浅色，语言也从“通用”搬到了这里。Brutalist 的中文名改为“粗野主义”。
- 其他功能不变，你的设置也会保留。Chrome 扩展仍是 1.3.0，Safari 助手仍是 0.15.8，不用重新设置。

### 构建 2026122320 新增（2026 年 12 月 24 日）

- **Chrome 扩展会说明自己在做什么。** 点它的图标，就能看到 AUV 有没有连上、它读取什么。扩展版本升到 1.3.0，并有了[自己的隐私政策](https://shaotinghe.com/auv/privacy/extension/#zh)。已经在用的话，它会自己更新，不用重新加载。
- **为 Chrome 应用商店做好准备。** AUV 也认得商店里的那份扩展。商店版现在还没开放；手动加载 AUV 附带的扩展，用法和以前一样。

### 构建 2026122319 新增（2026 年 12 月 23 日）

- **Safari 之外，也支持 Google Chrome。** 在 设置 → 浏览器 里选一个，AUV 只用这一个。扩展 AUV Browser Companion 随 AUV 附带，需要在 Chrome 的开发者模式下手动加载一次，没有上架 Chrome 应用商店。Mac 上不支持 Edge、Arc 和 Brave。[Chrome 设置方法](../USER_MANUAL.md#3-通过浏览器读取的智能体)
- **读取失败会直接说明。** 刷新后没有拿到新数字，就显示失败，不再让旧数字看起来像新的。
- **通过 Chrome 时最多同时读三个网页。**
- **通过 Chrome 时，Claude 用量页的重置时间中英文都能读。**
- **LibTV 的比例算上充值积分：** 全部积分除以每月积分，达到或超过就是满格。
- **Safari 助手**没有变，仍是 0.15.8。继续用 Safari 的话，不用重新设置。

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

2,288 项 Mac 测试在 macOS 27.2 的 Apple silicon Mac 上完整跑过一轮，全部通过。Chrome 扩展的 37 项检查也都通过，构建 2026122320 已在我们的 Mac 上通过 Chrome 读过 Claude、Gemini 和 LibTV，WorkBuddy、Grok 和即梦上次是用构建 2026122319 读的；读取网页的代码都和这个构建相同。AUV、内含的 Safari 助手和 DMG 都已签名并通过 Apple 公证。

- **即梦：** 网页不给总额和重置时间，卡片只显示剩余。
- **Grok：** 另外购买的用量不算在内。
- **分区工的设置：** 有一项布局检查（英文、最小窗口）时过时不过，这个构建和上一个都是这样。不过的时候，页面会横向多出一条滚动条的宽度。
- 尚未在 Intel 实机或 macOS 14/15 上测试。
