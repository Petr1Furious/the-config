"use strict";

const lastPos = new WeakMap();
const rnd = (a, b) => a + Math.random() * (b - a);
const gauss = () => Math.sqrt(-2 * Math.log(1 - Math.random())) * Math.cos(2 * Math.PI * Math.random());
const sleep = (page, ms) => page.waitForTimeout(ms);

const shifted = /[A-Z~!@#$%^&*()_+{}|:"<>?]/;

const fillOnly = "input[type=date],input[type=time],input[type=datetime-local],input[type=month],input[type=week],input[type=color],input[type=range],input[type=file]";

async function moveTo(page, x, y) {
  const viewport = page.viewportSize() ?? { width: 1280, height: 800 };
  const from = lastPos.get(page) ?? { x: rnd(0.2, 0.8) * viewport.width, y: rnd(0.2, 0.8) * viewport.height };
  const dist = Math.hypot(x - from.x, y - from.y);
  const bend = Math.min(dist * 0.3, 120);
  const ctrl = { x: (from.x + x) / 2 + rnd(-bend, bend), y: (from.y + y) / 2 + rnd(-bend, bend) };
  const steps = Math.max(8, Math.min(45, Math.round(dist / 18)));
  for (let i = 1; i <= steps; i++) {
    const s = i / steps;
    const e = s < 0.5 ? 2 * s * s : 1 - (-2 * s + 2) ** 2 / 2;
    await page.mouse.move(
      (1 - e) ** 2 * from.x + 2 * (1 - e) * e * ctrl.x + e * e * x,
      (1 - e) ** 2 * from.y + 2 * (1 - e) * e * ctrl.y + e * e * y,
    );
    await sleep(page, rnd(6, 16));
  }
  lastPos.set(page, { x, y });
}

async function approach(locator, options) {
  const page = locator.page();
  await locator.scrollIntoViewIfNeeded(options);
  const box = await locator.boundingBox(options);
  if (!box) return undefined;
  const dx = Math.max(-1, Math.min(1, gauss() / 2.5)) * Math.min(box.width * 0.3, 12);
  const dy = Math.max(-1, Math.min(1, gauss() / 2.5)) * Math.min(box.height * 0.3, 12);
  const position = { x: box.width / 2 + dx, y: box.height / 2 + dy };
  await moveTo(page, box.x + position.x, box.y + position.y);
  await sleep(page, rnd(60, 220));
  return position;
}

async function click(locator, options, double) {
  const position = await approach(locator, options);
  const opts = position ? { ...options, position } : options;
  if (double) await locator.dblclick(opts);
  else await locator.click(opts);
}

async function type(locator, text, options) {
  const page = locator.page();
  const typeable = await locator.evaluate(
    (el, fillOnly) => !el.matches(fillOnly) && (el.matches("input, textarea") || el.isContentEditable),
    fillOnly,
  );
  if (!typeable || text === "") return locator.fill(text, options);
  await sleep(page, rnd(250, 700));
  await click(locator, options, false);
  await page.keyboard.press("ControlOrMeta+A");
  if (text.length > 200) {
    await sleep(page, rnd(800, 2000));
    return page.keyboard.insertText(text);
  }
  for (const ch of text) {
    const shift = shifted.test(ch);
    if (shift) await page.keyboard.down("Shift");
    await page.keyboard.type(ch);
    if (shift) await page.keyboard.up("Shift");
    let gap = Math.min(900, Math.exp(4.6 + 0.6 * gauss()));
    if (Math.random() < 0.08) gap += rnd(250, 600);
    await sleep(page, gap);
  }
}

module.exports = { click, type };
