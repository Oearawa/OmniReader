import { describe, it, expect } from '@ohos/hypium';
import {
  ReaderShortcutDispatcher,
  SHORTCUT_KEY_0,
  SHORTCUT_KEY_DPAD_LEFT,
  SHORTCUT_KEY_DPAD_RIGHT,
  SHORTCUT_KEY_ESCAPE,
  SHORTCUT_KEY_MINUS,
  SHORTCUT_KEY_PAGE_DOWN,
  SHORTCUT_KEY_PAGE_UP,
  SHORTCUT_KEY_PLUS,
  SHORTCUT_KEY_SPACE,
  SHORTCUT_KEY_T,
} from '../main/ets/workspace/ReaderShortcutDispatcher';

export default function readerShortcutDispatcherTest(): void {
  describe('ReaderShortcutDispatcherTest', () => {
    it('shortcutDispatcher_mapsUnified2in1KeyboardShortcuts', 0, () => {
      const dispatcher = new ReaderShortcutDispatcher();

      expect(dispatcher.resolve(SHORTCUT_KEY_DPAD_RIGHT, false)).assertEqual('NEXT_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_PAGE_DOWN, false)).assertEqual('NEXT_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_SPACE, false)).assertEqual('NEXT_PAGE');

      expect(dispatcher.resolve(SHORTCUT_KEY_DPAD_LEFT, false)).assertEqual('PREV_PAGE');
      expect(dispatcher.resolve(SHORTCUT_KEY_PAGE_UP, false)).assertEqual('PREV_PAGE');

      expect(dispatcher.resolve(SHORTCUT_KEY_PLUS, true)).assertEqual('ZOOM_OR_FONT_INCREASE');
      expect(dispatcher.resolve(SHORTCUT_KEY_MINUS, true)).assertEqual('ZOOM_OR_FONT_DECREASE');
      expect(dispatcher.resolve(SHORTCUT_KEY_0, true)).assertEqual('ZOOM_OR_FONT_RESET');

      expect(dispatcher.resolve(SHORTCUT_KEY_ESCAPE, false)).assertEqual('ESCAPE');
      expect(dispatcher.resolve(SHORTCUT_KEY_T, false)).assertEqual('TOGGLE_TTS');
      expect(dispatcher.resolve(SHORTCUT_KEY_T, true)).assertEqual('NONE');
    });
  });
}
