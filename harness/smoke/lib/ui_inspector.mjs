import fs from 'node:fs';
import { execCmd } from './cli_tools.mjs';

export function parseAndroidUiXml(xmlContent) {
  const nodes = [];
  const nodeRegex = /<node\b([^>]+?)>/g;
  let match;
  while ((match = nodeRegex.exec(xmlContent)) !== null) {
    const attrs = match[1];
    const text = /\btext="([^"]*)"/.exec(attrs)?.[1] || '';
    const contentDesc = /\bcontent-desc="([^"]*)"/.exec(attrs)?.[1] || '';
    const cls = /\bclass="([^"]*)"/.exec(attrs)?.[1] || '';
    const clickable = /\bclickable="true"/.test(attrs);
    const boundsM = /\bbounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/.exec(attrs);
    if (!boundsM) continue;
    const left = Number(boundsM[1]);
    const top = Number(boundsM[2]);
    const right = Number(boundsM[3]);
    const bottom = Number(boundsM[4]);
    const label = text || contentDesc;
    nodes.push({
      text,
      contentDesc,
      label,
      cls,
      clickable,
      bounds: {
        left,
        top,
        right,
        bottom,
        width: Math.max(0, right - left),
        height: Math.max(0, bottom - top),
        cx: Math.round((left + right) / 2),
        cy: Math.round((top + bottom) / 2),
      },
    });
  }
  return nodes;
}

export function findAndroidNodes(nodes, query, { clickableOnly = false, exact = false } = {}) {
  return nodes.filter((n) => {
    if (clickableOnly && !n.clickable) return false;
    if (!n.label) return false;
    return exact ? n.label === query : n.label.includes(query);
  });
}

function parseBoundsString(boundsStr) {
  const m = /\[(\d+),(\d+)\]\[(\d+),(\d+)\]/.exec(boundsStr || '');
  if (!m) return null;
  const left = Number(m[1]);
  const top = Number(m[2]);
  const right = Number(m[3]);
  const bottom = Number(m[4]);
  return {
    left,
    top,
    right,
    bottom,
    width: Math.max(0, right - left),
    height: Math.max(0, bottom - top),
    cx: Math.round((left + right) / 2),
    cy: Math.round((top + bottom) / 2),
  };
}

export function parseHarmonyLayoutJson(jsonContent) {
  const root = typeof jsonContent === 'string' ? JSON.parse(jsonContent) : jsonContent;
  const nodes = [];
  function walk(node) {
    if (!node) return;
    const attrs = node.attributes || {};
    const bounds = parseBoundsString(attrs.bounds);
    nodes.push({
      text: attrs.text || '',
      accessibilityText: attrs.accessibilityText || '',
      description: attrs.description || '',
      type: attrs.type || '',
      id: attrs.id || '',
      bundleName: attrs.bundleName || '',
      clickable: attrs.clickable === 'true' || attrs.clickable === true,
      bounds,
    });
    if (Array.isArray(node.children)) {
      for (const child of node.children) {
        walk(child);
      }
    }
  }
  walk(root);
  return nodes;
}

export function getHarmonyScreenSize(nodes) {
  let maxW = 0;
  let maxH = 0;
  for (const n of nodes) {
    if (!n.bounds) continue;
    if (n.bounds.right > maxW) maxW = n.bounds.right;
    if (n.bounds.bottom > maxH) maxH = n.bounds.bottom;
  }
  return {
    width: maxW > 0 ? maxW : 2210,
    height: maxH > 0 ? maxH : 2400,
  };
}

export function findHarmonyNodes(nodes, query, { exact = false, type = null } = {}) {
  return nodes.filter((n) => {
    if (type && n.type !== type) return false;
    const candidates = [n.text, n.accessibilityText, n.description, n.id].filter(Boolean);
    if (candidates.length === 0) return false;
    return candidates.some((val) => (exact ? val === query : val.includes(query)));
  });
}

export function ratioPoint(screenSize, rx, ry) {
  return {
    x: Math.round(screenSize.width * rx),
    y: Math.round(screenSize.height * ry),
  };
}

/**
 * Samples RGB statistics within a normalized region [left..right, top..bottom] of an image file.
 * Uses PowerShell System.Drawing on Windows or Python3 PIL elsewhere.
 */
export function sampleImageRgb(imgPath, rectRatio = { left: 0.15, top: 0.2, right: 0.85, bottom: 0.8 }) {
  if (!fs.existsSync(imgPath)) {
    throw new Error(`Screenshot file does not exist: ${imgPath}`);
  }
  if (process.platform === 'win32') {
    const psScript = `
Add-Type -AssemblyName System.Drawing
$bmp = [System.Drawing.Bitmap]::FromFile('${imgPath.replace(/'/g, "''")}')
$w = $bmp.Width
$h = $bmp.Height
$x0 = [int]([Math]::Max(0, [Math]::Floor($w * ${rectRatio.left})))
$x1 = [int]([Math]::Min($w - 1, [Math]::Floor($w * ${rectRatio.right})))
$y0 = [int]([Math]::Max(0, [Math]::Floor($h * ${rectRatio.top})))
$y1 = [int]([Math]::Min($h - 1, [Math]::Floor($h * ${rectRatio.bottom})))
$stepX = [int][Math]::Max(1, [Math]::Floor(($x1 - $x0) / 36))
$stepY = [int][Math]::Max(1, [Math]::Floor(($y1 - $y0) / 36))
$minV = 255
$maxV = 0
$nonBlack = 0
$samples = 0
for ($y = $y0; $y -le $y1; $y += $stepY) {
  for ($x = $x0; $x -le $x1; $x += $stepX) {
    $c = $bmp.GetPixel($x, $y)
    $hi = [Math]::Max($c.R, [Math]::Max($c.G, $c.B))
    $lo = [Math]::Min($c.R, [Math]::Min($c.G, $c.B))
    if ($hi -gt $maxV) { $maxV = $hi }
    if ($lo -lt $minV) { $minV = $lo }
    if ($hi -gt 8) { $nonBlack++ }
    $samples++
  }
}
$mid = $bmp.GetPixel([int]($w / 2), [int]($h / 2))
$bmp.Dispose()
@{
  width = $w
  height = $h
  minRgb = $minV
  maxRgb = $maxV
  nonBlackSamples = $nonBlack
  totalSamples = $samples
  centerRgb = @($mid.R, $mid.G, $mid.B)
} | ConvertTo-Json -Compress
`;
    const res = execCmd('powershell', ['-NoProfile', '-Command', psScript]);
    return JSON.parse(res.stdout.trim());
  }

  const py = `
import json, sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w, h = im.size
x0, x1 = max(0, int(w * ${rectRatio.left})), min(w - 1, int(w * ${rectRatio.right}))
y0, y1 = max(0, int(h * ${rectRatio.top})), min(h - 1, int(h * ${rectRatio.bottom}))
sx, sy = max(1, (x1 - x0) // 36), max(1, (y1 - y0) // 36)
min_v, max_v, non_black, total = 255, 0, 0, 0
for y in range(y0, y1 + 1, sy):
  for x in range(x0, x1 + 1, sx):
    r, g, b = im.getpixel((x, y))
    hi, lo = max(r, g, b), min(r, g, b)
    max_v = max(max_v, hi)
    min_v = min(min_v, lo)
    if hi > 8: non_black += 1
    total += 1
mid = list(im.getpixel((w // 2, h // 2)))
print(json.dumps({"width": w, "height": h, "minRgb": min_v, "maxRgb": max_v, "nonBlackSamples": non_black, "totalSamples": total, "centerRgb": mid}))
`;
  const res = execCmd('python3', ['-c', py, imgPath]);
  return JSON.parse(res.stdout.trim());
}
