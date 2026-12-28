#!/usr/bin/env node
import path from 'node:path';
import {
  findAdbExecutable,
  getAndroidScreenSize,
  resolveAndroidSerial,
  execCmd,
  parseCliArgs,
  sleep,
} from './lib/cli_tools.mjs';
import {
  parseAndroidUiXml,
  findAndroidNodes,
  ratioPoint,
  sampleImageRgb,
} from './lib/ui_inspector.mjs';
import { createSmokeRunDir, SmokeRunner } from './lib/smoke_report.mjs';

const PKG = 'com.omnireader.app';
const ACT = `${PKG}/.MainActivity`;

const args = parseCliArgs();
const bookQuery = String(args.book || '龙族');
const runDir = createSmokeRunDir('android');
const runner = new SmokeRunner('android', runDir);

const adb = findAdbExecutable();
const serial = await resolveAndroidSerial(adb, args.serial || null);
console.log(`Resolved Android device: ${serial} (adb=${adb})`);

function adbArgs(rest) {
  return ['-s', serial, ...rest];
}

function getScreenSize() {
  return getAndroidScreenSize(adb, serial);
}

const screen = getScreenSize();
console.log(`Android screen size: ${screen.width}x${screen.height}`);

async function tapPoint(x, y) {
  execCmd(adb, adbArgs(['shell', 'input', 'tap', String(x), String(y)]));
}

async function tapRatio(rx, ry) {
  const pt = ratioPoint(screen, rx, ry);
  await tapPoint(pt.x, pt.y);
}

async function swipeRatio(rx1, ry1, rx2, ry2, durationMs = 300) {
  const p1 = ratioPoint(screen, rx1, ry1);
  const p2 = ratioPoint(screen, rx2, ry2);
  execCmd(
    adb,
    adbArgs(['shell', 'input', 'swipe', String(p1.x), String(p1.y), String(p2.x), String(p2.y), String(durationMs)]),
  );
}

async function dumpUi(name) {
  const remote = '/sdcard/omni_smoke_ui.xml';
  const local = path.join(runDir, `${name}.xml`);
  execCmd(adb, adbArgs(['shell', 'uiautomator', 'dump', remote]));
  execCmd(adb, adbArgs(['pull', remote, local]));
  // Allow ColorOS / Android Accessibility service to detach cleanly before next input tap
  await sleep(900);
  const fs = await import('node:fs');
  return parseAndroidUiXml(fs.readFileSync(local, 'utf8'));
}

function screenshot(name) {
  const remote = '/sdcard/omni_smoke_shot.png';
  const local = path.join(runDir, `${name}.png`);
  execCmd(adb, adbArgs(['shell', 'screencap', '-p', remote]));
  execCmd(adb, adbArgs(['pull', remote, local]));
  return local;
}

function getRelocateEvents() {
  const res = execCmd(adb, adbArgs(['logcat', '-d', '-s', 'OmniEpubWebView:D']), { allowFailure: true });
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
    await sleep(350);
  }
  return getRelocateEvents();
}

async function tapUiText(nodes, query, opts = {}) {
  const hits = findAndroidNodes(nodes, query, opts);
  runner.assert(hits.length > 0, `Expected UI node containing "${query}"`);
  const target = hits[0].bounds;
  execCmd(adb, adbArgs(['shell', 'input', 'tap', String(target.cx), String(target.cy)]));
  return hits[0];
}

async function openReaderHud() {
  for (const pt of [
    [0.5, 0.5],
    [0.5, 0.5],
    [0.5, 0.35],
  ]) {
    await tapRatio(pt[0], pt[1]);
    await sleep(900);
    const nodes = await dumpUi('hud');
    if (findAndroidNodes(nodes, '目录').length > 0) {
      return nodes;
    }
  }
  return dumpUi('hud');
}

async function selectEpubTocChapter(chapterQuery) {
  let nodes = await dumpUi('pre_toc');
  if (findAndroidNodes(nodes, '目录').length === 0) {
    nodes = await openReaderHud();
  }
  const tocBtnHits = findAndroidNodes(nodes, '目录').filter((n) => !n.label.includes('章节目录'));
  const tocBtn = tocBtnHits[tocBtnHits.length - 1] || findAndroidNodes(nodes, '目录')[0];
  runner.assert(Boolean(tocBtn), 'HUD "目录" button not found');
  execCmd(adb, adbArgs(['shell', 'input', 'tap', String(tocBtn.bounds.cx), String(tocBtn.bounds.cy)]));
  await sleep(800);
  let tocNodes = await dumpUi(`toc_${chapterQuery}`);
  const findTocRow = (list) =>
    findAndroidNodes(list, chapterQuery).filter(
      (n) =>
        n.bounds.top > screen.height * 0.5 &&
        n.bounds.bottom < screen.height * 0.9 &&
        !n.label.includes('目录 (') &&
        !n.label.includes('已读'),
    );
  let drawerItems = findTocRow(tocNodes);
  for (let s = 0; s < 3 && drawerItems.length === 0; s++) {
    await swipeRatio(0.5, 0.65, 0.5, 0.86, 300);
    await sleep(500);
    tocNodes = await dumpUi(`toc_${chapterQuery}_scroll${s}`);
    drawerItems = findTocRow(tocNodes);
  }
  const targetNode = drawerItems[0];
  runner.assert(Boolean(targetNode), `TOC item "${chapterQuery}" not found in drawer`);
  const prevCount = getRelocateEvents().length;
  execCmd(adb, adbArgs(['shell', 'input', 'tap', String(targetNode.bounds.cx), String(targetNode.bounds.cy)]));
  await sleep(1600);
  const events = await waitForNewRelocate(prevCount, 5000);
  return events[events.length - 1] || null;
}

let exitOk = false;
try {
  await runner.step('1. Clear logcat, launch app, open target book', async () => {
    execCmd(adb, adbArgs(['logcat', '-c']));
    execCmd(adb, adbArgs(['shell', 'am', 'force-stop', PKG]));
    await sleep(600);
    execCmd(adb, adbArgs(['shell', 'am', 'start', '-n', ACT]));
    await sleep(3000);

    const shelfNodes = await dumpUi('bookshelf');
    runner.assert(findAndroidNodes(shelfNodes, '书架').length > 0, 'Bookshelf header "书架" not visible');
    await tapUiText(shelfNodes, bookQuery);
    const evs = await waitForNewRelocate(0, 10_000);
    runner.assert(evs.length > 0, 'Expected at least one onRelocate event after opening EPUB');
    const shot = screenshot('01_open_book');
    const rgb = sampleImageRgb(shot);
    runner.assert(rgb.nonBlackSamples > 0, 'Opened EPUB screenshot looks completely black');
    return `spine=${evs[evs.length - 1].spine} (${evs[evs.length - 1].title})`;
  });

  await runner.step('2. Intra-chapter tap/swipe & cross-chapter boundaries', async () => {
    const startEv = await selectEpubTocChapter('序章');
    runner.assert(startEv !== null, 'Failed to jump to 序章');
    const baseSpine = startEv.spine;

    let beforeCount = getRelocateEvents().length;
    await tapRatio(0.9, 0.5);
    let evs = await waitForNewRelocate(beforeCount, 4000);
    const afterRightTap = evs[evs.length - 1];
    runner.assert(afterRightTap.page >= 1, `Expected page >= 1 after right tap, got ${afterRightTap.page}`);

    beforeCount = evs.length;
    await tapRatio(0.1, 0.5);
    evs = await waitForNewRelocate(beforeCount, 4000);
    const afterLeftTap = evs[evs.length - 1];
    runner.assert(afterLeftTap.page < afterRightTap.page, `Expected page to decrease after left tap`);

    beforeCount = evs.length;
    await swipeRatio(0.85, 0.5, 0.15, 0.5, 300);
    evs = await waitForNewRelocate(beforeCount, 4000);
    const afterSwipeNext = evs[evs.length - 1];
    runner.assert(afterSwipeNext.page > afterLeftTap.page, 'Expected page to advance on left swipe');

    // Cross-chapter boundary: go to next chapter page 0 -> swipe right back to baseSpine
    const nextChEv = await selectEpubTocChapter('第一幕');
    runner.assert(nextChEv && nextChEv.spine === baseSpine + 1, `Expected spine ${baseSpine + 1}, got ${nextChEv?.spine}`);

    beforeCount = getRelocateEvents().length;
    await swipeRatio(0.15, 0.5, 0.85, 0.5, 320);
    evs = await waitForNewRelocate(beforeCount, 5000);
    const prevCross = evs[evs.length - 1];
    runner.assert(prevCross.spine === baseSpine, `Expected cross-chapter prev to spine ${baseSpine}, got ${prevCross.spine}`);

    beforeCount = evs.length;
    await tapRatio(0.9, 0.5);
    evs = await waitForNewRelocate(beforeCount, 5000);
    const nextCross = evs[evs.length - 1];
    runner.assert(nextCross.spine === baseSpine + 1, `Expected cross-chapter next to spine ${baseSpine + 1}, got ${nextCross.spine}`);
    return `verified tap/swipe & boundary ${baseSpine} <-> ${baseSpine + 1}`;
  });

  await runner.step('3. Native unified EPUB TOC navigation & HUD verification (zero dual-mode switch)', async () => {
    const hudNodes = await openReaderHud();
    await tapUiText(hudNodes, '排版');
    await sleep(600);
    const typoNodes = await dumpUi('verify_no_dual_mode');
    runner.assert(
      findAndroidNodes(typoNodes, '原书样式').length === 0,
      'Unified native typography HUD must not expose 原书样式 switch',
    );
    await tapRatio(0.5, 0.3);
    await sleep(500);
    if (findAndroidNodes(await dumpUi('chk_hud_closed'), '返回').length > 0) {
      await tapRatio(0.5, 0.3);
      await sleep(500);
    }

    const jumped = await selectEpubTocChapter('第一幕');
    runner.assert(jumped !== null, 'Failed to navigate to 第一幕 via native TOC');
    const shot = screenshot('03_native_toc_jump');
    const rgb = sampleImageRgb(shot);
    runner.assert(rgb.minRgb < 245 && rgb.nonBlackSamples > 0, 'Native TOC target screen appears blank');
    return `jumped to spine ${jumped.spine} (${jumped.title}) in unified native mode`;
  });

  await runner.step('4. Font reflow & force-stop cold-start restore', async () => {
    const chEv = await selectEpubTocChapter('序章');
    runner.assert(chEv !== null, 'Failed to select 序章');
    // Move to page 2 (not page 0)
    for (let i = 0; i < 2; i++) {
      const prev = getRelocateEvents().length;
      await tapRatio(0.9, 0.5);
      await waitForNewRelocate(prev, 3500);
    }

    let hudNodes = await openReaderHud();
    await tapUiText(hudNodes, '排版');
    await sleep(600);
    let settingsNodes = await dumpUi('settings_before');
    const sizeMatchBefore = settingsNodes.map((n) => /^字号\s+(\d+)$/.exec(n.label)).find(Boolean);
    runner.assert(Boolean(sizeMatchBefore), 'Font size indicator "字号 N" not found');
    const fontBefore = Number(sizeMatchBefore[1]);

    const prevCount = getRelocateEvents().length;
    if (fontBefore < 34) {
      await tapUiText(settingsNodes, 'A+');
    } else {
      await tapUiText(settingsNodes, 'A-');
    }
    const evsAfterResize = await waitForNewRelocate(prevCount, 4500);
    settingsNodes = await dumpUi('settings_after');
    const sizeMatchAfter = settingsNodes.map((n) => /^字号\s+(\d+)$/.exec(n.label)).find(Boolean);
    runner.assert(Boolean(sizeMatchAfter), 'Font size indicator missing after resize');
    const fontExpected = Number(sizeMatchAfter[1]);
    runner.assert(fontExpected !== fontBefore, `Expected font size to change from ${fontBefore}`);
    const latestBeforeKill = evsAfterResize[evsAfterResize.length - 1];
    runner.assert(latestBeforeKill.page >= 1, `Expected page >= 1 before kill, got ${latestBeforeKill.page}`);

    // Dismiss HUD before force-stop so state settles cleanly
    await tapRatio(0.5, 0.4);
    await sleep(1000);

    execCmd(adb, adbArgs(['logcat', '-c']));
    execCmd(adb, adbArgs(['shell', 'am', 'force-stop', PKG]));
    await sleep(600);
    execCmd(adb, adbArgs(['shell', 'am', 'start', '-n', ACT]));
    await sleep(3000);

    const shelfNodes = await dumpUi('bookshelf_after_kill');
    await tapUiText(shelfNodes, bookQuery);
    const restoredEvs = await waitForNewRelocate(0, 10_000);
    runner.assert(restoredEvs.length > 0, 'No onRelocate after cold restart');
    const restored = restoredEvs[restoredEvs.length - 1];
    runner.assert(restored.spine === latestBeforeKill.spine, `Restored spine ${restored.spine} != ${latestBeforeKill.spine}`);
    runner.assert(restored.total === latestBeforeKill.total, `Restored total pages ${restored.total} != ${latestBeforeKill.total}`);
    runner.assert(restored.page >= 1, `Restored page ${restored.page} regressed to 0`);

    // Verify font size persisted in HUD and restore original size cleanly
    const hudAfter = await openReaderHud();
    await tapUiText(hudAfter, '排版');
    await sleep(500);
    const restoredSettings = await dumpUi('settings_restored');
    const restoredFontMatch = restoredSettings.map((n) => /^字号\s+(\d+)$/.exec(n.label)).find(Boolean);
    runner.assert(restoredFontMatch && Number(restoredFontMatch[1]) === fontExpected, `Restored font size mismatch`);
    // Restore original font size
    await tapUiText(restoredSettings, fontBefore > fontExpected ? 'A+' : 'A-');
    await sleep(600);
    execCmd(adb, adbArgs(['shell', 'input', 'keyevent', '4']));
    await sleep(600);
    screenshot('04_cold_restored');
    return `font=${fontExpected}, page=${restored.page}/${restored.total}`;
  });

  await runner.step('5. TTS read-aloud floating bar controls & cleanup', async () => {
    const hudNodes = await openReaderHud();
    await tapUiText(hudNodes, '听书');
    await sleep(3000);

    let barNodes = await dumpUi('tts_playing');
    screenshot('05_tts_playing');
    const isError =
      findAndroidNodes(barNodes, '朗读异常').length > 0 ||
      findAndroidNodes(barNodes, '不可用').length > 0 ||
      findAndroidNodes(barNodes, '未安装').length > 0 ||
      findAndroidNodes(barNodes, '语音引擎').length > 0;
    if (isError) {
      await tapUiText(barNodes, '关闭');
      await sleep(700);
      return 'TTS graceful fallback error banner verified & closed';
    }

    runner.assert(findAndroidNodes(barNodes, '暂停').length > 0, 'Expected TTS floating bar "暂停" button');
    await tapUiText(barNodes, '暂停');
    await sleep(900);
    barNodes = await dumpUi('tts_paused');
    runner.assert(findAndroidNodes(barNodes, '继续').length > 0, 'Expected TTS floating bar "继续" after pause');

    await tapUiText(barNodes, '继续');
    await sleep(600);
    const speedNode = barNodes.find((n) => /^\d+(?:\.\d+)?x$/.test(n.label));
    runner.assert(Boolean(speedNode), 'TTS speed button not found');
    execCmd(adb, adbArgs(['shell', 'input', 'tap', String(speedNode.bounds.cx), String(speedNode.bounds.cy)]));
    await sleep(600);
    await tapUiText(barNodes, '定时');
    await sleep(600);
    barNodes = await dumpUi('tts_timer_menu');
    runner.assert(findAndroidNodes(barNodes, '15 分钟').length > 0, 'Expected "15 分钟" option in sleep timer menu');
    await tapUiText(barNodes, '15 分钟');
    await sleep(800);
    barNodes = await dumpUi('tts_speed_timer');
    screenshot('05_tts_speed_timer');
    const timerCountdown = barNodes.find((n) => /^(15:00|14:\d\d|15m)$/.test(n.label));
    runner.assert(Boolean(timerCountdown), 'Expected sleep timer countdown (15:00/14:xx) after selecting 15 分钟');

    await tapUiText(barNodes, '关闭');
    await sleep(800);
    const afterClose = await dumpUi('tts_closed');
    runner.assert(findAndroidNodes(afterClose, '关闭').length === 0, 'TTS floating bar remained visible after 关闭');
    return 'TTS play/pause/resume/speed/timer/close verified';
  });

  await runner.step('6. Return to bookshelf, exit, verify zero crash/JS error/ServiceConnectionLeaked', async () => {
    const hudNodes = await openReaderHud();
    await tapUiText(hudNodes, '返回');
    await sleep(1500);
    const shelfNodes = await dumpUi('final_shelf');
    runner.assert(findAndroidNodes(shelfNodes, '书架').length > 0, 'Failed to return to bookshelf');

    execCmd(adb, adbArgs(['shell', 'input', 'keyevent', '4']));
    await sleep(400);
    execCmd(adb, adbArgs(['shell', 'input', 'keyevent', '4']));
    await sleep(1500);

    const logRes = execCmd(adb, adbArgs(['logcat', '-d']), { allowFailure: true });
    const lines = logRes.stdout.split(/\r?\n/);
    const bad = lines.filter(
      (l) =>
        /FATAL EXCEPTION/i.test(l) ||
        /ServiceConnectionLeaked/i.test(l) ||
        /\[JS ERROR\]/i.test(l) ||
        (/OmniEpubWebView/.test(l) && /\bE\s+OmniEpubWebView/.test(l)),
    );
    runner.assert(bad.length === 0, `Detected fatal/JS/leak logs:\n${bad.slice(0, 5).join('\n')}`);
    return 'logcat clean (0 fatal, 0 JS errors, 0 ServiceConnectionLeaked)';
  });

  exitOk = runner.printSummary();
} catch (_err) {
  runner.printSummary();
  exitOk = false;
}

process.exit(exitOk ? 0 : 1);
