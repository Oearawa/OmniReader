import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { KeyboardAvoidMode, display, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FALLBACK_DISPLAY_DENSITY, normalizeDisplayDensity, pxToVp } from 'core_model';
import {
  BREAKPOINT_STORAGE_KEY,
  BreakpointType,
  resolveBreakpoint,
} from '../common/BreakpointSystem';
import { FrameCoalescer } from '../common/FrameCoalescer';
import {
  APP_BACKGROUND_FLUSH_TS_KEY,
  BOTTOM_SAFE_AREA_VP_KEY,
  HUD_BOTTOM_SAFE_AREA_VP_KEY,
  HUD_TOP_SAFE_AREA_VP_KEY,
  LEFT_SAFE_AREA_VP_KEY,
  RIGHT_SAFE_AREA_VP_KEY,
  SYSTEM_COLOR_MODE_IS_DARK_KEY,
  TOP_SAFE_AREA_VP_KEY,
  WINDOW_HEIGHT_VP_KEY,
  WINDOW_WIDTH_VP_KEY,
  applySystemBarTheme,
  isImmersiveSystemBarsHidden,
  registerMainWindow,
  shouldUpdateCachedHudSafeArea,
} from '../common/WindowSystemBarHelper';
import {
  ActiveReadingSnapshot,
  CONTINUATION_ACTIVE_SNAPSHOT_KEY,
  CONTINUATION_PENDING_PAYLOAD_KEY,
  CONTINUATION_WANT_KEY,
  ContinuationCoordinator,
} from '../continuation/ContinuationCoordinator';
import {
  AUDIT_JUMP_SEQ_KEY,
  AUDIT_SCRUB_SEQ_KEY,
  OmniAuditBridge,
  isAppDebugBuild,
} from '../reader/OmniAuditBridge';
import { setVolumeKeyAppForeground } from '../reader/HarmonyVolumeKeyController';

const DOMAIN: number = 0x0000;
const TAG: string = 'OmniReaderEntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | null = null;
  private mainWindowStage: window.WindowStage | null = null;
  private readonly continuationCoordinator: ContinuationCoordinator = new ContinuationCoordinator();
  private readonly windowLayoutCoalescer: FrameCoalescer = new FrameCoalescer(16);
  private pendingWindowWidthPx: number = 0;
  private pendingWindowHeightPx: number = 0;
  private foldChangeListener: ((mode: display.FoldDisplayMode) => void) | null = null;

  private readDisplayDensity(): number {
    try {
      const currentDisplay: display.Display = display.getDefaultDisplaySync();
      return normalizeDisplayDensity(currentDisplay.densityPixels);
    } catch {
      hilog.warn(DOMAIN, TAG, 'Failed to read display density, defaulting to fallback');
    }
    return FALLBACK_DISPLAY_DENSITY;
  }

  private updateWindowGeometryFromPx(widthPx: number, heightPx: number): void {
    const density: number = this.readDisplayDensity();
    const widthVp: number = pxToVp(widthPx, density);
    const heightVp: number = pxToVp(heightPx, density);
    if (widthVp > 0) {
      const breakpoint: BreakpointType = resolveBreakpoint(widthVp);
      AppStorage.setOrCreate<BreakpointType>(BREAKPOINT_STORAGE_KEY, breakpoint);
      AppStorage.setOrCreate<number>(WINDOW_WIDTH_VP_KEY, widthVp);
    }
    if (heightVp > 0) {
      AppStorage.setOrCreate<number>(WINDOW_HEIGHT_VP_KEY, heightVp);
    }
  }

  private refreshSafeAreas(win: window.Window): void {
    const density: number = this.readDisplayDensity();
    try {
      const systemArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const cutoutArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const topVp: number = pxToVp(Math.max(systemArea.topRect.height, cutoutArea.topRect.height), density);
      const indicatorBottomPx: number = navArea.bottomRect.height > 0
        ? navArea.bottomRect.height
        : systemArea.bottomRect.height;
      const bottomVp: number = pxToVp(indicatorBottomPx, density);
      const leftVp: number = pxToVp(Math.max(cutoutArea.leftRect.width, systemArea.leftRect.width), density);
      const rightVp: number = pxToVp(Math.max(cutoutArea.rightRect.width, systemArea.rightRect.width), density);
      AppStorage.setOrCreate<number>(TOP_SAFE_AREA_VP_KEY, topVp);
      AppStorage.setOrCreate<number>(BOTTOM_SAFE_AREA_VP_KEY, bottomVp);
      const immersiveHidden: boolean = isImmersiveSystemBarsHidden();
      if (shouldUpdateCachedHudSafeArea(topVp, immersiveHidden)) {
        AppStorage.setOrCreate<number>(HUD_TOP_SAFE_AREA_VP_KEY, topVp);
      }
      if (shouldUpdateCachedHudSafeArea(bottomVp, immersiveHidden)) {
        AppStorage.setOrCreate<number>(HUD_BOTTOM_SAFE_AREA_VP_KEY, bottomVp);
      }
      AppStorage.setOrCreate<number>(LEFT_SAFE_AREA_VP_KEY, leftVp);
      AppStorage.setOrCreate<number>(RIGHT_SAFE_AREA_VP_KEY, rightVp);
    } catch {
      hilog.warn(DOMAIN, TAG, 'Failed to query window avoid areas');
    }
  }

  private handleIncomingContinuation(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    if (launchParam.launchReason !== AbilityConstant.LaunchReason.CONTINUATION) {
      return;
    }
    const params = want.parameters;
    if (params !== undefined && params !== null) {
      const raw = params[CONTINUATION_WANT_KEY];
      if (typeof raw === 'string' && raw.length > 0) {
        AppStorage.setOrCreate<string>(CONTINUATION_PENDING_PAYLOAD_KEY, raw);
        hilog.info(DOMAIN, TAG, 'Received continuation payload (len=%{public}d)', raw.length);
      }
    }
    this.context.restoreWindowStage(new LocalStorage());
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    AppStorage.setOrCreate<BreakpointType>(BREAKPOINT_STORAGE_KEY, 'sm');
    AppStorage.setOrCreate<number>(TOP_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(BOTTOM_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(HUD_TOP_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(HUD_BOTTOM_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(LEFT_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(RIGHT_SAFE_AREA_VP_KEY, 0);
    AppStorage.setOrCreate<number>(WINDOW_WIDTH_VP_KEY, 0);
    AppStorage.setOrCreate<number>(WINDOW_HEIGHT_VP_KEY, 0);
    AppStorage.setOrCreate<number>(APP_BACKGROUND_FLUSH_TS_KEY, 0);
    AppStorage.setOrCreate<boolean>(
      SYSTEM_COLOR_MODE_IS_DARK_KEY,
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK,
    );
    AppStorage.setOrCreate<string>(CONTINUATION_PENDING_PAYLOAD_KEY, '');
    AppStorage.setOrCreate<number>(AUDIT_JUMP_SEQ_KEY, 0);
    AppStorage.setOrCreate<number>(AUDIT_SCRUB_SEQ_KEY, 0);
    this.context.setMissionContinueState(AbilityConstant.ContinueState.INACTIVE).catch(() => {
      hilog.warn(DOMAIN, TAG, 'setMissionContinueState(INACTIVE) unavailable in current environment');
    });
    this.handleIncomingContinuation(want, launchParam);
    if (isAppDebugBuild()) {
      OmniAuditBridge.handleWantParameters(want.parameters, this.context.filesDir);
    }
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.handleIncomingContinuation(want, launchParam);
    if (isAppDebugBuild()) {
      OmniAuditBridge.handleWantParameters(want.parameters, this.context.filesDir);
    }
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    const snapshot = AppStorage.get<ActiveReadingSnapshot>(CONTINUATION_ACTIVE_SNAPSHOT_KEY) ?? null;
    const result = this.continuationCoordinator.writeToWantParam(snapshot, wantParam);
    hilog.info(DOMAIN, TAG, 'EntryAbility onContinue decision=%{public}d', result);
    return result;
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.mainWindowStage = windowStage;
    windowStage.on('windowStageEvent', (stageEvent: window.WindowStageEventType) => {
      if (
        stageEvent === window.WindowStageEventType.INACTIVE ||
        stageEvent === window.WindowStageEventType.HIDDEN
      ) {
        setVolumeKeyAppForeground(false);
        AppStorage.setOrCreate<number>(APP_BACKGROUND_FLUSH_TS_KEY, Date.now());
      } else if (stageEvent === window.WindowStageEventType.ACTIVE) {
        setVolumeKeyAppForeground(true);
      }
    });

    let contentLoaded: boolean = false;
    const loadIndexContent = (): void => {
      if (contentLoaded) {
        return;
      }
      contentLoaded = true;
      windowStage.loadContent('pages/Index', (loadErr) => {
        if (loadErr && loadErr.code !== 0) {
          hilog.error(DOMAIN, TAG, 'Failed to load pages/Index: %{public}d', loadErr.code);
          return;
        }
        if (this.mainWindow !== null) {
          try {
            this.mainWindow.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
          } catch {
            // Ignore on devices/windows that reject keyboard avoid mode changes
          }
        }
      });
    };

    const initialIsDark: boolean =
      this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;

    windowStage.getMainWindow((err, win: window.Window) => {
      if (err && err.code !== 0) {
        hilog.error(DOMAIN, TAG, 'Failed to get main window: %{public}d', err.code);
        loadIndexContent();
        return;
      }
      this.mainWindow = win;
      registerMainWindow(win);

      // Sync first-frame geometry & safe areas before page mount
      const rect = win.getWindowProperties().windowRect;
      this.updateWindowGeometryFromPx(rect.width, rect.height);
      this.refreshSafeAreas(win);

      const scheduleWindowLayoutSync = (widthPx?: number, heightPx?: number, resetPending?: boolean): void => {
        if (widthPx !== undefined && heightPx !== undefined && widthPx > 0 && heightPx > 0) {
          this.pendingWindowWidthPx = widthPx;
          this.pendingWindowHeightPx = heightPx;
        } else if (resetPending === true) {
          this.pendingWindowWidthPx = 0;
          this.pendingWindowHeightPx = 0;
        }
        this.windowLayoutCoalescer.schedule(() => {
          if (this.mainWindow === null) {
            return;
          }
          if (this.pendingWindowWidthPx > 0 && this.pendingWindowHeightPx > 0) {
            const wPx: number = this.pendingWindowWidthPx;
            const hPx: number = this.pendingWindowHeightPx;
            this.pendingWindowWidthPx = 0;
            this.pendingWindowHeightPx = 0;
            this.updateWindowGeometryFromPx(wPx, hPx);
          } else {
            const latestRect = this.mainWindow.getWindowProperties().windowRect;
            this.updateWindowGeometryFromPx(latestRect.width, latestRect.height);
          }
          this.refreshSafeAreas(this.mainWindow);
        });
      };

      win.on('windowSizeChange', (size: window.Size) => {
        scheduleWindowLayoutSync(size.width, size.height);
      });

      win.on('avoidAreaChange', (_data: window.AvoidAreaOptions) => {
        // Never overwrite a pending windowSizeChange with a safe-area-only callback;
        // always run the unified geometry + safe-area sync.
        scheduleWindowLayoutSync();
      });

      try {
        if (display.isFoldable()) {
          const foldListener = (_mode: display.FoldDisplayMode): void => {
            scheduleWindowLayoutSync(undefined, undefined, true);
          };
          this.foldChangeListener = foldListener;
          display.on('foldDisplayModeChange', foldListener);
        }
      } catch {
        // Ignore on non-foldable devices
      }

      // Configure immersive fullscreen & system bar theme BEFORE loadContent to eliminate first-frame bar flash
      win.setWindowLayoutFullScreen(true).then(() => {
        applySystemBarTheme(initialIsDark);
        this.refreshSafeAreas(win);
        loadIndexContent();
      }).catch(() => {
        applySystemBarTheme(initialIsDark);
        this.refreshSafeAreas(win);
        loadIndexContent();
      });
    });
  }

  onForeground(): void {
    setVolumeKeyAppForeground(true);
  }

  onBackground(): void {
    setVolumeKeyAppForeground(false);
    AppStorage.setOrCreate<number>(APP_BACKGROUND_FLUSH_TS_KEY, Date.now());
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    if (newConfig.colorMode !== undefined) {
      AppStorage.setOrCreate<boolean>(
        SYSTEM_COLOR_MODE_IS_DARK_KEY,
        newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK,
      );
    }
  }

  onWindowStageDestroy(): void {
    this.windowLayoutCoalescer.cancel();
    if (this.foldChangeListener !== null) {
      try {
        if (display.isFoldable()) {
          display.off('foldDisplayModeChange', this.foldChangeListener);
        }
      } catch {
        // Ignore
      }
      this.foldChangeListener = null;
    }
    if (this.mainWindowStage !== null) {
      try {
        this.mainWindowStage.off('windowStageEvent');
      } catch {
        // Ignore
      }
      this.mainWindowStage = null;
    }
    if (this.mainWindow !== null) {
      this.mainWindow.off('windowSizeChange');
      this.mainWindow.off('avoidAreaChange');
      this.mainWindow = null;
      registerMainWindow(null);
    }
  }
}
