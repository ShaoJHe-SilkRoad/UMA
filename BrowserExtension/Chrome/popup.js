// What the person sees when they click the icon: whether AUV is connected, what
// to do if it isn't, and what this extension reads. It reads nothing itself.
const chinese = /^zh/i.test(chrome.i18n.getUILanguage());
const t = (english, translated) => chinese ? translated : english;
const by = (id) => document.getElementById(id);

const states = {
  inUse: {
    headline: t("AUV is connected", "AUV 已连接"),
    detail: t("Your usage is in AUV. There is nothing to do here.", "用量显示在 AUV 里，这里不用做什么。"),
  },
  idle: {
    headline: t("AUV isn't reading through Chrome", "AUV 现在没有通过 Chrome 读取"),
    detail: t("Open AUV, then choose Chrome in Settings → Browser.", "打开 AUV，在 设置 → 浏览器 里选 Chrome。"),
  },
  noApp: {
    headline: t("AUV isn't connected", "AUV 没有连接"),
    detail: t("This extension works with AUV, a free app for the Mac. Install or update it, then choose Chrome in Settings → Browser.",
      "这个扩展要配合 Mac 上的免费应用 AUV 使用。请安装或更新 AUV，再在 设置 → 浏览器 里选 Chrome。"),
  },
};

document.documentElement.lang = chinese ? "zh-Hans" : "en";
by("get").textContent = t("Get AUV for Mac", "获取 AUV Mac 版");
by("reads").textContent = t("What it reads", "它读取什么");
by("jimeng").textContent = t("Jimeng", "即梦");
by("how").textContent = t(
  "Only for the services you turn on in AUV. When AUV asks, it opens that service's usage page in a background tab, reads the usage left, the plan and the reset time, and closes the tab. For LibTV it also reads what each project spent, with the project's name. All of it goes to AUV on this Mac and nowhere else. It never reads your chats, passwords or cookies.",
  "只读你在 AUV 里打开的服务。AUV 需要时，它在后台标签页打开该服务的用量页，读取剩余用量、套餐和重置时间，然后关掉标签页。对 LibTV，还会读取各个项目的名称和消耗。这些只交给这台 Mac 上的 AUV，不发往别处。它不读你的对话、密码和 Cookie。");
by("unaffiliated").textContent = t(
  "AUV is an independent app, not made or endorsed by these services.", "AUV 是独立应用，与这些服务的公司没有关联。");
by("manual").textContent = t("User manual", "用户手册");
by("manual").href = "https://shaotinghe.com/auv/manual/" + (chinese ? "#中文" : "");
by("privacy").textContent = t("Privacy", "隐私政策");
by("privacy").href = "https://shaotinghe.com/auv/privacy/extension/" + (chinese ? "#zh" : "");

function show(status) {
  const state = states[status] ?? states.noApp;
  by("headline").textContent = state.headline;
  by("detail").textContent = state.detail;
  by("dot").className = status === "inUse" ? "on" : "";
  by("get").hidden = status !== "noApp";
}
async function look() {
  show((await chrome.runtime.sendMessage({ type: "auvStatusV1" }).catch(() => null))?.status);
}
look();
setInterval(look, 1_000);
