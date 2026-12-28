#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';
import {
  findAdbExecutable,
  findHdcExecutable,
  resolveAndroidSerial,
  resolveHarmonyTarget,
  getAndroidScreenSize,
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
} from './lib/ui_inspector.mjs';
import { createSmokeRunDir, SmokeRunner } from './lib/smoke_report.mjs';
import { startTempWebDavServer } from './lib/webdav_server.mjs';

const ANDROID_PKG = 'com.omnireader.app';
const ANDROID_ACT = `${ANDROID_PKG}/.MainActivity`;
const HARMONY_BUNDLE = 'com.omnireader.harmony';
const HARMONY_ABILITY = 'EntryAbility';

const args = parseCliArgs();
const bookQuery = String(args.book || '龙族');
const port = Number(args.port || 18080);
const user = String(args.user || 'omni');
const pass = String(args.pass || 'omni123');
const runDir = createSmokeRunDir('webdav_sync');
const webdavDataDir = path.join(runDir, 'webdav_data');
const webdavLogFile = path.join(runDir, 'webdav_requests.log');
const runner = new SmokeRunner('webdav_sync', runDir);

const adb = findAdbExecutable();
const hdc = findHdcExecutable();
const androidSerial = await resolveAndroidSerial(adb, args.serial || null);
const harmonyTarget = resolveHarmonyTarget(hdc, args.target || null);

console.log(`Android: ${androidSerial}`);
console.log(`HarmonyOS: ${harmonyTarget}`);

const aArgs = (rest) => ['-s', androidSerial, ...rest];
const hArgs = (rest) => ['-t', harmonyTarget, ...rest];
const hShell = (cmd, opts = {}) => execCmd(hdc, hArgs(['shell', cmd]), opts);

const aScreen = getAndroidScreenSize(adb, androidSerial);

async function aDump(tag) {
  const local = path.join(runDir, `a_${tag}.xml`);
  execCmd(adb, aArgs(['shell', 'uiautomator', 'dump', '/sdcard/omni_sync_ui.xml']));
  execCmd(adb, aArgs(['pull', '/sdcard/omni_sync_ui.xml', local]));
  await sleep(800);
  return parseAndroidUiXml(fs.readFileSync(local, 'utf8'));
}

function hDump(tag) {
  const local = path.join(runDir, `h_${tag}.json`);
  hShell('uitest dumpLayout -p /data/local/tmp/omni_sync_layout.json');
  execCmd(hdc, hArgs(['file', 'recv', '/data/local/tmp/omni_sync_layout.json', local]));
  const nodes = parseHarmonyLayoutJson(fs.readFileSync(local, 'utf8'));
  return { nodes, screenSize: getHarmonyScreenSize(nodes) };
}

function aTap(x, y) {
  execCmd(adb, aArgs(['shell', 'input', 'tap', String(x), String(y)]));
}

function hTap(x, y) {
  hShell(`uitest uiInput click ${x} ${y}`);
}

function aTapRatio(rx, ry) {
  const pt = ratioPoint(aScreen, rx, ry);
  aTap(pt.x, pt.y);
}

function hTapRatio(screenSize, rx, ry) {
  const pt = ratioPoint(screenSize, rx, ry);
  hTap(pt.x, pt.y);
}

async function ensureAndroidConfigured(baseUrl) {
  let nodes = await aDump('a_sync_check');
  const settingsTab = findAndroidNodes(nodes, '设置')[0];
  runner.assert(Boolean(settingsTab), 'Android Settings tab not found');
  aTap(settingsTab.bounds.cx, settingsTab.bounds.cy);
  await sleep(900);

  nodes = await aDump('a_settings_page');
  let syncEntry = findAndroidNodes(nodes, '云同步（WebDAV）')[0] || findAndroidNodes(nodes, '云同步')[0];
  for (let s = 0; s < 3 && !syncEntry; s++) {
    const p1 = ratioPoint(aScreen, 0.5, 0.78);
    const p2 = ratioPoint(aScreen, 0.5, 0.28);
    execCmd(adb, aArgs(['shell', `input swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} 350`]));
    await sleep(600);
    nodes = await aDump(`a_settings_scroll_${s}`);
    syncEntry = findAndroidNodes(nodes, '云同步（WebDAV）')[0] || findAndroidNodes(nodes, '云同步')[0];
  }
  runner.assert(Boolean(syncEntry), 'Android Settings -> WebDAV Sync entry not found');
  aTap(syncEntry.bounds.cx, syncEntry.bounds.cy);
  await sleep(900);

  nodes = await aDump('a_sync_page');
  for (let s = 0; s < 2 && nodes.filter((n) => n.cls.includes('EditText')).length < 3; s++) {
    const p1 = ratioPoint(aScreen, 0.5, 0.75);
    const p2 = ratioPoint(aScreen, 0.5, 0.25);
    execCmd(adb, aArgs(['shell', `input swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} 350`]));
    await sleep(600);
    nodes = await aDump(`a_sync_page_scroll_${s}`);
  }
  const hasUrl = findAndroidNodes(nodes, `127.0.0.1:${port}`).length > 0;
  if (!hasUrl) {
    const edits = nodes.filter((n) => n.cls.includes('EditText'));
    runner.assert(edits.length >= 3, 'Expected WebDAV EditText fields on Android');
    const clearField = async (delCount = 24) => {
      const dels = Array(delCount).fill('67').join(' ');
      execCmd(adb, aArgs(['shell', `input keyevent KEYCODE_MOVE_END && input keyevent ${dels}`]));
      await sleep(350);
    };
    const typePaced = (text) => {
      const chunks = [];
      for (let i = 0; i < text.length; i += 3) {
        const chunk = text.slice(i, i + 3).replace(/'/g, "'\\''");
        chunks.push(`input text '${chunk}'`);
      }
      if (chunks.length > 0) {
        execCmd(adb, aArgs(['shell', chunks.join(' && sleep 0.14 && ')]));
      }
    };
    const fillField = async (editIndex, value, checkFn) => {
      for (let attempt = 0; attempt < 3; attempt++) {
        const curNodes = await aDump(`a_sync_f${editIndex}_${attempt}`);
        const curEdits = curNodes.filter((n) => n.cls.includes('EditText'));
        const curNode = curEdits[editIndex];
        if (!curNode) break;
        if (attempt > 0 && checkFn(curNode)) return;
        if (attempt === 0 && checkFn(curNode)) return;
        aTap(curNode.bounds.cx, curNode.bounds.cy);
        await sleep(450);
        if (curNode.text && curNode.text.length > 0) {
          await clearField(Math.min(35, curNode.text.length + 12));
        }
        if (attempt > 0) {
          execCmd(adb, aArgs(['shell', 'input', 'keyevent', '59']), { allowFailure: true });
          await sleep(250);
        }
        typePaced(value);
        await sleep(400);
        execCmd(adb, aArgs(['shell', 'input', 'keyevent', '4']), { allowFailure: true });
        await sleep(450);
      }
    };
    await fillField(0, baseUrl, (n) => n.text === baseUrl);
    await fillField(1, user, (n) => n.text === user);
    await fillField(2, pass, (n) => n.text && n.text.length === pass.length);
    nodes = await aDump('a_sync_filled');
  }
  let testNodes = await aDump('a_sync_test');
  let saveBtn = findAndroidNodes(testNodes, '保存配置')[0];
  let testBtn = findAndroidNodes(testNodes, '测试连接')[0];
  if (!testBtn || !saveBtn) {
    const p1 = ratioPoint(aScreen, 0.5, 0.75);
    const p2 = ratioPoint(aScreen, 0.5, 0.3);
    execCmd(adb, aArgs(['shell', `input swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} 350`]));
    await sleep(600);
    testNodes = await aDump('a_sync_test_scroll');
    saveBtn = findAndroidNodes(testNodes, '保存配置')[0];
    testBtn = findAndroidNodes(testNodes, '测试连接')[0];
  }
  runner.assert(Boolean(saveBtn), 'Android "保存配置" button not found');
  aTap(saveBtn.bounds.cx, saveBtn.bounds.cy);
  await sleep(700);
  runner.assert(Boolean(testBtn), 'Android "测试连接" button not found');
  aTap(testBtn.bounds.cx, testBtn.bounds.cy);
  await sleep(1800);
  let resNodes = await aDump('a_sync_res');
  for (let s = 0; s < 2 && findAndroidNodes(resNodes, '连接测试成功').length === 0; s++) {
    const p1 = ratioPoint(aScreen, 0.5, 0.25);
    const p2 = ratioPoint(aScreen, 0.5, 0.82);
    execCmd(adb, aArgs(['shell', `input swipe ${p1.x} ${p1.y} ${p2.x} ${p2.y} 300`]));
    await sleep(600);
    resNodes = await aDump(`a_sync_res_top_${s}`);
  }
  runner.assert(findAndroidNodes(resNodes, '连接测试成功').length > 0, 'Android WebDAV connection test did not succeed');

  const shelfTab = findAndroidNodes(resNodes, '书架')[0];
  runner.assert(Boolean(shelfTab), 'Android Bookshelf tab not found');
  aTap(shelfTab.bounds.cx, shelfTab.bounds.cy);
  await sleep(900);
}

async function ensureHarmonyConfigured(baseUrl) {
  let lay = hDump('h_sync_check');
  const settingsTab = findHarmonyNodes(lay.nodes, '设置')[0];
  runner.assert(Boolean(settingsTab && settingsTab.bounds), 'HarmonyOS Settings tab not found');
  hTap(settingsTab.bounds.cx, settingsTab.bounds.cy);
  await sleep(900);

  lay = hDump('h_settings_page');
  let syncEntry = findHarmonyNodes(lay.nodes, '云同步（WebDAV）')[0] || findHarmonyNodes(lay.nodes, '云同步')[0];
  for (let s = 0; s < 3 && !(syncEntry && syncEntry.bounds); s++) {
    hShell('uitest uiInput swipe 800 1200 800 500 400');
    await sleep(600);
    lay = hDump(`h_settings_scroll_${s}`);
    syncEntry = findHarmonyNodes(lay.nodes, '云同步（WebDAV）')[0] || findHarmonyNodes(lay.nodes, '云同步')[0];
  }
  runner.assert(Boolean(syncEntry && syncEntry.bounds), 'HarmonyOS Settings -> WebDAV Sync entry not found');
  hTap(syncEntry.bounds.cx, syncEntry.bounds.cy);
  await sleep(900);

  lay = hDump('h_sync_page');
  const firstInputs = lay.nodes.filter((n) => n.type === 'TextInput');
  const hasUrl = firstInputs.length > 0 && String(firstInputs[0].text || '').includes(`127.0.0.1:${port}`);
  if (!hasUrl) {
    let inputs = lay.nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    if (inputs.length < 4) {
      hShell('uitest uiInput swipe 800 1000 800 700 400');
      await sleep(500);
      lay = hDump('h_sync_page_scrolled');
      inputs = lay.nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    }
    runner.assert(inputs.length >= 3, 'Expected WebDAV TextInput fields on HarmonyOS');
    hTap(inputs[0].bounds.cx, inputs[0].bounds.cy);
    await sleep(600);
    let imeLay = hDump('h_sync_ime');
    for (const label of ['同意', '下一步', '完成', '确定', '跳过']) {
      if (findHarmonyNodes(imeLay.nodes, '测试连接').length > 0) break;
      const btn = findHarmonyNodes(imeLay.nodes, label, { type: 'Button', exact: true })[0]
        || findHarmonyNodes(imeLay.nodes, label, { exact: true })[0];
      if (btn && btn.bounds) {
        hTap(btn.bounds.cx, btn.bounds.cy);
        await sleep(500);
        imeLay = hDump(`h_sync_ime_${label}`);
      }
    }
    hShell('uitest uiInput keyEvent Back', { allowFailure: true });
    await sleep(400);
    lay = hDump('h_sync_ime_closed');
    inputs = lay.nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    if (inputs.length < 4) {
      hShell('uitest uiInput swipe 800 500 800 900 400');
      await sleep(500);
      lay = hDump('h_sync_ime_scrolled');
      inputs = lay.nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    }
    runner.assert(inputs.length >= 3, 'Expected >=3 WebDAV TextInput fields after dismissing IME prompt');
    hShell(`uitest uiInput inputText ${inputs[0].bounds.cx} ${inputs[0].bounds.cy} "${baseUrl}"`);
    await sleep(300);
    hShell('uitest uiInput keyEvent Back', { allowFailure: true });
    await sleep(300);
    inputs = hDump('h_sync_after_url').nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    if (inputs.length < 4) {
      hShell('uitest uiInput swipe 800 500 800 900 400');
      await sleep(400);
      inputs = hDump('h_sync_after_url_top').nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    }
    hShell(`uitest uiInput inputText ${inputs[1].bounds.cx} ${inputs[1].bounds.cy} "${user}"`);
    await sleep(300);
    hShell('uitest uiInput keyEvent Back', { allowFailure: true });
    await sleep(300);
    inputs = hDump('h_sync_after_user').nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    if (inputs.length < 4) {
      hShell('uitest uiInput swipe 800 500 800 900 400');
      await sleep(400);
      inputs = hDump('h_sync_after_user_top').nodes.filter((n) => n.type === 'TextInput' && n.bounds);
    }
    hShell(`uitest uiInput inputText ${inputs[2].bounds.cx} ${inputs[2].bounds.cy} "${pass}"`);
    await sleep(300);
    // Blur password TextInput (dismiss HarmonyOS 安全键盘 without navigating back)
    const hdr = findHarmonyNodes(lay.nodes, '服务器参数')[0] || findHarmonyNodes(lay.nodes, '云同步')[0];
    if (hdr && hdr.bounds) {
      hTap(hdr.bounds.cx, hdr.bounds.cy);
      await sleep(400);
    }
    lay = hDump('h_sync_filled');
    if (findHarmonyNodes(lay.nodes, '安全键盘').length > 0) {
      hShell('uitest uiInput keyEvent Back', { allowFailure: true });
      await sleep(400);
      lay = hDump('h_sync_filled_blur');
    }
  }
  const saveBtn = findHarmonyNodes(lay.nodes, '保存配置')[0];
  if (saveBtn && saveBtn.bounds) {
    hTap(saveBtn.bounds.cx, saveBtn.bounds.cy);
    await sleep(700);
  }
  let testBtn = findHarmonyNodes(hDump('h_sync_test').nodes, '测试连接')[0];
  if (!testBtn) {
    hShell('uitest uiInput swipe 800 900 800 300 400');
    await sleep(400);
    testBtn = findHarmonyNodes(hDump('h_sync_test_scrolled').nodes, '测试连接')[0];
  }
  runner.assert(Boolean(testBtn && testBtn.bounds), 'HarmonyOS "测试连接" button not found');
  hTap(testBtn.bounds.cx, testBtn.bounds.cy);
  await sleep(1800);
  let resLay = hDump('h_sync_res');
  for (let s = 0; s < 2 && findHarmonyNodes(resLay.nodes, '连接测试成功').length === 0; s++) {
    hShell('uitest uiInput swipe 800 400 800 1200 350');
    await sleep(500);
    resLay = hDump(`h_sync_res_top_${s}`);
  }
  runner.assert(findHarmonyNodes(resLay.nodes, '连接测试成功').length > 0, 'HarmonyOS WebDAV connection test did not succeed');

  const shelfTab = findHarmonyNodes(resLay.nodes, '书架')[0];
  runner.assert(Boolean(shelfTab && shelfTab.bounds), 'HarmonyOS Bookshelf tab not found');
  hTap(shelfTab.bounds.cx, shelfTab.bounds.cy);
  await sleep(900);
}

let server = null;
let exitOk = false;

try {
  server = await startTempWebDavServer({
    host: '127.0.0.1',
    port,
    username: user,
    password: pass,
    rootDir: webdavDataDir,
    logFile: webdavLogFile,
  });

  await runner.step('1. Setup adb reverse / hdc rport & verify target book fingerprint parity', async () => {
    execCmd(adb, aArgs(['reverse', `tcp:${port}`, `tcp:${port}`]));
    execCmd(hdc, hArgs(['rport', `tcp:${port}`, `tcp:${port}`]));

    const aBooks = execCmd(adb, aArgs(['shell', 'run-as', ANDROID_PKG, 'ls', '-la', 'files/books/', 'files/covers/']), { allowFailure: true }).stdout;
    const hBooks = hShell(`ls -la /data/app/el2/100/base/${HARMONY_BUNDLE}/haps/entry/files/books/ /data/app/el2/100/base/${HARMONY_BUNDLE}/haps/entry/files/covers/`, { allowFailure: true }).stdout;
    const aHashes = [...new Set([...aBooks.matchAll(/local_([0-9a-f]{64})\.(?:epub|jpg)/g)].map((m) => m[1]))];
    const hHashes = new Set([...hBooks.matchAll(/local_([0-9a-f]{64})\.(?:epub|jpg)/g)].map((m) => m[1]));
    runner.assert(aHashes.length > 0, `Could not find local_<sha256>.(epub|jpg) on Android:\n${aBooks}`);
    const matched = aHashes.filter((h) => hHashes.has(h));
    runner.assert(matched.length > 0, `No shared local_<sha256> hash between Android (${aHashes.join(',')}) and HarmonyOS:\n${hBooks}`);
    return `matched ${matched.length} shared book(s): ${matched.map((h) => h.slice(0, 12)).join(', ')}`;
  });

  await runner.step('2. Launch apps & verify PROPFIND 207 connectivity on both platforms', async () => {
    execCmd(adb, aArgs(['shell', 'am', 'force-stop', ANDROID_PKG]));
    hShell(`aa force-stop ${HARMONY_BUNDLE}`);
    await sleep(600);
    execCmd(adb, aArgs(['shell', 'am', 'start', '-n', ANDROID_ACT]));
    hShell(`aa start -a ${HARMONY_ABILITY} -b ${HARMONY_BUNDLE}`);
    await sleep(4500);

    await ensureAndroidConfigured(server.baseUrl);
    await ensureHarmonyConfigured(server.baseUrl);
    const propfinds = server.getEvents().filter((e) => e.method === 'PROPFIND' && e.status === 207);
    runner.assert(propfinds.length >= 2, `Expected >=2 PROPFIND 207 responses, got ${propfinds.length}`);
    return `PROPFIND 207 count=${propfinds.length}`;
  });

  await runner.step('3. Direction A: Android advances & uploads -> HarmonyOS prompts & jumps without overwrite', async () => {
    const aShelf = await aDump('dirA_a_shelf');
    const aCard = findAndroidNodes(aShelf, bookQuery)[0];
    runner.assert(Boolean(aCard), `Android bookshelf missing "${bookQuery}"`);
    aTap(aCard.bounds.cx, aCard.bounds.cy);
    await sleep(4500);

    // Jump to 序章 and turn 2 pages forward on Android
    aTapRatio(0.5, 0.5);
    await sleep(800);
    const aHud = await aDump('dirA_a_hud');
    const aTocBtn = findAndroidNodes(aHud, '目录', { exact: true }).slice(-1)[0];
    runner.assert(Boolean(aTocBtn), 'Android HUD "目录" button not found');
    aTap(aTocBtn.bounds.cx, aTocBtn.bounds.cy);
    await sleep(800);
    let aToc = await aDump('dirA_a_toc');
    const findCh6 = (list) =>
      findAndroidNodes(list, '序章').filter(
        (n) =>
          n.bounds.top > aScreen.height * 0.4 &&
          n.bounds.bottom < aScreen.height * 0.9 &&
          !n.label.includes('·'),
      );
    let ch6Hits = findCh6(aToc);
    for (let s = 0; s < 3 && ch6Hits.length === 0; s++) {
      execCmd(adb, aArgs(['shell', 'input', 'swipe', String(Math.round(aScreen.width * 0.5)), String(Math.round(aScreen.height * 0.65)), String(Math.round(aScreen.width * 0.5)), String(Math.round(aScreen.height * 0.86)), '300']));
      await sleep(500);
      aToc = await aDump(`dirA_a_toc_s${s}`);
      ch6Hits = findCh6(aToc);
    }
    const ch6 = ch6Hits[0];
    runner.assert(Boolean(ch6), 'Android TOC missing 序章');
    aTap(ch6.bounds.cx, ch6.bounds.cy);
    await sleep(1600);

    const putsBefore = server.getPutEvents().length;
    aTapRatio(0.9, 0.5);
    await sleep(800);
    aTapRatio(0.9, 0.5);
    await sleep(1500);

    // Exit Android to bookshelf (flushNow ensures PUT lands before HarmonyOS opens)
    aTapRatio(0.5, 0.5);
    await sleep(800);
    const aBack = findAndroidNodes(await aDump('dirA_a_back'), '返回')[0];
    aTap(aBack.bounds.cx, aBack.bounds.cy);
    await sleep(2500);

    const aPuts = server.getPutEvents().slice(putsBefore).filter((e) => e.json?.platform === 'ANDROID');
    runner.assert(aPuts.length > 0, 'Expected Android PUT upload to WebDAV');
    const latestAndroidPut = aPuts[aPuts.length - 1];
    runner.assert(Boolean(latestAndroidPut.json?.locator?.epubCfi), 'Android PUT missing epubCfi');

    // Open Dragon Raja on HarmonyOS and verify conflict banner + jump with ZERO overwrite PUT
    const hShelf = hDump('dirA_h_shelf');
    const hCard = findHarmonyNodes(hShelf.nodes, bookQuery)[0];
    runner.assert(Boolean(hCard && hCard.bounds), `HarmonyOS bookshelf missing "${bookQuery}"`);
    const getsBefore = server.getGetEvents().length;
    const hPutsBefore = server.getPutEvents().length;
    hTap(hCard.bounds.cx, hCard.bounds.cy);
    await sleep(4500);

    runner.assert(server.getGetEvents().length > getsBefore, 'Expected HarmonyOS GET -> 200 on open');
    const hOverwritePuts = server.getPutEvents().slice(hPutsBefore).filter((e) => e.json?.platform === 'HARMONYOS');
    runner.assert(hOverwritePuts.length === 0, 'HarmonyOS overwrote cloud progress on open!');

    const hBannerLay = hDump('dirA_h_banner');
    const jumpBtn = findHarmonyNodes(hBannerLay.nodes, '跳转', { type: 'Button' })[0];
    runner.assert(Boolean(jumpBtn && jumpBtn.bounds), 'HarmonyOS conflict banner "跳转" not shown');
    hTap(jumpBtn.bounds.cx, jumpBtn.bounds.cy);
    await sleep(2500);
    const hAfterJump = hDump('dirA_h_after_jump');
    runner.assert(findHarmonyNodes(hAfterJump.nodes, '跳转', { type: 'Button' }).length === 0, 'HarmonyOS conflict banner did not dismiss after tapping 跳转');
    return `Android PUT updatedAt=${latestAndroidPut.json.updatedAt} ch=${latestAndroidPut.json.locator.chapterIndex} -> HarmonyOS jumped`;
  });

  await runner.step('4. Direction B: HarmonyOS advances & uploads -> Android reopens, prompts & jumps without overwrite', async () => {
    // Navigate HarmonyOS to 第一幕 卡塞尔之门 and turn 1 page forward
    hTapRatio({ width: 2210, height: 2400 }, 0.5, 0.5);
    await sleep(700);
    let hHud = hDump('dirB_h_hud');
    const hTocBtn = findHarmonyNodes(hHud.nodes, '目录', { exact: true }).find((n) => n.bounds) || null;
    runner.assert(Boolean(hTocBtn && hTocBtn.bounds), 'HarmonyOS HUD "目录" button not found');
    hTap(hTocBtn.bounds.cx, hTocBtn.bounds.cy);
    await sleep(800);
    const hToc = hDump('dirB_h_toc');
    const ch7 =
      findHarmonyNodes(hToc.nodes, '第一幕', { type: 'Text' }).find(
        (n) =>
          n.bounds &&
          n.bounds.top > hHud.screenSize.height * 0.35 &&
          n.bounds.bottom < hHud.screenSize.height * 0.9 &&
          !n.text.includes('目录 (') &&
          !n.text.includes('·') &&
          !n.text.includes('已读'),
      ) || findHarmonyNodes(hToc.nodes, '第一幕').slice(-1)[0];
    runner.assert(Boolean(ch7 && ch7.bounds), 'HarmonyOS TOC missing 第一幕');
    hTap(ch7.bounds.cx, ch7.bounds.cy);
    await sleep(1800);

    const putsBefore = server.getPutEvents().length;
    hTapRatio(hHud.screenSize, 0.9, 0.5);
    await sleep(3500);

    const hPuts = server.getPutEvents().slice(putsBefore).filter((e) => e.json?.platform === 'HARMONYOS');
    runner.assert(hPuts.length > 0, 'Expected HarmonyOS PUT upload to WebDAV');
    const latestHarmonyPut = hPuts[hPuts.length - 1];
    runner.assert(latestHarmonyPut.json?.locator?.chapterIndex >= 7, 'Expected HarmonyOS PUT chapterIndex >= 7');

    // Reopen Dragon Raja on Android and verify GET -> 200, zero Android PUT overwrite, banner -> 跳转
    const aShelf = await aDump('dirB_a_shelf');
    const aCard = findAndroidNodes(aShelf, bookQuery)[0];
    runner.assert(Boolean(aCard), `Android bookshelf missing "${bookQuery}"`);
    const getsBefore = server.getGetEvents().length;
    const aPutsBefore = server.getPutEvents().length;
    aTap(aCard.bounds.cx, aCard.bounds.cy);
    await sleep(4500);

    runner.assert(server.getGetEvents().length > getsBefore, 'Expected Android GET -> 200 on reopen');
    const aOverwritePuts = server.getPutEvents().slice(aPutsBefore).filter((e) => e.json?.platform === 'ANDROID');
    runner.assert(aOverwritePuts.length === 0, 'Android overwrote cloud progress on reopen!');

    const aBanner = await aDump('dirB_a_banner');
    runner.assert(findAndroidNodes(aBanner, '检测到').length > 0, 'Android conflict banner missing');
    const jumpBtn = findAndroidNodes(aBanner, '跳转')[0];
    runner.assert(Boolean(jumpBtn), 'Android conflict banner "跳转" missing');
    aTap(jumpBtn.bounds.cx, jumpBtn.bounds.cy);
    await sleep(2500);

    // Confirm HUD shows 第一幕
    aTapRatio(0.5, 0.5);
    await sleep(800);
    const aAfterHud = await aDump('dirB_a_after_jump');
    runner.assert(findAndroidNodes(aAfterHud, '第一幕').length > 0, 'Android did not jump to 第一幕');
    return `HarmonyOS PUT updatedAt=${latestHarmonyPut.json.updatedAt} ch=${latestHarmonyPut.json.locator.chapterIndex} -> Android jumped`;
  });

  exitOk = runner.printSummary();
} catch (_err) {
  runner.printSummary();
  exitOk = false;
} finally {
  if (server) {
    await server.close();
  }
  fs.rmSync(webdavDataDir, { recursive: true, force: true });
  execCmd(adb, aArgs(['reverse', '--remove', `tcp:${port}`]), { allowFailure: true });
  execCmd(hdc, hArgs(['fport', 'rm', `tcp:${port}`, `tcp:${port}`]), { allowFailure: true });
  console.log('Cleaned up WebDAV server, temp storage, adb reverse, and hdc rport.');
}

process.exit(exitOk ? 0 : 1);
