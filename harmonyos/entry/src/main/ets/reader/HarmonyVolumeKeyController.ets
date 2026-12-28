import { inputConsumer, KeyCode, KeyEvent } from '@kit.InputKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'HarmonyVolumeKeyCtrl';

export const VOLUME_KEY_CLICK_DEBOUNCE_MS: number = 160;

/**
 * Pure cross-platform parity guard determining whether hardware volume keys should be
 * intercepted for page turning instead of falling through to system volume adjustment.
 */
export function shouldInterceptVolumeKey(
  volumeKeyTurnEnabled: boolean,
  isTtsPlaying: boolean = false,
  hasBlockingOverlay: boolean = false,
  isAppForeground: boolean = true,
): boolean {
  return volumeKeyTurnEnabled && isAppForeground && !isTtsPlaying && !hasBlockingOverlay;
}

/**
 * Resolves page-turn direction from a hardware volume key press:
 * - Standard (`invertDirection = false`): Volume Down -> next (`true`), Volume Up -> prev (`false`)
 * - Inverted (`invertDirection = true`): Volume Up -> next (`true`), Volume Down -> prev (`false`)
 */
export function resolveVolumeKeyTurnForward(
  isVolumeDown: boolean,
  invertDirection: boolean = false,
): boolean {
  return invertDirection ? !isVolumeDown : isVolumeDown;
}

export class VolumeKeyDebounceGuard {
  private lastTurnTimestampMs: number = -1_000_000;

  shouldAccept(nowMs: number, minIntervalMs: number = VOLUME_KEY_CLICK_DEBOUNCE_MS): boolean {
    if (nowMs - this.lastTurnTimestampMs < minIntervalMs) {
      return false;
    }
    this.lastTurnTimestampMs = nowMs;
    return true;
  }

  reset(): void {
    this.lastTurnTimestampMs = -1_000_000;
  }
}

let globalAppForeground: boolean = true;
let globalTtsPlaying: boolean = false;
const activeControllers: Set<HarmonyVolumeKeyController> = new Set<HarmonyVolumeKeyController>();

export function setVolumeKeyAppForeground(isForeground: boolean): void {
  if (globalAppForeground === isForeground) {
    return;
  }
  globalAppForeground = isForeground;
  activeControllers.forEach((ctrl: HarmonyVolumeKeyController) => {
    ctrl.refreshSubscription();
  });
}

export function setVolumeKeyTtsPlaying(isPlaying: boolean): void {
  if (globalTtsPlaying === isPlaying) {
    return;
  }
  globalTtsPlaying = isPlaying;
  activeControllers.forEach((ctrl: HarmonyVolumeKeyController) => {
    ctrl.refreshSubscription();
  });
}

export function isVolumeKeyAppForeground(): boolean {
  return globalAppForeground;
}

export function isVolumeKeyTtsPlaying(): boolean {
  return globalTtsPlaying;
}

/**
 * Native HarmonyOS hardware volume-key interceptor built on `@kit.InputKit` `inputConsumer.on('keyPressed')`.
 * Dynamically subscribes only while an active reader is in the foreground with `volumeKeyTurn` enabled,
 * no modal/HUD overlay open, and TTS not actively playing — immediately releasing `off('keyPressed')`
 * otherwise so system volume adjustment works normally.
 */
export class HarmonyVolumeKeyController {
  private subscribed: boolean = false;
  private desiredActive: boolean = false;
  private invertDirection: boolean = false;
  private onTurnCallback: ((forward: boolean) => void) | null = null;
  private readonly debounceGuard: VolumeKeyDebounceGuard = new VolumeKeyDebounceGuard();

  private readonly volUpConfig: inputConsumer.KeyPressedConfig = {
    key: KeyCode.KEYCODE_VOLUME_UP,
    action: 1,
    isRepeat: false,
  };

  private readonly volDownConfig: inputConsumer.KeyPressedConfig = {
    key: KeyCode.KEYCODE_VOLUME_DOWN,
    action: 1,
    isRepeat: false,
  };

  private readonly handleVolumeUp = (_event: KeyEvent): void => {
    this.dispatchKey(false);
  };

  private readonly handleVolumeDown = (_event: KeyEvent): void => {
    this.dispatchKey(true);
  };

  private dispatchKey(isVolumeDown: boolean): void {
    if (!this.subscribed || !globalAppForeground || globalTtsPlaying) {
      return;
    }
    if (!this.debounceGuard.shouldAccept(Date.now())) {
      return;
    }
    const cb = this.onTurnCallback;
    if (cb !== null) {
      cb(resolveVolumeKeyTurnForward(isVolumeDown, this.invertDirection));
    }
  }

  syncState(
    volumeKeyTurnEnabled: boolean,
    invertDirection: boolean,
    isTtsPlaying: boolean,
    hasBlockingOverlay: boolean,
    onTurn: (forward: boolean) => void,
  ): void {
    activeControllers.add(this);
    this.invertDirection = invertDirection;
    this.onTurnCallback = onTurn;
    this.desiredActive = shouldInterceptVolumeKey(
      volumeKeyTurnEnabled,
      isTtsPlaying,
      hasBlockingOverlay,
      true,
    );
    this.applySubscription();
  }

  refreshSubscription(): void {
    this.applySubscription();
  }

  private applySubscription(): void {
    const shouldSub = this.desiredActive && globalAppForeground && !globalTtsPlaying;
    if (shouldSub && !this.subscribed) {
      this.subscribe();
    } else if (!shouldSub && this.subscribed) {
      this.unsubscribe();
    }
  }

  private subscribe(): void {
    if (this.subscribed) {
      return;
    }
    try {
      inputConsumer.on('keyPressed', this.volUpConfig, this.handleVolumeUp);
      inputConsumer.on('keyPressed', this.volDownConfig, this.handleVolumeDown);
      this.subscribed = true;
      this.debounceGuard.reset();
    } catch {
      hilog.warn(DOMAIN, TAG, 'inputConsumer.on(keyPressed) unavailable in current runtime');
      this.unsubscribe(true);
    }
  }

  private unsubscribe(force: boolean = false): void {
    if (!this.subscribed && !force) {
      return;
    }
    try {
      inputConsumer.off('keyPressed', this.handleVolumeUp);
    } catch {
      // Ignore cleanup errors when already unregistered
    }
    try {
      inputConsumer.off('keyPressed', this.handleVolumeDown);
    } catch {
      // Ignore cleanup errors when already unregistered
    }
    this.subscribed = false;
  }

  release(): void {
    this.desiredActive = false;
    this.onTurnCallback = null;
    this.unsubscribe();
    activeControllers.delete(this);
  }
}
