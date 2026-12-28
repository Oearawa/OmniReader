import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import {
  PageSpreadSnapshot,
  RenderedImageBlock,
  TypographyConfig,
  decodeBase64ToBytes,
  resolvePagedColumnMetrics,
} from 'engine_reader';
import { WeReadIconName, WeReadLineIcon } from '../common/WeReadIcons';
import { BOTTOM_SAFE_AREA_VP_KEY, TOP_SAFE_AREA_VP_KEY } from '../common/WindowSystemBarHelper';
import { findExtractedFileCaseInsensitive } from './EpubPurifiedHelper';

interface CachedIllustrationEntry {
  pixelMap: image.PixelMap;
  byteSize: number;
}

/**
 * Bounded 12 MiB LRU scaled PixelMap cache for purified-mode EPUB inline illustrations.
 */
export class EpubIllustrationPixelMapCache {
  private static readonly MAX_BYTES: number = 12 * 1024 * 1024;
  private readonly extractedDirProvider: () => string;
  private readonly lruMap: Map<string, CachedIllustrationEntry> = new Map<string, CachedIllustrationEntry>();
  private readonly aspectRatios: Map<string, number> = new Map<string, number>();
  private readonly inFlightKeys: Set<string> = new Set<string>();
  private readonly failedKeys: Set<string> = new Set<string>();
  private currentBytes: number = 0;
  revision: number = 0;

  constructor(extractedDirProvider: () => string) {
    this.extractedDirProvider = extractedDirProvider;
  }

  getAspectRatio(relPath: string): number | null {
    return this.aspectRatios.get(relPath) ?? null;
  }

  isDecodeFailed(relPath: string, targetW: number, targetH: number): boolean {
    return this.failedKeys.has(this.makeKey(relPath, targetW, targetH));
  }

  private makeKey(relPath: string, w: number, h: number): string {
    const qW = Math.max(4, Math.round(w / 16)) * 16;
    const qH = Math.max(4, Math.round(h / 16)) * 16;
    return `${relPath}@${qW}x${qH}`;
  }

  getCachedPixelMap(relPath: string, targetW: number, targetH: number): image.PixelMap | null {
    const key = this.makeKey(relPath, targetW, targetH);
    const entry = this.lruMap.get(key);
    if (entry === undefined) {
      return null;
    }
    this.lruMap.delete(key);
    this.lruMap.set(key, entry);
    return entry.pixelMap;
  }

  tryMarkInFlight(relPath: string, targetW: number, targetH: number): boolean {
    const key = this.makeKey(relPath, targetW, targetH);
    if (this.inFlightKeys.has(key) || this.failedKeys.has(key)) {
      return false;
    }
    this.inFlightKeys.add(key);
    return true;
  }

  async decodeAndCache(relPath: string, targetW: number, targetH: number): Promise<boolean> {
    const key = this.makeKey(relPath, targetW, targetH);
    try {
      const lowerPath = relPath.toLowerCase();
      const isDataImage = lowerPath.startsWith('data:image/');
      let source: image.ImageSource | null = null;
      if (isDataImage) {
        const marker = ';base64,';
        const b64Idx = lowerPath.indexOf(marker);
        if (b64Idx < 0) {
          this.failedKeys.add(key);
          return false;
        }
        const rawBytes = decodeBase64ToBytes(relPath.slice(b64Idx + marker.length));
        if (rawBytes.length === 0) {
          this.failedKeys.add(key);
          return false;
        }
        const ab = rawBytes.buffer.slice(rawBytes.byteOffset, rawBytes.byteOffset + rawBytes.byteLength);
        source = image.createImageSource(ab);
      } else {
        const rootDir = this.extractedDirProvider();
        if (rootDir.length === 0) {
          this.failedKeys.add(key);
          return false;
        }
        const diskPath = findExtractedFileCaseInsensitive(rootDir, relPath);
        if (diskPath === null) {
          this.failedKeys.add(key);
          return false;
        }
        source = image.createImageSource(diskPath);
      }
      try {
        const info = await source.getImageInfo();
        const rawW = info.size.width;
        const rawH = info.size.height;
        if (rawW <= 0 || rawH <= 0) {
          this.failedKeys.add(key);
          return false;
        }
        this.aspectRatios.set(relPath, rawW / rawH);

        // targetW/targetH are layout vp values; scale up for high-DPI screens (capped at 1440x1920)
        const hiDpiScale = 3;
        const reqW = Math.max(128, Math.min(1440, Math.round(targetW * hiDpiScale)));
        const reqH = Math.max(128, Math.min(1920, Math.round(targetH * hiDpiScale)));
        const scale = Math.min(1.0, Math.min(reqW / rawW, reqH / rawH));
        const outW = Math.max(16, Math.round(rawW * scale));
        const outH = Math.max(16, Math.round(rawH * scale));
        const needsAlpha = lowerPath.endsWith('.png') ||
          lowerPath.endsWith('.webp') ||
          lowerPath.endsWith('.gif') ||
          lowerPath.startsWith('data:image/png') ||
          lowerPath.startsWith('data:image/webp') ||
          lowerPath.startsWith('data:image/gif');
        const pixelFormat = needsAlpha ? image.PixelMapFormat.RGBA_8888 : image.PixelMapFormat.RGB_565;
        const pixelMap = await source.createPixelMap({
          desiredSize: { width: outW, height: outH },
          desiredPixelFormat: pixelFormat,
        });
        const bytesPerPixel = needsAlpha ? 4 : 2;
        const byteSize = Math.max(1, outW * outH * bytesPerPixel);
        this.failedKeys.delete(key);
        this.putEntry(key, { pixelMap, byteSize });
        this.revision += 1;
        return true;
      } finally {
        source.release();
      }
    } catch {
      this.failedKeys.add(key);
      return false;
    } finally {
      this.inFlightKeys.delete(key);
    }
  }

  private putEntry(key: string, entry: CachedIllustrationEntry): void {
    const prev = this.lruMap.get(key);
    if (prev !== undefined) {
      this.currentBytes -= prev.byteSize;
      try {
        prev.pixelMap.release();
      } catch {
        // Ignore release error
      }
      this.lruMap.delete(key);
    }
    this.lruMap.set(key, entry);
    this.currentBytes += entry.byteSize;
    while (this.currentBytes > EpubIllustrationPixelMapCache.MAX_BYTES && this.lruMap.size > 1) {
      const oldestKey = this.lruMap.keys().next().value as string | undefined;
      if (oldestKey === undefined) {
        break;
      }
      const evicted = this.lruMap.get(oldestKey);
      this.lruMap.delete(oldestKey);
      if (evicted !== undefined) {
        this.currentBytes -= evicted.byteSize;
        try {
          evicted.pixelMap.release();
        } catch {
          // Ignore release error
        }
      }
    }
  }

  clear(): void {
    this.lruMap.forEach((entry: CachedIllustrationEntry) => {
      try {
        entry.pixelMap.release();
      } catch {
        // Ignore release error
      }
    });
    this.lruMap.clear();
    this.aspectRatios.clear();
    this.inFlightKeys.clear();
    this.failedKeys.clear();
    this.currentBytes = 0;
    this.revision = 0;
  }
}

export function hitTestImageBlockOnSpread(
  snapshot: PageSpreadSnapshot | null,
  typography: TypographyConfig,
  viewportWidth: number,
  tapX: number,
  tapY: number,
): RenderedImageBlock | null {
  if (snapshot === null || viewportWidth <= 0) {
    return null;
  }
  const metrics = resolvePagedColumnMetrics(viewportWidth, typography.columnCount, typography.paddingHorizontalVp);
  for (let colIdx = 0; colIdx < snapshot.pages.length; colIdx++) {
    const page = snapshot.pages[colIdx];
    const imgs = page.images ?? [];
    if (imgs.length === 0) {
      continue;
    }
    const originX =
      metrics.columnCount === 2 && colIdx === 1
        ? metrics.rightColX
        : metrics.leftColX;
    const originY = typography.paddingVerticalVp;
    for (let i = 0; i < imgs.length; i++) {
      const img = imgs[i];
      const left = originX + img.x;
      const top = originY + img.y;
      if (tapX >= left && tapX <= left + img.width && tapY >= top && tapY <= top + img.height) {
        return img;
      }
    }
  }
  return null;
}

@Component
export struct EpubIllustrationLightbox {
  @StorageProp(TOP_SAFE_AREA_VP_KEY) topSafeAreaVp: number = 0;
  @StorageProp(BOTTOM_SAFE_AREA_VP_KEY) bottomSafeAreaVp: number = 0;
  @Prop relPath: string = '';
  @Prop altText: string = '';
  @Prop extractedDir: string = '';
  onDismiss: () => void = () => {};

  @State previewPixelMap: image.PixelMap | null = null;
  @State loadFailed: boolean = false;
  @State zoomScale: number = 1.0;
  @State pinchBaseScale: number = 1.0;
  @State offsetX: number = 0;
  @State offsetY: number = 0;
  @State panBaseX: number = 0;
  @State panBaseY: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.loadHighResImage();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.previewPixelMap !== null) {
      try {
        this.previewPixelMap.release();
      } catch {
        // Ignore release error
      }
      this.previewPixelMap = null;
    }
  }

  private async loadHighResImage(): Promise<void> {
    this.loadFailed = false;
    if (this.relPath.length === 0) {
      this.loadFailed = true;
      return;
    }
    const lowerPath = this.relPath.toLowerCase();
    if (lowerPath.startsWith('data:image/')) {
      const marker = ';base64,';
      const idx = lowerPath.indexOf(marker);
      if (idx < 0) {
        this.loadFailed = true;
        return;
      }
      try {
        const bytes = decodeBase64ToBytes(this.relPath.slice(idx + marker.length));
        if (bytes.length === 0) {
          this.loadFailed = true;
          return;
        }
        const ab = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
        const source = image.createImageSource(ab);
        try {
          const info = await source.getImageInfo();
          const maxDim = 2048;
          const scale = Math.min(1.0, maxDim / Math.max(1, Math.max(info.size.width, info.size.height)));
          const outW = Math.max(64, Math.round(info.size.width * scale));
          const outH = Math.max(64, Math.round(info.size.height * scale));
          const decoded = await source.createPixelMap({ desiredSize: { width: outW, height: outH } });
          if (this.disposed) {
            try { decoded.release(); } catch {}
            return;
          }
          this.previewPixelMap = decoded;
        } finally {
          source.release();
        }
      } catch {
        this.previewPixelMap = null;
        this.loadFailed = true;
      }
      return;
    }
    if (this.extractedDir.length === 0) {
      this.loadFailed = true;
      return;
    }
    const diskPath = findExtractedFileCaseInsensitive(this.extractedDir, this.relPath);
    if (diskPath === null) {
      this.loadFailed = true;
      return;
    }
    try {
      const fd = fileIo.openSync(diskPath, fileIo.OpenMode.READ_ONLY);
      try {
        const source = image.createImageSource(fd.fd);
        try {
          const info = await source.getImageInfo();
          const maxDim = 2048;
          const scale = Math.min(1.0, maxDim / Math.max(1, Math.max(info.size.width, info.size.height)));
          const outW = Math.max(64, Math.round(info.size.width * scale));
          const outH = Math.max(64, Math.round(info.size.height * scale));
          const decoded = await source.createPixelMap({
            desiredSize: { width: outW, height: outH },
          });
          if (this.disposed) {
            try {
              decoded.release();
            } catch {
              // Ignore release error on disposed lightbox
            }
            return;
          }
          this.previewPixelMap = decoded;
        } finally {
          source.release();
        }
      } finally {
        fileIo.closeSync(fd);
      }
    } catch {
      this.previewPixelMap = null;
      this.loadFailed = true;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.previewPixelMap !== null) {
        Image(this.previewPixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .scale({ x: this.zoomScale, y: this.zoomScale })
          .translate({ x: this.offsetX, y: this.offsetY })
      } else {
        Text(this.loadFailed ? (this.altText.length > 0 ? this.altText : '插图暂不支持或无法加载') : '正在加载高清插图…')
          .fontSize(14)
          .fontColor('#D1D5DB')
      }

      Column() {
        Row() {
          Text(this.altText.length > 0 ? this.altText : (this.relPath.split('/').pop() ?? '插图'))
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#E5E7EB')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .padding({ right: 12 })

          Row() {
            WeReadLineIcon({
              iconName: 'close',
              iconSize: 18,
              iconColor: '#FFFFFF',
              strokeWidthPx: 1.8,
            })
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor('#55FFFFFF')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.onDismiss();
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.topSafeAreaVp + 12, bottom: 12 })

        Blank()

        Text(`${Math.round(this.zoomScale * 100)}% · 双击缩放 · 轻触关闭`)
          .fontSize(11)
          .fontColor('#AAFFFFFF')
          .padding({ bottom: this.bottomSafeAreaVp + 18 })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#EE0D0E10')
    .gesture(
      GestureGroup(
        GestureMode.Parallel,
        GestureGroup(
          GestureMode.Exclusive,
          TapGesture({ count: 2 }).onAction(() => {
            if (this.zoomScale > 1.15) {
              this.zoomScale = 1.0;
              this.offsetX = 0;
              this.offsetY = 0;
            } else {
              this.zoomScale = 2.2;
            }
          }),
          TapGesture({ count: 1 }).onAction(() => {
            this.onDismiss();
          }),
        ),
        PinchGesture()
          .onActionStart(() => {
            this.pinchBaseScale = this.zoomScale;
          })
          .onActionUpdate((event: GestureEvent) => {
            const next = Math.max(1.0, Math.min(4.0, this.pinchBaseScale * event.scale));
            this.zoomScale = next;
            if (next <= 1.02) {
              this.offsetX = 0;
              this.offsetY = 0;
            }
          }),
        PanGesture()
          .onActionStart(() => {
            this.panBaseX = this.offsetX;
            this.panBaseY = this.offsetY;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.zoomScale > 1.02) {
              this.offsetX = Math.max(-360, Math.min(360, this.panBaseX + event.offsetX));
              this.offsetY = Math.max(-480, Math.min(480, this.panBaseY + event.offsetY));
            }
          }),
      ),
    )
  }
}
