import { common } from '@kit.AbilityKit';
import { HarmonyMediaSessionAdapter } from './HarmonyTtsAdapters';
import { MediaSessionCommandCallbacks, TtsPlaybackStatus } from './TtsPlaybackEngine';

export type TtsMediaCommand = 'PLAY' | 'PAUSE' | 'STOP' | 'NEXT' | 'PREVIOUS' | 'HEADPHONE_DISCONNECTED';

export class TtsMediaCommandDispatcher {
  private readonly callbacks: MediaSessionCommandCallbacks;

  constructor(callbacks: MediaSessionCommandCallbacks) {
    this.callbacks = callbacks;
  }

  dispatch(command: TtsMediaCommand): void {
    if (command === 'PLAY') {
      this.callbacks.onPlay();
    } else if (command === 'PAUSE' || command === 'HEADPHONE_DISCONNECTED') {
      this.callbacks.onPause();
    } else if (command === 'STOP') {
      this.callbacks.onStop();
    } else if (command === 'NEXT') {
      this.callbacks.onNext();
    } else if (command === 'PREVIOUS') {
      this.callbacks.onPrevious();
    }
  }
}

class DispatchingMediaCallbacks implements MediaSessionCommandCallbacks {
  private readonly dispatcher: TtsMediaCommandDispatcher;

  constructor(dispatcher: TtsMediaCommandDispatcher) {
    this.dispatcher = dispatcher;
  }

  onPlay(): void {
    this.dispatcher.dispatch('PLAY');
  }

  onPause(): void {
    this.dispatcher.dispatch('PAUSE');
  }

  onStop(): void {
    this.dispatcher.dispatch('STOP');
  }

  onNext(): void {
    this.dispatcher.dispatch('NEXT');
  }

  onPrevious(): void {
    this.dispatcher.dispatch('PREVIOUS');
  }
}

export class TtsMediaSessionController {
  private readonly adapter: HarmonyMediaSessionAdapter;
  private readonly dispatcher: TtsMediaCommandDispatcher;

  constructor(context: common.UIAbilityContext | null, callbacks: MediaSessionCommandCallbacks) {
    this.adapter = new HarmonyMediaSessionAdapter(context);
    this.dispatcher = new TtsMediaCommandDispatcher(callbacks);
  }

  async start(bookTitle: string, chapterTitle: string, author: string): Promise<void> {
    try {
      const cb = new DispatchingMediaCallbacks(this.dispatcher);
      await this.adapter.startSession(bookTitle, chapterTitle, author, cb);
    } catch {
      // Degrade silently in emulator or restricted background mode
    }
  }

  async updateMetadata(bookTitle: string, chapterTitle: string, author: string): Promise<void> {
    try {
      await this.adapter.updateMetadata(bookTitle, chapterTitle, author);
    } catch {
      // Ignore
    }
  }

  async updatePlaybackState(status: TtsPlaybackStatus, speed: number): Promise<void> {
    try {
      await this.adapter.updatePlaybackState(status, speed);
    } catch {
      // Ignore
    }
  }

  async release(): Promise<void> {
    try {
      await this.adapter.stopSession();
    } catch {
      // Ignore
    }
  }
}
