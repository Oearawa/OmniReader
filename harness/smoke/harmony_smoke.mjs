#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import {
  findHdcExecutable,
  resolveHarmonyTarget,
  execCmd,
  parseCliArgs,
  sleep,
} from './lib/cli_tools.mjs';
import {
  parseHarmonyLayoutJson,
  getHarmonyScreenSize,
  findHarmonyNodes,
  ratioPoint,
  sampleImageRgb,
} from './lib/ui_inspector.mjs';
import { createSmokeRunDir, SmokeRunner } from './lib/smoke_report.mjs';

const BUNDLE = 'com.omnireader.harmony';
const ABILITY = 'EntryAbility';

const args = parseCliArgs();
const bookQuery = String(args.book || '龙族');
const otherBookQuery = String(args['other-book'] || '献给阿尔吉侬');
const runDir = createSmokeRunDir('harmony');
const runner = new SmokeRunner('harmony', runDir);

const hdc = findHdcExecutable();
const target = resolveHarmonyTarget(hdc, args.target || null);
console.log(`Resolved HarmonyOS target: ${target} (hdc=${hdc})`);

function hdcArgs(rest) {
  return ['-t', target, ...rest];
}

function shell(cmd, opts = {}) {
  return execCmd(hdc, hdcArgs(['shell', cmd]), opts);
}

function dumpLayout(name) {
  const remote = '/data/local/tmp/omni_smoke_layout.json';
  const local = path.join(runDir, `${name}.json`);
  shell(`uitest dumpLayout -p ${remote}`);
  execCmd(hdc, hdcArgs(['file', 'recv', remote, local]));
  const nodes = parseHarmonyLayoutJson(fs.readFileSync(local, 'utf8'));
  return { nodes, screenSize: getHarmonyScreenSize(nodes) };
}

function snapshot(name) {
  const remote = '/data/local/tmp/omni_smoke_snap.jpeg';
  const local = path.join(runDir, `${name}.jpeg`);
  shell(`snapshot_display -f ${remote}`);
  execCmd(hdc, hdcArgs(['file', 'recv', remote, local]));
  return local;
}

function getWebContentNodes(nodes) {
  return nodes
    .filter(
      (n) =>
        (n.type === 'paragraph' || n.type === 'heading' || n.type === 'link' || n.type === 'staticText') &&
        n.text.trim().length > 0 &&
        n.bounds &&
        n.bounds.left >= 0,
    )
    .map((n) => ({ text: n.text.trim(), bounds: n.bounds, type: n.type }));
}

function getParagraphs(nodes) {
  return getWebContentNodes(nodes).filter((n) => n.type === 'paragraph');
}

function getVisiblePageSignature(nodes) {
  const paras = getWebContentNodes(nodes);
  const inViewport = paras.filter((p) => p.bounds.width > 50);
  const pool = inViewport.length > 0 ? inViewport : paras;
  return pool.slice(0, 3).map((p) => p.text).join(' | ');
}

function tapPoint(x, y) {
  shell(`uitest uiInput click ${x} ${y}`);
}

function tapRatio(screenSize, rx, ry) {
  const pt = ratioPoint(screenSize, rx, ry);
  tapPoint(pt.x, pt.y);
}

function swipeRatio(screenSize, rx1, ry1, rx2, ry2) {
  const p1 = ratioPoint(screenSize, rx1, ry1);
  const p2 = ratioPoint(screenSize, rx2, ry2);
  shell(`uitest uiInput swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} 400`);
}

function longPressPoint(x, y) {
  shell(`uitest uiInput longClick ${x} ${y}`);
}

async function openHud(screenSize) {
  tapRatio(screenSize, 0.5, 0.5);
  await sleep(700);
  let lay = dumpLayout('hud');
  if (findHarmonyNodes(lay.nodes, '返回', { type: 'Button', exact: true }).length === 0) {
    // A first tap may collapse an active Web text selection; retry once
    tapRatio(screenSize, 0.5, 0.5);
    await sleep(700);
    lay = dumpLayout('hud');
  }
  runner.assert(findHarmonyNodes(lay.nodes, '返回', { type: 'Button', exact: true }).length > 0, 'HUD did not appear (missing 返回)');
  return lay;
}

async function selectEpubTocChapter(screenSize, chapterQuery) {
  let lay = dumpLayout('check_hud');
  if (findHarmonyNodes(lay.nodes, '目录').length === 0) {
    lay = await openHud(screenSize);
  }
  const tocBtn = findHarmonyNodes(lay.nodes, '目录')[0];
  tapPoint(tocBtn.bounds.cx, tocBtn.bounds.cy);
  await sleep(800);
  let tocLay = dumpLayout(`toc_${chapterQuery}`);
  const findTocRow = (list) =>
    findHarmonyNodes(list, chapterQuery, { type: 'Text' }).filter(
      (n) =>
        n.bounds &&
        n.bounds.top > screenSize.height * 0.45 &&
        n.bounds.bottom < screenSize.height * 0.9 &&
        !n.text.includes('目录 (') &&
        !n.text.includes('已读'),
    );
  let drawerItems = findTocRow(tocLay.nodes);
  for (let s = 0; s < 3 && drawerItems.length === 0; s++) {
    swipeRatio(screenSize, 0.5, 0.65, 0.5, 0.86);
    await sleep(500);
    tocLay = dumpLayout(`toc_${chapterQuery}_scroll${s}`);
    drawerItems = findTocRow(tocLay.nodes);
  }
  const item = drawerItems[0];
  runner.assert(Boolean(item && item.bounds), `TOC item "${chapterQuery}" not found`);
  tapPoint(item.bounds.cx, item.bounds.cy);
  await sleep(1800);
  return dumpLayout(`after_toc_${chapterQuery}`);
}

function getRelocateEvents() {
  const res = shell('hilog -x -T OmniEpubWebView', { allowFailure: true });
  const events = [];
  const re = /onRelocate\(spine=(\d+),\s*page=(\d+)\/(\d+),\s*frac=([\d.]+),\s*title=([^)]*)\)/g;
  let m;
  while ((m = re.exec(res.stdout)) !== null) {
    events.push({
      spine: Number(m[1]),
      page: Number(m[2]),
      total: Number(m[3]),
      frac: Number(m[4]),
      title: m[5].trim(),
    });
  }
  return events;
}

async function waitForNewRelocate(prevCount, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const evs = getRelocateEvents();
    if (evs.length > prevCount) return evs;
    await sleep(300);
  }
  return getRelocateEvents();
}

async function switchTypographyMode(screenSize, label) {
  const hudLay = await openHud(screenSize);
  const typoBtn = findHarmonyNodes(hudLay.nodes, '排版')[0];
  runner.assert(Boolean(typoBtn && typoBtn.bounds), '排版 tab not found');
  tapPoint(typoBtn.bounds.cx, typoBtn.bounds.cy);
  await sleep(600);
  const typoLay = dumpLayout(`typo_${label}`);
  const modeBtn = findHarmonyNodes(typoLay.nodes, label, { type: 'Button', exact: true })[0]
    || findHarmonyNodes(typoLay.nodes, label, { exact: true })[0];
  runner.assert(Boolean(modeBtn && modeBtn.bounds), `${label} mode button not found`);
  tapPoint(modeBtn.bounds.cx, modeBtn.bounds.cy);
  await sleep(1600);
  tapRatio(screenSize, 0.5, 0.35);
  await sleep(500);
  if (findHarmonyNodes(dumpLayout('chk_mode_hud').nodes, '返回', { type: 'Button', exact: true }).length > 0) {
    tapRatio(screenSize, 0.5, 0.35);
    await sleep(500);
  }
}

let screenSize = { width: 2210, height: 2400 };
let exitOk = false;

try {
  await runner.step('1. Clear hilog, launch app, open Dragon Raja in 净化排版 Canvas & verify non-black', async () => {
    shell('hilog -r', { allowFailure: true });
    shell(`aa force-stop ${BUNDLE}`);
    await sleep(600);
    shell(`aa start -a ${ABILITY} -b ${BUNDLE}`);
    await sleep(3000);

    const shelf = dumpLayout('bookshelf');
    screenSize = shelf.screenSize;
    runner.assert(findHarmonyNodes(shelf.nodes, '书架').length > 0, 'Bookshelf "书架" not found');
    const card = findHarmonyNodes(shelf.nodes, bookQuery)[0];
    runner.assert(Boolean(card && card.bounds), `Book card "${bookQuery}" not found`);
    tapPoint(card.bounds.cx, card.bounds.cy);
    await sleep(3200);

    const evs = await waitForNewRelocate(0, 8000);
    runner.assert(evs.length > 0, 'Expected OmniEpubWebView onRelocate event in purified Canvas mode');
    const openLay = dumpLayout('open_book');
    const canvasNodes = openLay.nodes.filter((n) => n.type === 'Canvas');
    runner.assert(canvasNodes.length > 0, 'Expected Canvas node in default purified EPUB mode');
    const shot = snapshot('01_open_book');
    const rgb = sampleImageRgb(shot);
    runner.assert(rgb.maxRgb > 30 && rgb.nonBlackSamples > 0, `Canvas area looks pure black: ${JSON.stringify(rgb)}`);
    return `canvas=${canvasNodes.length}, spine=${evs[evs.length - 1].spine}, maxRgb=${rgb.maxRgb}`;
  });

  await runner.step('2. Native Canvas tap/swipe/boundary navigation', async () => {
    const evStart = getRelocateEvents().length;
    await selectEpubTocChapter(screenSize, '序章');
    const startEvs = await waitForNewRelocate(evStart, 4500);
    runner.assert(startEvs.length > evStart, 'Failed to jump to 序章 in unified native mode');
    const baseSpine = startEvs[startEvs.length - 1].spine;

    let beforeCount = startEvs.length;
    tapRatio(screenSize, 0.9, 0.5);
    await sleep(700);
    let evs = await waitForNewRelocate(beforeCount, 4000);
    const afterRightTap = evs[evs.length - 1];
    runner.assert(afterRightTap.page >= 1, `Expected page >= 1 after right tap, got ${afterRightTap.page}`);

    beforeCount = evs.length;
    tapRatio(screenSize, 0.1, 0.5);
    await sleep(700);
    evs = await waitForNewRelocate(beforeCount, 4000);
    const afterLeftTap = evs[evs.length - 1];
    runner.assert(afterLeftTap.page < afterRightTap.page, 'Left tap did not decrease page');

    // Cross-chapter boundary: jump to 第一幕 -> swipe right back to baseSpine
    const beforeAct1 = evs.length;
    await selectEpubTocChapter(screenSize, '第一幕');
    evs = await waitForNewRelocate(beforeAct1, 4500);
    const act1Ev = evs[evs.length - 1];
    runner.assert(act1Ev.spine === baseSpine + 1, `Expected spine ${baseSpine + 1}, got ${act1Ev.spine}`);

    beforeCount = evs.length;
    swipeRatio(screenSize, 0.15, 0.5, 0.85, 0.5);
    await sleep(1100);
    evs = await waitForNewRelocate(beforeCount, 4500);
    const prevCross = evs[evs.length - 1];
    runner.assert(prevCross.spine === baseSpine, `Cross-chapter swipe right expected spine ${baseSpine}, got ${prevCross.spine}`);
    return 'Native unified tap/swipe/boundary verified';
  });

  await runner.step('3. HUD typography sheet has no dual-mode switch & center-tap dismiss with zero turn', async () => {
    const beforeCount = getRelocateEvents().length;
    const hudLay = await openHud(screenSize);
    const typoBtn = findHarmonyNodes(hudLay.nodes, '排版')[0];
    runner.assert(Boolean(typoBtn && typoBtn.bounds), 'HUD 排版 button not found');
    tapPoint(typoBtn.bounds.cx, typoBtn.bounds.cy);
    await sleep(600);
    const sheetLay = dumpLayout('typo_sheet_unified');
    runner.assert(
      findHarmonyNodes(sheetLay.nodes, '原书样式').length === 0,
      'Unified native typography HUD must not expose 原书样式 switch',
    );
    tapRatio(screenSize, 0.5, 0.35);
    await sleep(700);
    const afterLay = dumpLayout('after_hud_dismiss');
    runner.assert(findHarmonyNodes(afterLay.nodes, '排版').length === 0, 'HUD did not dismiss on center tap');
    const afterCount = getRelocateEvents().length;
    runner.assert(afterCount === beforeCount, `Center tap to dismiss HUD unexpectedly turned page!`);
    return 'Unified HUD verified + dismissed with zero turn';
  });

  await runner.step('4. Dark + A+ -> force-stop cold start -> Light -> switch book -> reopen Dragon Raja', async () => {
    let hudLay = await openHud(screenSize);
    const themeBtn = findHarmonyNodes(hudLay.nodes, '主题')[0];
    runner.assert(Boolean(themeBtn && themeBtn.bounds), '主题 tab not found');
    tapPoint(themeBtn.bounds.cx, themeBtn.bounds.cy);
    await sleep(600);

    const themeLay = dumpLayout('theme_open');
    const darkBtn = findHarmonyNodes(themeLay.nodes, '深色', { type: 'Button' })[0];
    runner.assert(Boolean(darkBtn && darkBtn.bounds), '深色 button not found');
    tapPoint(darkBtn.bounds.cx, darkBtn.bounds.cy);
    await sleep(600);

    const typoBtn = findHarmonyNodes(themeLay.nodes, '排版')[0];
    runner.assert(Boolean(typoBtn && typoBtn.bounds), '排版 tab not found');
    tapPoint(typoBtn.bounds.cx, typoBtn.bounds.cy);
    await sleep(700);

    let typoLay = dumpLayout('typo_open');
    const sizeBeforeNode = typoLay.nodes.find((n) => /^字号\s+\d+$/.test(n.text));
    runner.assert(Boolean(sizeBeforeNode), '字号 label not found');
    const fontBefore = Number(/\d+/.exec(sizeBeforeNode.text)[0]);
    const adjustLabel = fontBefore < 32 ? 'A+' : 'A-';
    const adjustBtn = findHarmonyNodes(typoLay.nodes, adjustLabel, { type: 'Button' })[0];
    runner.assert(Boolean(adjustBtn && adjustBtn.bounds), `${adjustLabel} button not found`);
    tapPoint(adjustBtn.bounds.cx, adjustBtn.bounds.cy);
    await sleep(700);

    const typoAfter = dumpLayout('typo_after');
    const sizeAfterNode = typoAfter.nodes.find((n) => /^字号\s+\d+$/.test(n.text));
    const expectedFont = Number(/\d+/.exec(sizeAfterNode.text)[0]);
    runner.assert(expectedFont !== fontBefore, 'Font size did not change');

    // Return to bookshelf before force-stop or directly force-stop
    await sleep(800);
    shell(`aa force-stop ${BUNDLE}`);
    await sleep(600);
    shell(`aa start -a ${ABILITY} -b ${BUNDLE}`);
    await sleep(3000);

    let shelf = dumpLayout('shelf_after_kill');
    const card = findHarmonyNodes(shelf.nodes, bookQuery)[0];
    tapPoint(card.bounds.cx, card.bounds.cy);
    await sleep(4500);

    // Assert Dark cold start is NOT pure black (SYNC_RENDER check)
    const darkShot = snapshot('05_dark_cold');
    const darkRgb = sampleImageRgb(darkShot);
    runner.assert(darkRgb.maxRgb > 30 && darkRgb.nonBlackSamples > 0, `Dark cold start Web rendered black! ${JSON.stringify(darkRgb)}`);
    runner.assert(darkRgb.centerRgb[0] < 60, `Expected dark background, got centerRgb=${darkRgb.centerRgb}`);

    // Switch back to Light theme + verify font preserved + restore original font
    const hudCold = await openHud(screenSize);
    const typoColdBtn = findHarmonyNodes(hudCold.nodes, '排版')[0];
    tapPoint(typoColdBtn.bounds.cx, typoColdBtn.bounds.cy);
    await sleep(700);
    const typoCold = dumpLayout('typo_cold');
    const coldSizeNode = typoCold.nodes.find((n) => /^字号\s+\d+$/.test(n.text));
    runner.assert(coldSizeNode && Number(/\d+/.exec(coldSizeNode.text)[0]) === expectedFont, `Cold restart font size mismatch`);

    // Restore original font size cleanly
    const restoreBtn = findHarmonyNodes(typoCold.nodes, fontBefore > expectedFont ? 'A+' : 'A-', { type: 'Button' })[0];
    tapPoint(restoreBtn.bounds.cx, restoreBtn.bounds.cy);
    await sleep(600);

    const themeColdBtn = findHarmonyNodes(typoCold.nodes, '主题')[0];
    tapPoint(themeColdBtn.bounds.cx, themeColdBtn.bounds.cy);
    await sleep(600);
    const themeCold = dumpLayout('theme_cold');
    const lightBtn = findHarmonyNodes(themeCold.nodes, '浅色', { type: 'Button' })[0];
    tapPoint(lightBtn.bounds.cx, lightBtn.bounds.cy);
    await sleep(700);

    // Dismiss HUD & verify Light shot is non-black white background
    tapRatio(screenSize, 0.5, 0.38);
    await sleep(700);
    const lightShot = snapshot('05_light_switched');
    const lightRgb = sampleImageRgb(lightShot);
    runner.assert(lightRgb.maxRgb > 220, `Light mode Web did not paint white background: ${JSON.stringify(lightRgb)}`);

    // Return to bookshelf -> open another book -> return -> reopen Dragon Raja (no mix-up!)
    const hudExit = await openHud(screenSize);
    const backBtn = findHarmonyNodes(hudExit.nodes, '返回', { type: 'Button', exact: true })[0];
    runner.assert(Boolean(backBtn && backBtn.bounds), 'Back Button not found in HUD');
    tapPoint(backBtn.bounds.cx, backBtn.bounds.cy);
    await sleep(1200);

    shelf = dumpLayout('shelf_switch_book');
    const otherCard = findHarmonyNodes(shelf.nodes, otherBookQuery)[0];
    runner.assert(Boolean(otherCard && otherCard.bounds), `Other book "${otherBookQuery}" not found on bookshelf`);
    tapPoint(otherCard.bounds.cx, otherCard.bounds.cy);
    await sleep(4000);
    const otherOpen = dumpLayout('other_book_open');
    const otherCanvas = otherOpen.nodes.filter((n) => n.type === 'Canvas');
    const otherShot = snapshot('05_other_book_open');
    const otherRgb = sampleImageRgb(otherShot);
    runner.assert(
      otherCanvas.length > 0 && otherRgb.maxRgb > 30,
      `Second book did not render purified Canvas content: ${JSON.stringify(otherRgb)}`,
    );

    const otherHud = await openHud(screenSize);
    const otherBack = findHarmonyNodes(otherHud.nodes, '返回', { type: 'Button', exact: true })[0];
    runner.assert(Boolean(otherBack && otherBack.bounds), 'Back Button not found in second book HUD');
    tapPoint(otherBack.bounds.cx, otherBack.bounds.cy);
    await sleep(1200);

    shelf = dumpLayout('shelf_reopen_primary');
    const cardAgain = findHarmonyNodes(shelf.nodes, bookQuery)[0];
    tapPoint(cardAgain.bounds.cx, cardAgain.bounds.cy);
    await sleep(4500);
    const reopenLay = dumpLayout('reopen_primary');
    const reopenCanvas = reopenLay.nodes.filter((n) => n.type === 'Canvas');
    runner.assert(reopenCanvas.length > 0, 'Reopened Dragon Raja missing Canvas node in 净化排版 mode');
    const reopenShot = snapshot('05_reopen_dragon');
    const reopenRgb = sampleImageRgb(reopenShot);
    runner.assert(reopenRgb.maxRgb > 220 && reopenRgb.minRgb < 200, `Reopened Dragon Raja shot abnormal: ${JSON.stringify(reopenRgb)}`);
    return `Dark cold maxRgb=${darkRgb.maxRgb}, Light reopen maxRgb=${reopenRgb.maxRgb}, font=${expectedFont}->${fontBefore}`;
  });

  await runner.step('5. Final OmniEpubWebView hilog gate', async () => {
    const logRes = shell('hilog -x -T OmniEpubWebView', { allowFailure: true });
    const errs = logRes.stdout
      .split(/\r?\n/)
      .filter((l) => /\[JS ERROR\]|onError:|onRenderExited/i.test(l));
    runner.assert(errs.length === 0, `Detected OmniEpubWebView errors:\n${errs.join('\n')}`);
    return 'hilog clean (0 JS/render errors)';
  });

  exitOk = runner.printSummary();
} catch (_err) {
  runner.printSummary();
  exitOk = false;
}

process.exit(exitOk ? 0 : 1);
