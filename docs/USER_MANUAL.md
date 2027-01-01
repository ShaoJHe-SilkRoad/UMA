# AUV User Manual / AUV 用户手册

[English](#english) · [中文](#中文) · [Install / 安装](INSTALLATION.md)

This manual covers AUV 1.0.7. 本手册对应 AUV 1.0.7。

## English

### 1. What AUV does

AUV shows how much of your AI agents' allowance is left. The same card appears in the main window, in the Quick Panel under the menu bar icon, and in the Desktop Assistant.

| Agent | What the card shows | Where it comes from |
| --- | --- | --- |
| Codex | 5-hour and 7-day allowance left | The Codex app on this Mac |
| Claude Code | 5-hour and 7-day allowance left | claude.ai in your browser; Local Smart for estimates in between |
| Gemini | Gemini App allowance left | gemini.google.com in your browser |
| Antigravity | 5-hour and weekly allowance left, by model group | Google's official command-line tool |
| WorkBuddy | Credits left | workbuddy.cn in your browser |
| LibTV | Credits left, reset time, credits spent by project | The LiblibAI credit details page in your browser |
| Grok | The included allowance of your plan left, weekly or monthly | grok.com in your browser |
| Jimeng | Credits left | jimeng.jianying.com in your browser |

Percentages are always what is **left**. Green means more than half, yellow 20 to 50 percent, red less than 20 percent. Blue means no limit. Credits are shown as numbers: `12k` is 12,000 and `1M` is 1,000,000. A page that writes 1.2万 is read as 12,000.

### 2. First steps

1. Install AUV in Applications and open it. See [Install AUV](INSTALLATION.md).
2. Follow AUV's setup window: choose your agents, read and agree to the privacy notice, pick a look, turn on AUV's extension in Safari or Chrome, and allow and sign in to each website. The row at the top takes you back to any page.
3. Choose **Refresh All**.

To go through it again, choose **Settings → Browser → Set Up Step by Step**. **Settings → Software Update** looks for newer builds and installs them.

### 3. Agents read through your browser

Claude, Gemini, WorkBuddy, LibTV, Grok and Jimeng are read from their own web pages, through Safari or Google Chrome. Choose which in **Settings → Browser**; AUV uses one, never both. The same page shows whether the helper is connected and which sites need you to sign in.

**Safari** uses a small helper, **AUV Safari Bridge**. AUV installs it for you. Set it up once:

1. Sign in to the agent's website in Safari yourself.
2. In Safari, open **Settings → Extensions** and tick the AUV extension.
3. Allow it on the agent's website when Safari asks.
4. In AUV, choose **Refresh All**.

**Chrome** uses the **AUV Browser Companion** extension. It comes inside AUV, and you load it yourself, once:

1. In AUV, open **Settings → Browser** and choose **Chrome**.
2. Choose **Open Page and Folder**. Turn on **Developer mode** at the top right of Chrome's page, then drag the folder **AUV Browser Companion** onto it.
3. Sign in to each agent's website in Chrome yourself.
4. In AUV, choose **Read Usage Now**.

Later versions of AUV update the extension by themselves. Its icon is blue while AUV reads through Chrome, brighter when Chrome is dark, and grey when AUV is closed, reads through Safari, or can't be reached. Click it to see whether AUV is connected and what the extension reads. Microsoft Edge, Arc and Brave are not supported on the Mac.

AUV opens the usage page in a background tab, reads only the figures, and closes the tab. It never reads your own tabs, passwords, cookies, conversations, prompts or your account name.

If a page can't be read, one notice at the top of the main window names the agents affected and has the button that fixes it. **Still not working? Every step by hand** lists the rest. If Safari lists the extension as off after a restart, tick it again.

**LibTV:** some plans come in more than one size. If AUV asks, pick your monthly credits, or leave it on Automatic. The bar is all your credits, bought ones too, over a month's credits, and is full at a month's worth or more.
**Grok:** extra usage you buy is not counted.
**Jimeng:** the page gives no total and no reset time, so the card shows only what is left.

### 4. Refreshing

- **Refresh All** reads every agent now. It is in the main window, the Quick Panel and the Desktop Assistant's right-click menu.
- **Settings → Refresh → Refresh automatically** does it every 5 to 60 minutes, and after the Mac wakes if you like. Web pages are read only while the browser you chose is open.
- A refresh that brings no new figures is shown as failed.

### 5. Desktop Assistant

Turn it on in **Settings → Desktop Assistant**. Drag it anywhere. Right-click it to open AUV, refresh, or change how it looks.

| Setting | What it does |
| --- | --- |
| Automatic | Full cards for a few agents, Minimalist for five or more |
| Regular | Always a full card for each agent |
| Minimalist | Always the small capsules |
| Ultra Small | Off at first. When on, Minimalist becomes small dials, two in a row. Automatic then uses Minimalist for four or five agents and Ultra Small for six or more. |
| Show at most | All agents, or the first 1 to 8 in your order |
| Always show agents running low | One that is running low takes the last place until it recovers |

**Fill Up by hand.** Off at first. After a reset or a top-up the card keeps its old reading, with a **FILL UP** button beside it. Click it to see the new one, with a sound. The main window and menu bar are always current.

Lost it? **Settings → Desktop Assistant → Reset Position**.

### 6. Menu bar, order and look

- **Settings → Menu Bar:** which agent the menu bar shows, and whether it shows a percentage.
- **Settings → Agents:** drag to arrange. **Turned Off** lists the agents you stopped monitoring; choose **Turn On** to bring one back.
- **Settings → Look & Language:** the look (Standard, Wabi-sabi or Brutalist, each with a picture), light or dark, and the language.

**Me: your own themes.** Choose **Me** in Settings → Look & Language, then **Theme Editor…**.

1. Pick an agent at the top left, or **All**.
2. Under **Make**, choose **Show the Prompt** if it is hidden. Copy the prompt and give it to an AI that draws, together with a picture of your character and AUV's template.
3. Put the finished picture in: drop it on the window, paste it, or use **Choose Pictures…**. AUV cuts it out on your Mac. Four pictures with one state on each go in together.
4. Click one of the four states to change it alone. **Colour**, **Layout** and **Type** change the rest.
5. **Save** keeps it under **Themes**, and **⋯ → Save As…** also puts it in a folder you choose, as an `.auvtheme` file that **Save** keeps up to date. Click a theme's folder to see it in the Finder. A click on a theme puts it on; drag it out to send it as an `.auvtheme` file, or open somebody else's.

With 30% or more left, a character changes between its two calm states every two to five minutes. Turn off **Layout → Always moving a little** to keep it still.

AUV does not draw, and gives your pictures to nobody else. Use only characters you may use, above all in a theme you share.

**Simulator.** **Settings → Simulator** plays resets and top-ups with made-up agents on the Desktop Assistant. Your real readings go on underneath.

### 7. Break reminder

Off at first. **Settings → General → Break Reminders** can remind you every 30 minutes to 2 hours of continuous use. About 20 minutes without use counts as a break. The message on the screen leaves by itself after 15 seconds, or when you click it. It needs automatic refresh, because AUV sees use only when it refreshes.

### 8. ThreadOS and Sectorium

- **ThreadOS** opens from Codex's settings. Choose a model and thinking level for each role, choose **Generate and Copy**, and paste the instruction to your Leader. [Guide](https://shaotinghe.com/threados/)
- **Sectorium** manages a development volume kept as a disk image. **Load** mounts it, **Unload** closes it, **Disconnect** ejects the whole external drive. After an unclean removal AUV checks the volume before it loads it, encrypted ones too. Wait for Disconnect to finish before you unplug. [Guide](https://shaotinghe.com/sectorium/)

### 9. Privacy

AUV keeps only usage figures. It does not keep passwords, tokens, cookies or conversations. **Settings → Privacy & Data** can clear the data kept on this Mac and export diagnostics with private details removed.

### 10. When something is wrong

| What you see | What to do |
| --- | --- |
| An agent is missing | Settings → Agents: look under Turned Off and Web Usage |
| Sign in required | Settings → Browser: sign in on that website, then Refresh All |
| Safari has not allowed the AUV extension | Safari → Settings → Extensions → AUV: allow the website |
| Chrome does not respond | Settings → Browser → Open Extensions Page: check that AUV Browser Companion is on |
| Old figures | Turn on automatic refresh and keep the browser you chose open |
| Codex shows nothing | [First connection and troubleshooting](FIRST_INSTALL_TROUBLESHOOTING.md) |

[Report a problem](https://github.com/ShaoJHe-SilkRoad/UMA/issues)

---

## 中文

### 1. AUV 做什么

AUV 告诉你各个 AI 智能体的额度还剩多少。主窗口、菜单栏图标下的快速面板和桌面助手显示同一张卡片。

| 智能体 | 卡片显示 | 数据来源 |
| --- | --- | --- |
| Codex | 5 小时和 7 天剩余额度 | 本机的 Codex 应用 |
| Claude Code | 5 小时和 7 天剩余额度 | 浏览器里的 claude.ai；两次读取之间由本地智能估算 |
| Gemini | Gemini App 剩余额度 | 浏览器里的 gemini.google.com |
| Antigravity | 按模型组分的 5 小时和每周剩余额度 | Google 官方命令行工具 |
| WorkBuddy | 剩余积分 | 浏览器里的 workbuddy.cn |
| LibTV | 剩余积分、重置时间、按项目的消耗 | 浏览器里的 LiblibAI 积分明细页 |
| Grok | 套餐自带额度的剩余，按周或按月 | 浏览器里的 grok.com |
| 即梦 | 剩余积分 | 浏览器里的 jimeng.jianying.com |

百分比一律是**剩余**。绿色是一半以上，黄色是 20% 到 50%，红色是不到 20%，蓝色是没有上限。积分显示为数字：`12k` 是 12,000，`1M` 是 1,000,000；网页上写 1.2万 的，按 12,000 读取。

### 2. 第一次使用

1. 把 AUV 装进“应用程序”并打开。见[安装说明](INSTALLATION.md#中文安装指南)。
2. 按 AUV 的设置窗口走：选智能体，阅读并同意隐私声明，选外观，在 Safari 或 Chrome 里打开 AUV 的扩展，再逐个允许并登录网站。点顶部那一排可以回到任何一页。
3. 点**“全部刷新”**。

想再走一遍，点 **设置 → 浏览器 → 逐步设置**。**设置 → 软件更新**会查找并安装新的构建。

### 3. 通过浏览器读取的智能体

Claude、Gemini、WorkBuddy、LibTV、Grok 和即梦从各自的网页读取，可以用 Safari，也可以用 Google Chrome。在 **设置 → 浏览器** 里选一个，AUV 只用这一个，不会两个都读。这一页还显示助手有没有连上、哪些网站需要登录。

**用 Safari：** 通过一个小助手 **AUV Safari Bridge** 读取，AUV 会自动安装它。只需设置一次：

1. 自己在 Safari 里登录该智能体的网站。
2. 打开 Safari 的 **设置 → 扩展**，勾选 AUV 扩展。
3. Safari 询问时，允许它访问该网站。
4. 回到 AUV 点**“全部刷新”**。

**用 Chrome：** 通过扩展 **AUV Browser Companion** 读取。它随 AUV 附带，需要自己加载一次：

1. 在 AUV 打开 **设置 → 浏览器**，选 **Chrome**。
2. 点**“打开扩展页和文件夹”**。在 Chrome 扩展页右上角打开**“开发者模式”**，再把文件夹 **AUV Browser Companion** 拖进页面。
3. 自己在 Chrome 里登录各个智能体的网站。
4. 回到 AUV 点**“立即读取用量”**。

以后更新 AUV，扩展会自己更新。AUV 用 Chrome 读取时图标是蓝色，Chrome 是深色时更亮；AUV 没开、改用 Safari 或连接断了时是灰色。点一下图标，可以看到 AUV 有没有连上、扩展读取什么。Mac 上不支持 Edge、Arc 和 Brave。

AUV 在后台标签页打开用量页，只读数字，读完就关。它不读你自己的标签页、密码、Cookie、对话、提示词和账号名。

读不到时，主窗口顶部会有一条提示，写明受影响的智能体，并给出修复按钮；**“还是不行？手动修复步骤”**里有其余做法。Safari 重启后如果扩展变成未勾选，重新勾上即可。

**LibTV：** 有的档位有几种积分数。AUV 问到时选一下，或保持“自动”。比例是全部积分（含充值）除以每月积分，达到或超过就是满格。
**Grok：** 另外购买的用量不算在内。
**即梦：** 网页不给总额和重置时间，所以卡片只显示剩余。

### 4. 刷新

- **全部刷新** 立即读取所有智能体。主窗口、快速面板和桌面助手的右键菜单里都有。
- **设置 → 刷新 → 自动刷新** 每 5 到 60 分钟读取一次，也可以在 Mac 唤醒后读取。网页类智能体只在你选的浏览器开着时读取。
- 刷新后没有拿到新数字，就算失败，AUV 会显示出来。

### 5. 桌面助手

在 **设置 → 桌面助手** 打开，可拖到任意位置。右键可以打开 AUV、全部刷新或改显示方式。

| 设置 | 作用 |
| --- | --- |
| 自动 | 智能体少时用完整卡片，5 个及以上用极简 |
| 常规 | 始终每个智能体一张完整卡片 |
| 极简 | 始终用小胶囊 |
| 超小模式 | 默认关闭。打开后极简变成小表盘，两个一排；“自动”改为 4 到 5 个用极简，6 个及以上用超小。 |
| 最多显示 | 全部，或按你的顺序显示前 1 到 8 个 |
| 快用完的始终显示 | 快用完的智能体临时占用最后一个位置，恢复后换回 |

**手动加满。** 默认关闭。用量重置或充值后，卡片先停在旧读数，旁边出现**“加满”**按钮，点一下才显示新用量，并带音效。主窗口和菜单栏一直是最新的。

找不到了？点 **设置 → 桌面助手 → 重置位置**。

### 6. 菜单栏、顺序和外观

- **设置 → 菜单栏：** 菜单栏显示哪个智能体，是否显示百分比。
- **设置 → 智能体：** 拖动排序。停止监控的智能体列在**“已关闭”**里，点“打开”就回来。
- **设置 → 语言与外观：** 外观（标准、侘寂、粗野主义，各有预览图）、深浅色和语言。

**“我”：自己做主题。** 在 设置 → 语言与外观 里选**“我”**，再点**“主题编辑器…”**。

1. 在左上角选一个智能体，或选**“全部”**。
2. 打开**“制作”**。看不到提示词时，点**“打开提示词”**。复制提示词，连同你的角色图和 AUV 的模板图，一起交给会画图的 AI。
3. 把画好的图放进来：拖到窗口上、粘贴，或点**“放入图片…”**。AUV 在你的 Mac 上抠图。四种状态各画一张的，四张一起放就行。
4. 点四种状态里的一张，可以单独调它。其余的在**“颜色”“布局”“字体”**里改。
5. **“保存”**后放进**“主题库”**；**⋯ → 另存为…** 还会在您选的文件夹里存一个 `.auvtheme` 文件，之后“保存”会一起更新它。点主题的文件夹名，就在访达里打开。点一下就换上；拖出去就是 `.auvtheme` 文件，可以发给别人，也能打开别人发来的。

剩余 30% 以上时，角色每 2 到 5 分钟在两种平静状态之间换一次。关掉**布局 → 一直轻轻动**，它就不动了。

AUV 自己不画图，也不会把你的图片交给别人。请只用你有权使用的角色，分享主题时尤其要注意。

**模拟器。** **设置 → 模拟器** 用虚构的智能体在桌面助手上演示重置和充值，真实读数照常进行。

### 7. 休息提醒

默认关闭。**设置 → 通用 → 休息提醒** 可在连续使用 30 分钟到 2 小时后提醒你；停用约 20 分钟算休息过。屏幕上的提醒 15 秒后自动消失，点一下也会消失。它需要打开自动刷新，因为 AUV 只有在刷新时才看得出你在用。

### 8. 线程工和分区工

- **线程工（ThreadOS）** 从 Codex 的设置打开。给每个角色选模型和思考档位，点**“生成并复制”**，粘贴给项目的 Leader。[指南](https://shaotinghe.com/threados/)
- **分区工（Sectorium）** 管理存成磁盘镜像的开发卷。**装载**是挂载，**卸载**是关闭，**断开**是弹出整个外接硬盘。硬盘没有正常断开过时，AUV 会先检查再装载，加密的也一样。断开完成后再拔线。[指南](https://shaotinghe.com/sectorium/)

### 9. 隐私

AUV 只保留用量数字，不保留密码、令牌、Cookie 或对话。**设置 → 隐私与数据** 可以清除本机保留的数据，也可以导出去掉隐私内容的诊断信息。

### 10. 出问题时

| 你看到的 | 怎么做 |
| --- | --- |
| 少了某个智能体 | 设置 → 智能体：看“已关闭”和“网页用量” |
| 需要登录 | 设置 → 浏览器：登录该网站，再点“全部刷新” |
| Safari 还没有允许 AUV 扩展 | Safari → 设置 → 扩展 → AUV：允许该网站 |
| Chrome 没有回应 | 设置 → 浏览器 → 打开扩展页：确认 AUV Browser Companion 开着 |
| 数字是旧的 | 打开自动刷新，并让你选的浏览器开着 |
| Codex 没有数字 | [首次连接与排错](FIRST_INSTALL_TROUBLESHOOTING.md#中文) |

[反馈问题](https://github.com/ShaoJHe-SilkRoad/UMA/issues)
