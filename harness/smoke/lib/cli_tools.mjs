import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export const REPO_ROOT = path.resolve(__dirname, '..', '..', '..');

export function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

export function parseCliArgs(argv = process.argv.slice(2)) {
  const args = {};
  for (let i = 0; i < argv.length; i++) {
    const token = argv[i];
    if (!token.startsWith('--')) continue;
    const eqIdx = token.indexOf('=');
    if (eqIdx > 2) {
      args[token.slice(2, eqIdx)] = token.slice(eqIdx + 1);
      continue;
    }
    const key = token.slice(2);
    const next = argv[i + 1];
    if (next !== undefined && !next.startsWith('--')) {
      args[key] = next;
      i++;
    } else {
      args[key] = true;
    }
  }
  return args;
}

export function execCmd(bin, args = [], opts = {}) {
  const res = spawnSync(bin, args, {
    encoding: 'utf8',
    windowsHide: true,
    maxBuffer: opts.maxBuffer || 16 * 1024 * 1024,
    timeout: opts.timeoutMs || 30_000,
    ...opts.spawnOptions,
  });
  const stdout = res.stdout || '';
  const stderr = res.stderr || '';
  if (res.error) {
    if (opts.allowFailure) {
      return { status: -1, stdout, stderr: `${stderr}\n${res.error.message}`.trim(), error: res.error };
    }
    throw new Error(`Command failed to spawn (${bin} ${args.join(' ')}): ${res.error.message}`);
  }
  if (res.status !== 0 && !opts.allowFailure) {
    throw new Error(
      `Command exited ${res.status}: ${bin} ${args.join(' ')}\nstdout: ${stdout.trim()}\nstderr: ${stderr.trim()}`,
    );
  }
  return { status: res.status ?? 0, stdout, stderr };
}

export function findAdbExecutable() {
  const isWin = process.platform === 'win32';
  const exeName = isWin ? 'adb.exe' : 'adb';
  const candidates = [
    process.env.ADB_PATH,
    process.env.ANDROID_HOME && path.join(process.env.ANDROID_HOME, 'platform-tools', exeName),
    process.env.ANDROID_SDK_ROOT && path.join(process.env.ANDROID_SDK_ROOT, 'platform-tools', exeName),
    isWin && process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'Android', 'Sdk', 'platform-tools', exeName),
    !isWin && process.env.HOME && path.join(process.env.HOME, 'Library', 'Android', 'sdk', 'platform-tools', exeName),
    !isWin && process.env.HOME && path.join(process.env.HOME, 'Android', 'Sdk', 'platform-tools', exeName),
  ].filter(Boolean);

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  return exeName;
}

export function findHdcExecutable() {
  const isWin = process.platform === 'win32';
  const exeName = isWin ? 'hdc.exe' : 'hdc';
  const candidates = [
    process.env.HDC_PATH,
    process.env.DEVECO_SDK_HOME && path.join(process.env.DEVECO_SDK_HOME, 'default', 'openharmony', 'toolchains', exeName),
    isWin && 'C:\\Program Files\\Huawei\\DevEco Studio\\sdk\\default\\openharmony\\toolchains\\hdc.exe',
    !isWin && '/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/toolchains/hdc',
  ].filter(Boolean);

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return candidate;
    }
  }
  return exeName;
}

function parseOnlineAdbDevices(stdout) {
  const lines = stdout.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  const devices = [];
  for (const line of lines) {
    if (line.startsWith('List of devices')) continue;
    const m = /^(\S+)\s+device(?:\s+(.*))?$/.exec(line);
    if (m) {
      devices.push({ serial: m[1], meta: m[2] || '' });
    }
  }
  return devices;
}

export async function resolveAndroidSerial(adb, explicitSerial = null) {
  execCmd(adb, ['start-server'], { allowFailure: true, timeoutMs: 10_000 });
  if (explicitSerial && explicitSerial.includes(':') && !explicitSerial.includes('._adb')) {
    execCmd(adb, ['connect', explicitSerial], { allowFailure: true, timeoutMs: 8_000 });
  }

  let online = [];
  for (let attempt = 0; attempt < 4; attempt++) {
    const res = execCmd(adb, ['devices', '-l']);
    online = parseOnlineAdbDevices(res.stdout);
    if (explicitSerial) {
      const hit = online.find((d) => d.serial === explicitSerial);
      if (hit) return hit.serial;
    } else if (online.length > 0) {
      const physical = online.filter((d) => !d.serial.startsWith('emulator-'));
      const pool = physical.length > 0 ? physical : online;
      if (pool.length === 1) {
        return pool[0].serial;
      }
      throw new Error(
        `Multiple online Android devices found (${pool.map((d) => d.serial).join(', ')}); pass --serial <id>.`,
      );
    }
    await sleep(1000);
  }

  if (explicitSerial) {
    throw new Error(`Requested Android device '${explicitSerial}' is not online in 'adb devices'.`);
  }
  throw new Error('No online Android device detected via adb devices (connect USB or Wireless Debugging).');
}

export function resolveHarmonyTarget(hdc, explicitTarget = null) {
  const res = execCmd(hdc, ['list', 'targets']);
  const targets = res.stdout
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter((l) => l.length > 0 && l !== '[Empty]');

  if (targets.length === 0) {
    throw new Error('No online HarmonyOS emulator/device detected via hdc list targets.');
  }
  if (explicitTarget) {
    if (!targets.includes(explicitTarget)) {
      throw new Error(`Requested HarmonyOS target '${explicitTarget}' not found in: ${targets.join(', ')}`);
    }
    return explicitTarget;
  }
  if (targets.length > 1) {
    throw new Error(`Multiple HarmonyOS targets found (${targets.join(', ')}); pass --target <id>.`);
  }
  return targets[0];
}

export function getAndroidScreenSize(adb, serial) {
  const disp = execCmd(adb, ['-s', serial, 'shell', 'dumpsys', 'window', 'displays']);
  if (disp.status === 0) {
    const baseLines = disp.stdout
      .split(/\r?\n/)
      .filter((l) => /base=\d+x\d+/.test(l) && /cur=\d+x\d+/.test(l));
    const targetLine = baseLines[baseLines.length - 1] || '';
    const cm = /cur=(\d+)x(\d+)/.exec(targetLine);
    if (cm) {
      return { width: Number(cm[1]), height: Number(cm[2]) };
    }
  }
  const wm = execCmd(adb, ['-s', serial, 'shell', 'wm', 'size']);
  const m = /(\d+)x(\d+)/.exec(wm.stdout);
  if (!m) {
    throw new Error(`Unable to parse Android display size: ${wm.stdout}`);
  }
  return { width: Number(m[1]), height: Number(m[2]) };
}
