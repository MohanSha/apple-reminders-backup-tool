// Change this with each release.
const VERSION = "1.3.1";
const REPO = "https://github.com/MohanSha/apple-reminders-backup-tool";
for (const a of document.querySelectorAll("[data-download]")) a.href = `${REPO}/releases/download/v${VERSION}/Reminders-Backup-${VERSION}.dmg`;

// The sample backup is from last Monday.
const day = new Date();
day.setDate(day.getDate() - ((day.getDay() + 6) % 7 || 7));
document.querySelector("[data-date]").textContent = day.toLocaleDateString("en", { weekday: "long", month: "long", day: "numeric" });
document.querySelector("[data-folder]").textContent = [day.getFullYear(), day.getMonth() + 1, day.getDate()].map((n) => String(n).padStart(2, "0")).join("-");

// Deleting syncs to every device. The backup keeps its copy.
const items = ["Book train tickets", "Check passport dates", "Reserve the hotel", "Pack chargers"];
const lists = Object.fromEntries([...document.querySelectorAll("[data-list]")].map((ul) => [ul.dataset.list, ul]));
const status = document.querySelector(".status");
const restore = document.querySelector(".restore");
const gone = new Set();

for (const [name, ul] of Object.entries(lists)) {
  items.forEach((title, i) => {
    const li = document.createElement("li");
    li.dataset.i = i;
    const row = document.createElement("div");
    const text = document.createElement("span");
    text.textContent = title;
    row.append(text);
    if (name === "mac") {
      const button = document.createElement("button");
      button.type = "button";
      button.textContent = "Delete";
      button.setAttribute("aria-label", `Delete “${title}”`);
      button.addEventListener("click", () => remove(i));
      row.append(button);
    }
    li.append(row);
    ul.append(li);
  });
}

const rows = (i) => ["mac", "iphone", "ipad"].map((n) => lists[n].children[i]);

function remove(i) {
  gone.add(i);
  rows(i).forEach((li, n) => {
    li.style.transitionDelay = `${n * 140}ms`;
    li.classList.add("gone");
    li.inert = true;
  });
  lists.vault.children[i].classList.add("kept");
  restore.disabled = false;
  status.textContent = `“${items[i]}” is gone from all three devices. The backup still has it.`;
  const next = lists.mac.querySelector("li:not(.gone) button") ?? restore;
  next.focus({ preventScroll: true });
}

restore.addEventListener("click", () => {
  const n = gone.size;
  for (const i of gone) {
    rows(i).forEach((li, k) => {
      li.style.transitionDelay = `${k * 140}ms`;
      li.classList.remove("gone");
      li.inert = false;
    });
    lists.vault.children[i].classList.remove("kept");
  }
  gone.clear();
  restore.disabled = true;
  status.textContent = n === 1 ? "Restored. It’s back on every device." : `Restored. All ${n} are back on every device.`;
  lists.mac.querySelector("button").focus({ preventScroll: true });
});

// The app tour.
const tabs = [...document.querySelectorAll("[role=tab]")];
const panel = document.querySelector("#shot");
const image = panel.querySelector("img");
const dark = panel.querySelector("source");
const sizes = { overview: [1880, 1280], backup: [1640, 1184], restore: [1880, 1280], settings: [1000, 1158] };

function select(tab, focus) {
  for (const t of tabs) {
    t.setAttribute("aria-selected", t === tab);
    t.tabIndex = t === tab ? 0 : -1;
  }
  const { shot, alt } = tab.dataset;
  dark.srcset = `/img/${shot}-dark.webp`;
  image.src = `/img/${shot}-light.webp`;
  [image.width, image.height] = sizes[shot];
  image.alt = alt;
  panel.dataset.shot = shot;
  panel.setAttribute("aria-labelledby", tab.id);
  if (focus) tab.focus();
}
tabs.forEach((tab, i) => {
  tab.addEventListener("click", () => select(tab));
  tab.addEventListener("keydown", (e) => {
    const to = { ArrowDown: i + 1, ArrowRight: i + 1, ArrowUp: i - 1, ArrowLeft: i - 1, Home: 0, End: tabs.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    select(tabs[(to + tabs.length) % tabs.length], true);
  });
});
// Fetched early, so switching doesn't flash.
const theme = matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
addEventListener("load", () => tabs.slice(1).forEach((t) => (new Image().src = `/img/${t.dataset.shot}-${theme}.webp`)));

// The video. Safari only plays a file it can request in parts, which mohansha.com doesn't pass on, so it's fetched whole.
const play = document.querySelector(".play");
play.addEventListener("click", async (e) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey || play.ariaBusy === "true") return;
  e.preventDefault();
  const label = play.querySelector("span");
  const video = Object.assign(document.createElement("video"), { controls: true, playsInline: true, tabIndex: -1 });
  video.setAttribute("aria-label", "Reminders Backup in 20 seconds");
  video.play().catch(() => {}); // Safari allows sound later only if playing was asked for during the click.
  play.ariaBusy = "true";
  label.textContent = "Loading…";
  try {
    const response = await fetch(play.href);
    if (!response.ok) throw new Error(response.status);
    video.src = URL.createObjectURL(await response.blob());
    play.replaceWith(video);
    video.focus({ preventScroll: true });
    video.play().catch(() => {}); // If it's still not allowed, the controls are there.
  } catch {
    play.ariaBusy = "false";
    label.textContent = "Couldn’t load. Try again";
  }
});

// The message for AI agents.
const copy = document.querySelector(".copy");
const message = document.querySelector("#prompt");
copy.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(message.textContent);
    copy.textContent = "Copied";
  } catch {
    getSelection().selectAllChildren(message);
    copy.textContent = "Selected. Copy it now";
  }
  setTimeout(() => (copy.textContent = "Copy message"), 2500);
});
