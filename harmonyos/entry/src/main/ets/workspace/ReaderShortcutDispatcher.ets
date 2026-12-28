import { ReaderTapAction } from 'core_model';

// HarmonyOS @kit.InputKit KeyCode numeric values (verified against API 26 SDK)
export const SHORTCUT_KEY_VOLUME_UP: number = 16;
export const SHORTCUT_KEY_VOLUME_DOWN: number = 17;
export const SHORTCUT_KEY_DPAD_UP: number = 2012;
export const SHORTCUT_KEY_DPAD_DOWN: number = 2013;
export const SHORTCUT_KEY_DPAD_LEFT: number = 2014;
export const SHORTCUT_KEY_DPAD_RIGHT: number = 2015;
export const SHORTCUT_KEY_PAGE_UP: number = 2068;
export const SHORTCUT_KEY_PAGE_DOWN: number = 2069;
export const SHORTCUT_KEY_SPACE: number = 2050;
export const SHORTCUT_KEY_ESCAPE: number = 2070;
export const SHORTCUT_KEY_0: number = 2000;
export const SHORTCUT_KEY_T: number = 2036;
export const SHORTCUT_KEY_MINUS: number = 2054;
export const SHORTCUT_KEY_EQUALS: number = 2055;
export const SHORTCUT_KEY_PLUS: number = 2066;
export const SHORTCUT_KEY_NUMPAD_0: number = 2100;
export const SHORTCUT_KEY_NUMPAD_SUBTRACT: number = 2110;
export const SHORTCUT_KEY_NUMPAD_ADD: number = 2111;

export type ReaderShortcutAction =
  | 'NEXT_PAGE'
  | 'PREV_PAGE'
  | 'ZOOM_OR_FONT_INCREASE'
  | 'ZOOM_OR_FONT_DECREASE'
  | 'ZOOM_OR_FONT_RESET'
  | 'ESCAPE'
  | 'TOGGLE_TTS'
  | 'NONE';

export function resolveTapActionWithLeftNext(
  rawAction: ReaderTapAction,
  leftTapNextPage: boolean,
): ReaderTapAction {
  if (leftTapNextPage && rawAction === 'PREV_PAGE') {
    return 'NEXT_PAGE';
  }
  return rawAction;
}

/**
 * Unified 2in1 PC / external keyboard & volume-key shortcut dispatcher shared across
 * TxtReaderView, PdfReaderView, and EpubReaderView.
 */
export class ReaderShortcutDispatcher {
  resolve(
    keyCode: number,
    ctrlOrMetaPressed: boolean = false,
    volumeKeyTurn: boolean = false,
    volumeKeyInvert: boolean = false,
  ): ReaderShortcutAction {
    if (volumeKeyTurn) {
      if (keyCode === SHORTCUT_KEY_VOLUME_DOWN) {
        return volumeKeyInvert ? 'PREV_PAGE' : 'NEXT_PAGE';
      }
      if (keyCode === SHORTCUT_KEY_VOLUME_UP) {
        return volumeKeyInvert ? 'NEXT_PAGE' : 'PREV_PAGE';
      }
    }
    if (ctrlOrMetaPressed) {
      if (
        keyCode === SHORTCUT_KEY_PLUS ||
        keyCode === SHORTCUT_KEY_EQUALS ||
        keyCode === SHORTCUT_KEY_NUMPAD_ADD
      ) {
        return 'ZOOM_OR_FONT_INCREASE';
      }
      if (
        keyCode === SHORTCUT_KEY_MINUS ||
        keyCode === SHORTCUT_KEY_NUMPAD_SUBTRACT
      ) {
        return 'ZOOM_OR_FONT_DECREASE';
      }
      if (keyCode === SHORTCUT_KEY_0 || keyCode === SHORTCUT_KEY_NUMPAD_0) {
        return 'ZOOM_OR_FONT_RESET';
      }
    }

    if (
      keyCode === SHORTCUT_KEY_DPAD_RIGHT ||
      keyCode === SHORTCUT_KEY_DPAD_DOWN ||
      keyCode === SHORTCUT_KEY_PAGE_DOWN ||
      keyCode === SHORTCUT_KEY_SPACE
    ) {
      return 'NEXT_PAGE';
    }
    if (
      keyCode === SHORTCUT_KEY_DPAD_LEFT ||
      keyCode === SHORTCUT_KEY_DPAD_UP ||
      keyCode === SHORTCUT_KEY_PAGE_UP
    ) {
      return 'PREV_PAGE';
    }
    if (keyCode === SHORTCUT_KEY_ESCAPE) {
      return 'ESCAPE';
    }
    if (keyCode === SHORTCUT_KEY_T && !ctrlOrMetaPressed) {
      return 'TOGGLE_TTS';
    }
    return 'NONE';
  }
}
