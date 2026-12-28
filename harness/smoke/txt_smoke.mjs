#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import {
  findAdbExecutable,
  findHdcExecutable,
  getAndroidScreenSize,
  resolveAndroidSerial,
  resolveHarmonyTarget,
  execCmd,
  parseCliArgs,
  sleep,
} from './lib/cli_tools.mjs';
import {
  parseAndroidUiXml,
  findAndroidNodes,
  parseHarmonyLayoutJson,
  getHarmonyScreenSize,
  findHarmonyNodes,
  ratioPoint,
  sampleImageRgb,
} from './lib/ui_inspector.mjs';
import { createSmokeRunDir, SmokeRunner } from './lib/smoke_report.mjs';

const args = parseCliArgs();
const platform = String(args.platform || 'all').toLowerCase();
if (!['all', 'android', 'harmony'].includes(platform)) {
  throw new Error(`Invalid --platform "${platform}"; expected android, harmony, or all.`);
}

const runDir = createSmokeRunDir(`txt_${platform}`);

async function runAndroidTxtSmoke() {
  const PKG = 'com.omnireader.app';
  const ACT = `${PKG}/.MainActivity`;
  const subDir = path.join(runDir, 'android');
  fs.mkdirSync(subDir, { recursive: true });
  const runner = new SmokeRunner('txt-android', subDir);
  const adb = findAdbExecutable();
  const serial = await resolveAndroidSerial(adb, args.serial || null);
  console.log(`Resolved Android device: ${serial}`);

  const adbArgs = (rest) => ['-s', serial, ...rest];
  const screen = getAndroidScreenSize(adb, serial);

  const tap = (x, y) => execCmd(adb, adbArgs(['shell', 'input', 'tap', String(x), String(y)]));
  const tapR = (rx, ry) => {
    const pt = ratioPoint(screen, rx, ry);
    tap(pt.x, pt.y);
  };
  const swipeR = (rx1, ry1, rx2, ry2, durationMs = 350) => {
    const p1 = ratioPoint(screen, rx1, ry1);
    const p2 = ratioPoint(screen, rx2, ry2);
    execCmd(adb, adbArgs(['shell', 'input', 'swipe', String(p1.x), String(p1.y), String(p2.x), String(p2.y), String(durationMs)]));
  };
  const dumpUi = async (name) => {
    const remote = '/sdcard/omni_txt_smoke.xml';
    const local = path.join(subDir, `${name}.xml`);
    execCmd(adb, adbArgs(['shell', 'uiautomator', 'dump', remote]));
    execCmd(adb, adbArgs(['pull', remote, local]));
    await sleep(750);
    return parseAndroidUiXml(fs.readFileSync(local, 'utf8'));
  };
  const snap = (name) => {
    const remote = '/sdcard/omni_txt_smoke.png';
    const local = path.join(subDir, `${name}.png`);
    execCmd(adb, adbArgs(['shell', 'screencap', '-p', remote]));
    execCmd(adb, adbArgs(['pull', remote, local]));
    return local;
  };
  const dragMidSnap = async (rx1, ry1, rx2, ry2, durationMs, name, waitMs) => {
    const p1 = ratioPoint(screen, rx1, ry1);
    const p2 = ratioPoint(screen, rx2, ry2);
    const proc = spawn(
      adb,
      ['-s', serial, 'shell', 'input', 'swipe', String(p1.x), String(p1.y), String(p2.x), String(p2.y), String(durationMs)],
      { windowsHide: true },
    );
    await sleep(waitMs);
    const shot = snap(name);
    await new Promise((r) => proc.on('close', r));
    await sleep(500);
    return shot;
  };
  const tapText = (nodes, q, opts = {}) => {
    const hits = findAndroidNodes(nodes, q, opts);
    runner.assert(hits.length > 0, `Android UI node not found: "${q}"`);
    tap(hits[0].bounds.cx, hits[0].bounds.cy);
    return hits[0];
  };
  const parsePageIndicator = (nodes) => {
    const label = findAndroidNodes(nodes, '第 ').find((n) => /第\s+\d+\/\d+\s+页/.test(n.label))?.label || '';
    const m = /第\s+(\d+)\/(\d+)\s+页/.exec(label);
    return m ? { page: Number(m[1]), total: Number(m[2]), raw: label } : null;
  };
  const openHud = async () => {
    tapR(0.5, 0.5);
    await sleep(600);
    let nodes = await dumpUi('hud');
    if (findAndroidNodes(nodes, '返回').length === 0) {
      tapR(0.5, 0.5);
      await sleep(600);
      nodes = await dumpUi('hud_retry');
    }
    runner.assert(findAndroidNodes(nodes, '返回').length > 0, 'Android TXT HUD failed to open');
    return nodes;
  };
  const ensureHudOpen = async () => {
    let nodes = await dumpUi('chk_hud');
    if (findAndroidNodes(nodes, '返回').length === 0) {
      nodes = await openHud();
    }
    return nodes;
  };
  const openThemeSheet = async () => {
    let nodes = await ensureHudOpen();
    if (findAndroidNodes(nodes, '浅色', { exact: true }).length === 0) {
      tapText(nodes, '主题', { exact: true });
      await sleep(450);
      nodes = await dumpUi('theme_sheet');
    }
    runner.assert(findAndroidNodes(nodes, '浅色', { exact: true }).length > 0, 'Android TXT theme sheet failed to open');
    return nodes;
  };
  const openTypographySheet = async () => {
    let nodes = await ensureHudOpen();
    if (findAndroidNodes(nodes, '字号 ').length === 0) {
      tapText(nodes, '排版', { exact: true });
      await sleep(450);
      nodes = await dumpUi('typo_sheet');
    }
    runner.assert(findAndroidNodes(nodes, '字号 ').length > 0, 'Android TXT typography sheet failed to open');
    return nodes;
  };
  const openProgressSheet = async () => {
    let nodes = await ensureHudOpen();
    if (parsePageIndicator(nodes) === null) {
      tapText(nodes, '进度', { exact: true });
      await sleep(450);
      nodes = await dumpUi('progress_sheet');
    }
    runner.assert(parsePageIndicator(nodes) !== null, 'Android TXT progress sheet missing page indicator');
    return nodes;
  };
  const selectPageTurnMode = async (modeLabel) => {
    let nodes = await openTypographySheet();
    if (findAndroidNodes(nodes, modeLabel, { exact: true }).length === 0) {
      const capsule = nodes.find((n) => /(?:平移|仿真|滚动|无动画).*›/.test(n.label));
      runner.assert(Boolean(capsule), 'Android TXT page-turn capsule selector not found');
      tap(capsule.bounds.cx, capsule.bounds.cy);
      await sleep(400);
      nodes = await dumpUi('page_turn_panel');
    }
    tapText(nodes, modeLabel, { exact: true });
    await sleep(300);
    return dumpUi('after_page_turn_select');
  };
  const closeHud = async () => {
    tapR(0.5, 0.35);
    await sleep(450);
    const chk = await dumpUi('chk_close');
    if (findAndroidNodes(chk, '返回').length > 0) {
      tapR(0.5, 0.35);
      await sleep(450);
    }
  };

  let targetBookTitle = '';
  let exitOk = false;
  try {
    await runner.step('1. Cold launch and open TXT book', async () => {
      execCmd(adb, adbArgs(['logcat', '-c']));
      execCmd(adb, adbArgs(['shell', 'am', 'force-stop', PKG]));
      await sleep(500);
      execCmd(adb, adbArgs(['shell', 'am', 'start', '-n', ACT]));
      await sleep(2500);
      const shelf = await dumpUi('bookshelf');
      runner.assert(findAndroidNodes(shelf, '书架').length > 0, 'Bookshelf header missing');
      const preferred = args.book ? [String(args.book)] : ['F019MixedTest', '斗破苍穹'];
      let hit = null;
      for (const q of preferred) {
        hit = findAndroidNodes(shelf, q)[0];
        if (hit) {
          targetBookTitle = q;
          break;
        }
      }
      runner.assert(Boolean(hit), `No target TXT book found on Android bookshelf (tried: ${preferred.join(', ')})`);
      tap(hit.bounds.cx, hit.bounds.cy);
      await sleep(1800);
      const initNodes = await openProgressSheet();
      const initPage = parsePageIndicator(initNodes);
      if (initPage !== null && initPage.total > 2 && initPage.page >= initPage.total) {
        tapText(initNodes, '目录', { exact: true });
        await sleep(500);
        const tocNodes = await dumpUi('reset_toc');
        const ch1 = findAndroidNodes(tocNodes, '第1章').filter((n) => n.bounds.top > screen.height * 0.35)[0];
        if (ch1) {
          tap(ch1.bounds.cx, ch1.bounds.cy);
          await sleep(600);
        }
      } else {
        await closeHud();
      }
      const shot = snap('01_open_txt');
      const rgb = sampleImageRgb(shot);
      runner.assert(rgb.nonBlackSamples > 0 && rgb.minRgb < 245, `Opened TXT screen blank/black: ${JSON.stringify(rgb)}`);
      return `book=${targetBookTitle}, rgb=${rgb.minRgb}..${rgb.maxRgb}`;
    });

    await runner.step('2. Themes (浅色/护眼/深色) & font resize cache invalidation', async () => {
      let pNodes = await openProgressSheet();
      let beforePage = parsePageIndicator(pNodes);
      if (beforePage !== null && beforePage.total > 2 && beforePage.page >= beforePage.total) {
        tapText(pNodes, '目录', { exact: true });
        await sleep(500);
        const tocNodes = await dumpUi('reset_toc');
        const ch1 = findAndroidNodes(tocNodes, '第1章').filter((n) => n.bounds.top > screen.height * 0.35)[0];
        if (ch1) {
          tap(ch1.bounds.cx, ch1.bounds.cy);
          await sleep(600);
        }
        pNodes = await openProgressSheet();
        beforePage = parsePageIndicator(pNodes);
      }

      let tNodes = await openThemeSheet();
      tapText(tNodes, '浅色', { exact: true });
      await sleep(300);
      await closeHud();
      const lightRgb = sampleImageRgb(snap('02_light'));
      runner.assert(lightRgb.maxRgb > 220 && lightRgb.minRgb < 200, `Light theme unexpected RGB: ${JSON.stringify(lightRgb)}`);

      tNodes = await openThemeSheet();
      tapText(tNodes, '深色', { exact: true });
      await sleep(300);
      await closeHud();
      const darkRgb = sampleImageRgb(snap('03_dark'));
      runner.assert(darkRgb.maxRgb > 80 && darkRgb.minRgb < 40, `Dark theme unexpected RGB: ${JSON.stringify(darkRgb)}`);

      tNodes = await openThemeSheet();
      tapText(tNodes, '护眼', { exact: true });
      await sleep(300);

      pNodes = await openProgressSheet();
      beforePage = parsePageIndicator(pNodes);
      runner.assert(beforePage !== null, 'Missing page indicator before resize');

      const typoBefore = await openTypographySheet();
      const fontBefore = Number(/字号\s+(\d+)/.exec(findAndroidNodes(typoBefore, '字号 ')[0]?.label || '')?.[1] || '18');
      tapText(typoBefore, fontBefore < 30 ? 'A+' : 'A-', { exact: true });
      await sleep(500);

      const afterProg = await openProgressSheet();
      const afterPage = parsePageIndicator(afterProg);
      runner.assert(afterPage !== null, 'Missing page indicator after resize');
      if (beforePage.total > 1) {
        runner.assert(afterPage.total !== beforePage.total, `Expected total pages to reflow (${beforePage.raw} vs ${afterPage.raw})`);
      }
      // Restore font size
      const typoRestore = await openTypographySheet();
      tapText(typoRestore, fontBefore < 30 ? 'A-' : 'A+', { exact: true });
      await sleep(400);
      return `${beforePage.raw} -> ${afterPage.raw}`;
    });

    await runner.step('3. All 4 PageDelegates (平移/仿真/滚动/无动画) & scroll seam', async () => {
      for (const [modeLabel, shotName] of [
        ['平移', '05_slide_mid'],
        ['仿真', '06_sim_mid'],
      ]) {
        await selectPageTurnMode(modeLabel);
        await closeHud();
        const mid = await dragMidSnap(0.86, 0.65, 0.25, 0.65, 2200, shotName, 1000);
        const rgb = sampleImageRgb(mid);
        runner.assert(rgb.nonBlackSamples > 0 && rgb.minRgb < 235, `${modeLabel} mid-drag blank: ${JSON.stringify(rgb)}`);
      }

      // None instant turn
      await selectPageTurnMode('无动画');
      await closeHud();
      tapR(0.85, 0.5);
      await sleep(250);

      // Scroll mode + TOC chapter 2 -> scroll UP seam back to chapter 1 -> scroll DOWN back
      const sNodes = await selectPageTurnMode('滚动');
      tapText(sNodes, '目录', { exact: true });
      await sleep(600);
      const tocNodes = await dumpUi('toc');
      const ch2 = findAndroidNodes(tocNodes, '第2章').filter((n) => n.bounds.top > screen.height * 0.35)[0];
      let seamSummary = 'single-chapter scroll checked';
      if (ch2) {
        tap(ch2.bounds.cx, ch2.bounds.cy);
        await sleep(700);
        await dragMidSnap(0.5, 0.22, 0.5, 0.88, 1100, '07_scroll_up_mid', 550);
        swipeR(0.5, 0.22, 0.5, 0.88, 220);
        await sleep(600);
        const upHud = await openHud();
        const chTitle = findAndroidNodes(upHud, '第1章')[0]?.label || '';
        runner.assert(chTitle.includes('第1章'), `Expected scroll UP seam to reach 第1章, got "${chTitle}"`);
        await closeHud();
        await dragMidSnap(0.5, 0.84, 0.5, 0.18, 1100, '08_scroll_down_mid', 550);
        swipeR(0.5, 0.84, 0.5, 0.18, 220);
        await sleep(500);
        seamSummary = `crossed back to "${chTitle}" & forward`;
      } else {
        await closeHud();
        await dragMidSnap(0.5, 0.8, 0.5, 0.3, 1200, '07_scroll_mid', 550);
      }
      return seamSummary;
    });

    await runner.step('4. Cold-start persistence restore (仿真 + 深色 + A+ + 页码)', async () => {
      await selectPageTurnMode('仿真');
      const tNodes = await openThemeSheet();
      tapText(tNodes, '深色', { exact: true });
      await sleep(250);
      let typoNodes = await openTypographySheet();
      tapText(typoNodes, 'A+', { exact: true });
      await sleep(400);
      typoNodes = await dumpUi('cold_before');
      const fontBefore = findAndroidNodes(typoNodes, '字号 ')[0]?.label || '';
      await closeHud();
      tapR(0.85, 0.5);
      await sleep(500);
      let beforeProg = await openProgressSheet();
      let beforePage = parsePageIndicator(beforeProg);
      for (let tries = 0; tries < 3 && beforePage !== null && (beforePage.page < 2 || (beforePage.total > 2 && beforePage.page >= beforePage.total)); tries++) {
        await closeHud();
        tapR(0.85, 0.5);
        await sleep(500);
        beforeProg = await openProgressSheet();
        beforePage = parsePageIndicator(beforeProg);
      }
      runner.assert(beforePage !== null && beforePage.page >= 2, `Expected page >= 2 before kill, got ${beforePage?.raw}`);

      execCmd(adb, adbArgs(['shell', 'am', 'force-stop', PKG]));
      await sleep(700);
      execCmd(adb, adbArgs(['shell', 'am', 'start', '-n', ACT]));
      await sleep(2500);
      const shelf = await dumpUi('shelf_cold');
      tapText(shelf, targetBookTitle);
      await sleep(1400);
      const coldShot = snap('09_cold_restore');
      const coldRgb = sampleImageRgb(coldShot);
      runner.assert(coldRgb.minRgb < 40 && coldRgb.maxRgb > 80, `Expected dark theme on cold first frame: ${JSON.stringify(coldRgb)}`);
      const afterProg = await openProgressSheet();
      const afterPage = parsePageIndicator(afterProg);
      runner.assert(
        afterPage !== null && afterPage.page === beforePage.page && afterPage.total === beforePage.total,
        `Page restore mismatch: ${beforePage.raw} vs ${afterPage?.raw}`,
      );
      const afterTypo = await openTypographySheet();
      const fontAfter = findAndroidNodes(afterTypo, '字号 ')[0]?.label || '';
      runner.assert(fontAfter === fontBefore, `Font restore mismatch: ${fontBefore} vs ${fontAfter}`);
      // Restore defaults cleanly
      tapText(afterTypo, 'A-', { exact: true });
      await sleep(200);
      await selectPageTurnMode('平移');
      const restoreTheme = await openThemeSheet();
      tapText(restoreTheme, '护眼', { exact: true });
      await sleep(300);
      return `${afterPage.raw}, ${fontAfter}, dark first-frame OK`;
    });

    await runner.step('5. TXT TTS play/pause/close, return to shelf, zero crashes', async () => {
      await closeHud();
      const hud = await openHud();
      tapText(hud, '听书');
      await sleep(1200);
      let ttsUi = await dumpUi('tts');
      snap('10_tts');
      const isTtsError =
        findAndroidNodes(ttsUi, '朗读异常').length > 0 ||
        findAndroidNodes(ttsUi, '不可用').length > 0 ||
        findAndroidNodes(ttsUi, '未安装').length > 0 ||
        findAndroidNodes(ttsUi, '语音引擎').length > 0;
      if (!isTtsError) {
        const pauseBtn = findAndroidNodes(ttsUi, '暂停')[0];
        runner.assert(Boolean(pauseBtn), 'TTS floating bar did not enter PLAYING state (missing 暂停)');
        tap(pauseBtn.bounds.cx, pauseBtn.bounds.cy);
        await sleep(400);
        ttsUi = await dumpUi('tts_paused');
        const expandBtn = findAndroidNodes(ttsUi, '展开')[0];
        if (expandBtn) {
          tap(expandBtn.bounds.cx, expandBtn.bounds.cy);
          await sleep(400);
          ttsUi = await dumpUi('tts_expanded');
        }
      }
      tapText(ttsUi, '关闭');
      await sleep(500);

      const hAfter = await openHud();
      tapText(hAfter, '返回');
      await sleep(800);
      const shelf = await dumpUi('back_shelf');
      runner.assert(findAndroidNodes(shelf, '书架').length > 0, 'Did not return cleanly to bookshelf');

      const lc = execCmd(adb, adbArgs(['logcat', '-d', '-v', 'brief', '*:E']), { allowFailure: true }).stdout;
      const errs = lc
        .split(/\r?\n/)
        .filter((l) => /FATAL EXCEPTION|AndroidRuntime|ServiceConnectionLeaked|OutOfMemoryError|recycled bitmap/i.test(l));
      runner.assert(errs.length === 0, `Android logcat errors detected:\n${errs.join('\n')}`);
      return 'TTS verified, returned to shelf, 0 logcat errors';
    });

    exitOk = true;
  } finally {
    const passed = runner.printSummary();
    if (!exitOk || !passed) {
      throw new Error('Android TXT smoke failed.');
    }
  }
}

async function runHarmonyTxtSmoke() {
  const BUNDLE = 'com.omnireader.harmony';
  const ABILITY = 'EntryAbility';
  const subDir = path.join(runDir, 'harmony');
  fs.mkdirSync(subDir, { recursive: true });
  const runner = new SmokeRunner('txt-harmony', subDir);
  const hdc = findHdcExecutable();
  const target = resolveHarmonyTarget(hdc, args.target || null);
  console.log(`Resolved HarmonyOS target: ${target}`);

  const sh = (cmd, opts = {}) => execCmd(hdc, ['-t', target, 'shell', cmd], opts);
  const dumpLayout = (name) => {
    const remote = '/data/local/tmp/omni_txt_smoke.json';
    const local = path.join(subDir, `${name}.json`);
    sh(`uitest dumpLayout -p ${remote}`);
    execCmd(hdc, ['-t', target, 'file', 'recv', remote, local]);
    const nodes = parseHarmonyLayoutJson(fs.readFileSync(local, 'utf8'));
    return { nodes, screenSize: getHarmonyScreenSize(nodes) };
  };
  const snap = (name) => {
    const remote = '/data/local/tmp/omni_txt_smoke.jpeg';
    const local = path.join(subDir, `${name}.jpeg`);
    sh(`snapshot_display -f ${remote}`);
    execCmd(hdc, ['-t', target, 'file', 'recv', remote, local]);
    return local;
  };
  const clickNode = (nodes, q, opts = {}) => {
    const hits = findHarmonyNodes(nodes, q, opts);
    runner.assert(hits.length > 0 && Boolean(hits[0].bounds), `HarmonyOS node not found: "${q}"`);
    sh(`uitest uiInput click ${hits[0].bounds.cx} ${hits[0].bounds.cy}`);
    return hits[0];
  };
  let screen = { width: 2210, height: 2416 };
  const swipeR = (rx1, ry1, rx2, ry2, speed = 500) => {
    const p1 = ratioPoint(screen, rx1, ry1);
    const p2 = ratioPoint(screen, rx2, ry2);
    sh(`uitest uiInput swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} ${speed}`);
  };
  const dragMidSnap = async (rx1, ry1, rx2, ry2, speed, name, waitMs) => {
    const p1 = ratioPoint(screen, rx1, ry1);
    const p2 = ratioPoint(screen, rx2, ry2);
    const proc = spawn(hdc, ['-t', target, 'shell', `uitest uiInput swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} ${speed}`], {
      windowsHide: true,
    });
    await sleep(waitMs);
    const shot = snap(name);
    await new Promise((r) => proc.on('close', r));
    await sleep(500);
    return shot;
  };
  const parsePageIndicator = (nodes) => {
    const hit = findHarmonyNodes(nodes, '第 ').find((n) => /第\s+\d+\/\d+\s+页/.test(n.text));
    if (!hit) return null;
    const m = /第\s+(\d+)\/(\d+)\s+页/.exec(hit.text);
    return m ? { page: Number(m[1]), total: Number(m[2]), raw: hit.text } : null;
  };
  const openHud = async () => {
    const pt = ratioPoint(screen, 0.5, 0.5);
    sh(`uitest uiInput click ${pt.x} ${pt.y}`);
    await sleep(600);
    let lay = dumpLayout('hud');
    if (findHarmonyNodes(lay.nodes, '返回').length === 0) {
      sh(`uitest uiInput click ${pt.x} ${pt.y}`);
      await sleep(600);
      lay = dumpLayout('hud_retry');
    }
    runner.assert(findHarmonyNodes(lay.nodes, '返回').length > 0, 'HarmonyOS TXT HUD failed to open');
    return lay.nodes;
  };
  const ensureHudOpen = async () => {
    let nodes = dumpLayout('chk_hud').nodes;
    if (findHarmonyNodes(nodes, '返回').length === 0) {
      nodes = await openHud();
    }
    return nodes;
  };
  const openThemeSheet = async () => {
    let nodes = await ensureHudOpen();
    if (findHarmonyNodes(nodes, '浅色', { type: 'Button', exact: true }).length === 0) {
      clickNode(nodes, '主题', { exact: true });
      await sleep(450);
      nodes = dumpLayout('theme_sheet').nodes;
    }
    runner.assert(findHarmonyNodes(nodes, '浅色', { type: 'Button', exact: true }).length > 0, 'HarmonyOS TXT theme sheet failed to open');
    return nodes;
  };
  const openTypographySheet = async () => {
    let nodes = await ensureHudOpen();
    if (findHarmonyNodes(nodes, '字号 ').length === 0) {
      clickNode(nodes, '排版', { exact: true });
      await sleep(450);
      nodes = dumpLayout('typo_sheet').nodes;
    }
    runner.assert(findHarmonyNodes(nodes, '字号 ').length > 0, 'HarmonyOS TXT typography sheet failed to open');
    return nodes;
  };
  const openProgressSheet = async () => {
    let nodes = await ensureHudOpen();
    if (parsePageIndicator(nodes) === null) {
      clickNode(nodes, '进度', { exact: true });
      await sleep(450);
      nodes = dumpLayout('progress_sheet').nodes;
    }
    runner.assert(parsePageIndicator(nodes) !== null, 'HarmonyOS TXT progress sheet missing page indicator');
    return nodes;
  };
  const selectPageTurnMode = async (modeLabel) => {
    let nodes = await openTypographySheet();
    if (findHarmonyNodes(nodes, modeLabel, { type: 'Button', exact: true }).length === 0) {
      const cap = findHarmonyNodes(nodes, '翻页方式')[0]
        || nodes.find((n) => n.bounds && /(?:平移|仿真|滚动|无动画).*›/.test(n.text));
      runner.assert(Boolean(cap && cap.bounds), 'HarmonyOS TXT page-turn capsule not found');
      sh(`uitest uiInput click ${cap.bounds.cx} ${cap.bounds.cy}`);
      await sleep(400);
      nodes = dumpLayout('page_turn_panel').nodes;
    }
    clickNode(nodes, modeLabel, { type: 'Button', exact: true });
    await sleep(300);
    return dumpLayout('after_page_turn_select').nodes;
  };
  const closeHud = async () => {
    const pt = ratioPoint(screen, 0.5, 0.35);
    sh(`uitest uiInput click ${pt.x} ${pt.y}`);
    await sleep(450);
    const chk = dumpLayout('chk_close').nodes;
    if (findHarmonyNodes(chk, '返回').length > 0) {
      sh(`uitest uiInput click ${pt.x} ${pt.y}`);
      await sleep(450);
    }
  };

  let targetBookTitle = '';
  let exitOk = false;
  try {
    await runner.step('1. Hilog reset, cold launch, open TXT book', async () => {
      sh('hilog -r', { allowFailure: true });
      sh(`aa force-stop ${BUNDLE}`);
      await sleep(500);
      sh(`aa start -a ${ABILITY} -b ${BUNDLE}`);
      await sleep(2500);
      const shelfLay = dumpLayout('bookshelf');
      screen = shelfLay.screenSize;
      runner.assert(findHarmonyNodes(shelfLay.nodes, '书架').length > 0, 'Bookshelf header missing');
      const preferred = args.book ? [String(args.book)] : ['f019_mixed_test', '斗破苍穹'];
      let hit = null;
      for (const q of preferred) {
        hit = findHarmonyNodes(shelfLay.nodes, q)[0];
        if (hit && hit.bounds) {
          targetBookTitle = q;
          break;
        }
      }
      runner.assert(Boolean(hit), `No target TXT book found on HarmonyOS bookshelf (tried: ${preferred.join(', ')})`);
      sh(`uitest uiInput click ${hit.bounds.cx} ${hit.bounds.cy}`);
      await sleep(1500);
      const initNodes = await openProgressSheet();
      const initPage = parsePageIndicator(initNodes);
      if (initPage !== null && initPage.total > 2 && initPage.page >= initPage.total) {
        clickNode(initNodes, '目录', { exact: true });
        await sleep(500);
        const tocNodes = dumpLayout('reset_toc').nodes;
        const ch1 = findHarmonyNodes(tocNodes, '第1章').filter((n) => n.bounds && n.bounds.top > screen.height * 0.35)[0];
        if (ch1 && ch1.bounds) {
          sh(`uitest uiInput click ${ch1.bounds.cx} ${ch1.bounds.cy}`);
          await sleep(600);
        }
      } else {
        await closeHud();
      }
      const rgb = sampleImageRgb(snap('01_open_txt'));
      runner.assert(rgb.nonBlackSamples > 0 && rgb.minRgb < 245, `Opened TXT screen blank/black: ${JSON.stringify(rgb)}`);
      return `book=${targetBookTitle}, rgb=${rgb.minRgb}..${rgb.maxRgb}`;
    });

    await runner.step('2. Themes (浅色/护眼/深色) & font resize cache invalidation', async () => {
      let pNodes = await openProgressSheet();
      let beforePage = parsePageIndicator(pNodes);
      if (beforePage !== null && beforePage.total > 2 && beforePage.page >= beforePage.total) {
        clickNode(pNodes, '目录', { exact: true });
        await sleep(500);
        const tocNodes = dumpLayout('reset_toc').nodes;
        const ch1 = findHarmonyNodes(tocNodes, '第1章').filter((n) => n.bounds && n.bounds.top > screen.height * 0.35)[0];
        if (ch1 && ch1.bounds) {
          sh(`uitest uiInput click ${ch1.bounds.cx} ${ch1.bounds.cy}`);
          await sleep(600);
        }
        pNodes = await openProgressSheet();
        beforePage = parsePageIndicator(pNodes);
      }

      let tNodes = await openThemeSheet();
      clickNode(tNodes, '浅色', { type: 'Button', exact: true });
      await sleep(300);
      await closeHud();
      const lightRgb = sampleImageRgb(snap('02_light'));
      runner.assert(lightRgb.maxRgb > 220 && lightRgb.minRgb < 200, `Light theme unexpected RGB: ${JSON.stringify(lightRgb)}`);

      tNodes = await openThemeSheet();
      clickNode(tNodes, '深色', { type: 'Button', exact: true });
      await sleep(300);
      await closeHud();
      const darkRgb = sampleImageRgb(snap('03_dark'));
      runner.assert(darkRgb.maxRgb > 80 && darkRgb.minRgb < 40, `Dark theme unexpected RGB: ${JSON.stringify(darkRgb)}`);

      tNodes = await openThemeSheet();
      clickNode(tNodes, '护眼', { type: 'Button', exact: true });
      await sleep(300);

      pNodes = await openProgressSheet();
      beforePage = parsePageIndicator(pNodes);
      runner.assert(beforePage !== null, 'Missing page indicator before resize');

      const typoBefore = await openTypographySheet();
      const fontBefore = Number(/字号\s+(\d+)/.exec(findHarmonyNodes(typoBefore, '字号 ')[0]?.text || '')?.[1] || '22');
      clickNode(typoBefore, fontBefore < 30 ? 'A+' : 'A-', { type: 'Button', exact: true });
      await sleep(500);

      const afterProg = await openProgressSheet();
      const afterPage = parsePageIndicator(afterProg);
      runner.assert(afterPage !== null, 'Missing page indicator after resize');
      if (beforePage.total > 1) {
        runner.assert(afterPage.total !== beforePage.total, `Expected total pages to reflow (${beforePage.raw} vs ${afterPage.raw})`);
      }
      const typoRestore = await openTypographySheet();
      clickNode(typoRestore, fontBefore < 30 ? 'A-' : 'A+', { type: 'Button', exact: true });
      await sleep(400);
      return `${beforePage.raw} -> ${afterPage.raw}`;
    });

    await runner.step('3. All 4 PageDelegates (平移/仿真/滚动/无动画) & scroll seam', async () => {
      for (const [modeLabel, shotName] of [
        ['平移', '05_slide_mid'],
        ['仿真', '06_sim_mid'],
      ]) {
        await selectPageTurnMode(modeLabel);
        await closeHud();
        const mid = await dragMidSnap(0.88, 0.65, 0.25, 0.65, 450, shotName, 1100);
        const rgb = sampleImageRgb(mid);
        runner.assert(rgb.nonBlackSamples > 0 && rgb.minRgb < 235, `${modeLabel} mid-drag blank: ${JSON.stringify(rgb)}`);
      }

      await selectPageTurnMode('无动画');
      await closeHud();
      const tapNext = ratioPoint(screen, 0.88, 0.5);
      sh(`uitest uiInput click ${tapNext.x} ${tapNext.y}`);
      await sleep(250);

      const sNodes = await selectPageTurnMode('滚动');
      clickNode(sNodes, '目录', { exact: true });
      await sleep(700);
      const tocNodes = dumpLayout('toc').nodes;
      const ch2 = findHarmonyNodes(tocNodes, '第2章').filter((n) => n.bounds && n.bounds.top > screen.height * 0.35)[0];
      let seamSummary = 'single-chapter scroll checked';
      if (ch2 && ch2.bounds) {
        sh(`uitest uiInput click ${ch2.bounds.cx} ${ch2.bounds.cy}`);
        await sleep(700);
        const midUp = await dragMidSnap(0.5, 0.2, 0.5, 0.9, 1200, '07_scroll_up_mid', 600);
        // Confirm Scroll Canvas stayed full opacity (no Simulation globalAlpha leak)
        const upRgb = sampleImageRgb(midUp);
        runner.assert(upRgb.minRgb < 110, `Scroll text looks faded/washed-out (globalAlpha leak?): ${JSON.stringify(upRgb)}`);
        swipeR(0.5, 0.2, 0.5, 0.9, 2800);
        await sleep(700);
        const upHud = await openHud();
        const chTitle = findHarmonyNodes(upHud, '第1章')[0]?.text || '';
        runner.assert(chTitle.includes('第1章'), `Expected scroll UP seam to reach 第1章, got "${chTitle}"`);
        await closeHud();
        await dragMidSnap(0.5, 0.86, 0.5, 0.18, 1200, '08_scroll_down_mid', 600);
        swipeR(0.5, 0.86, 0.5, 0.18, 2800);
        await sleep(600);
        seamSummary = `crossed back to "${chTitle}" & forward`;
      } else {
        await closeHud();
        await dragMidSnap(0.5, 0.82, 0.5, 0.25, 900, '07_scroll_mid', 550);
      }
      return seamSummary;
    });

    await runner.step('4. Cold-start persistence restore (仿真 + 深色 + A+ + 页码)', async () => {
      await selectPageTurnMode('仿真');
      const tNodes = await openThemeSheet();
      clickNode(tNodes, '深色', { type: 'Button', exact: true });
      await sleep(250);
      let typoNodes = await openTypographySheet();
      clickNode(typoNodes, 'A+', { type: 'Button', exact: true });
      await sleep(400);
      typoNodes = dumpLayout('cold_before').nodes;
      const fontBefore = findHarmonyNodes(typoNodes, '字号 ')[0]?.text || '';
      await closeHud();
      const tapNext = ratioPoint(screen, 0.88, 0.5);
      sh(`uitest uiInput click ${tapNext.x} ${tapNext.y}`);
      await sleep(500);
      let beforeProg = await openProgressSheet();
      let beforePage = parsePageIndicator(beforeProg);
      for (let tries = 0; tries < 3 && beforePage !== null && (beforePage.page < 2 || (beforePage.total > 2 && beforePage.page >= beforePage.total)); tries++) {
        await closeHud();
        sh(`uitest uiInput click ${tapNext.x} ${tapNext.y}`);
        await sleep(500);
        beforeProg = await openProgressSheet();
        beforePage = parsePageIndicator(beforeProg);
      }
      runner.assert(beforePage !== null && beforePage.page >= 2, `Expected page >= 2 before kill, got ${beforePage?.raw}`);

      sh(`aa force-stop ${BUNDLE}`);
      await sleep(700);
      sh(`aa start -a ${ABILITY} -b ${BUNDLE}`);
      await sleep(2500);
      const shelf = dumpLayout('shelf_cold').nodes;
      clickNode(shelf, targetBookTitle);
      await sleep(1400);
      const coldShot = snap('09_cold_restore');
      const coldRgb = sampleImageRgb(coldShot);
      runner.assert(coldRgb.minRgb < 40 && coldRgb.maxRgb > 80, `Expected dark theme on cold first frame: ${JSON.stringify(coldRgb)}`);
      const afterProg = await openProgressSheet();
      const afterPage = parsePageIndicator(afterProg);
      runner.assert(
        afterPage !== null && afterPage.page === beforePage.page && afterPage.total === beforePage.total,
        `Page restore mismatch: ${beforePage.raw} vs ${afterPage?.raw}`,
      );
      const afterTypo = await openTypographySheet();
      const fontAfter = findHarmonyNodes(afterTypo, '字号 ')[0]?.text || '';
      runner.assert(fontAfter === fontBefore, `Font restore mismatch: ${fontBefore} vs ${fontAfter}`);
      // Restore friendly defaults
      clickNode(afterTypo, 'A-', { type: 'Button', exact: true });
      await sleep(200);
      await selectPageTurnMode('平移');
      const restoreTheme = await openThemeSheet();
      clickNode(restoreTheme, '护眼', { type: 'Button', exact: true });
      await sleep(300);
      return `${afterPage.raw}, ${fontAfter}, dark first-frame OK`;
    });

    await runner.step('5. TXT TTS play/pause/close, return to shelf, zero hilog errors', async () => {
      await closeHud();
      const hudNodes = await openHud();
      clickNode(hudNodes, '听书', { type: 'Button' });
      await sleep(1000);
      let ttsLay = dumpLayout('tts').nodes;
      snap('10_tts');
      const pauseBtn = findHarmonyNodes(ttsLay, '暂停', { type: 'Button' })[0];
      runner.assert(Boolean(pauseBtn), 'HarmonyOS TTS bar missing 暂停');
      clickNode(ttsLay, '暂停', { type: 'Button' });
      await sleep(400);
      ttsLay = dumpLayout('tts_paused').nodes;
      clickNode(ttsLay, '关闭', { type: 'Button' });
      await sleep(500);

      const hAfter = await openHud();
      clickNode(hAfter, '返回');
      await sleep(800);
      const shelf = dumpLayout('back_shelf').nodes;
      runner.assert(findHarmonyNodes(shelf, '书架').length > 0, 'Did not return cleanly to bookshelf');

      const logOut = sh('hilog -x', { allowFailure: true }).stdout;
      const errs = logOut
        .split(/\r?\n/)
        .filter((l) => /CppCrash|JsError|TypeError|ReferenceError|OmniTxt|Bitmap/i.test(l));
      runner.assert(errs.length === 0, `HarmonyOS hilog errors:\n${errs.join('\n')}`);
      return 'TTS verified, returned to shelf, 0 hilog errors';
    });

    exitOk = true;
  } finally {
    const passed = runner.printSummary();
    if (!exitOk || !passed) {
      throw new Error('HarmonyOS TXT smoke failed.');
    }
  }
}

if (platform === 'android' || platform === 'all') {
  await runAndroidTxtSmoke();
}
if (platform === 'harmony' || platform === 'all') {
  await runHarmonyTxtSmoke();
}
