import { common, wantAgent } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { TtsVoiceOption } from 'core_model';
import {
  MediaSessionAdapter,
  MediaSessionCommandCallbacks,
  TtsPlaybackStatus,
  TtsSpeechAdapter,
  TtsSpeechCallbacks,
} from './TtsPlaybackEngine';

/**
 * Native HarmonyOS `@kit.CoreSpeechKit` adapter for offline/background TTS synthesis.
 */
export class CoreSpeechTtsAdapter implements TtsSpeechAdapter {
  private engine: textToSpeech.TextToSpeechEngine | null = null;
  private callbacks: TtsSpeechCallbacks | null = null;
  private selectedPerson: number = 0;
  private selectedLanguage: string = 'zh-CN';
  private selectedOnline: number = 1;
  private engineSeq: number = 0;
  private pendingStopResolvers: Array<() => void> = [];

  setCallbacks(callbacks: TtsSpeechCallbacks): void {
    this.callbacks = callbacks;
    this.bindListener();
  }

  async init(): Promise<void> {
    if (this.engine !== null) {
      return;
    }
    this.engineSeq += 1;
    const extraParams: Record<string, Object> = {
      'style': 'interaction-broadcast',
      'locate': 'CN',
      'name': `OmniReaderTts_${this.engineSeq}`,
      'isBackStage': true,
    };
    const initParams: textToSpeech.CreateEngineParams = {
      language: this.selectedLanguage,
      person: this.selectedPerson,
      online: this.selectedOnline,
      extraParams,
    };
    this.engine = await textToSpeech.createEngine(initParams);
    this.bindListener();
  }

  private delayMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  async listVoices(): Promise<TtsVoiceOption[]> {
    try {
      if (this.engine === null) {
        await this.init();
      }
      if (this.engine === null) {
        return [];
      }
      const out: TtsVoiceOption[] = [];
      const seen = new Set<string>();
      const modes: number[] = [1, 0];
      for (let m = 0; m < modes.length; m++) {
        const onlineMode = modes[m];
        try {
          const query: textToSpeech.VoiceQuery = {
            requestId: `voices_${onlineMode}_${Date.now()}`,
            online: onlineMode,
          };
          const infos: Array<textToSpeech.VoiceInfo> = await this.engine.listVoices(query);
          for (let i = 0; i < infos.length; i++) {
            const info = infos[i];
            const voiceId = `${info.language}:${info.person}:${onlineMode}`;
            if (seen.has(voiceId)) {
              continue;
            }
            seen.add(voiceId);
            const genderLabel = info.gender === 'female' ? '女声' : (info.gender === 'male' ? '男声' : '音色');
            const langLabel = info.language.startsWith('zh') ? '中文' : (info.language.startsWith('en') ? '英文' : info.language);
            const rawDesc = info.description !== undefined ? info.description.trim() : '';
            const desc = rawDesc.length > 0
              ? rawDesc
              : `${langLabel} · ${genderLabel} #${info.person}`;
            out.push({
              voiceId,
              displayName: desc,
              locale: info.language,
              quality: 400,
              isNetworkRequired: onlineMode === 0,
            });
          }
        } catch (_modeErr) {
          // Ignore unsupported mode (e.g. online=0 on offline-only HarmonyOS devices)
        }
      }
      return out;
    } catch (_err) {
      return [];
    }
  }

  async setVoice(voiceId: string | null): Promise<boolean> {
    const prevLang = this.selectedLanguage;
    const prevPerson = this.selectedPerson;
    const prevOnline = this.selectedOnline;
    try {
      let nextLang = 'zh-CN';
      let nextPerson = 0;
      let nextOnline = 1;
      if (voiceId !== null && voiceId.trim().length > 0) {
        const parts = voiceId.trim().split(':');
        if (parts.length >= 2) {
          nextLang = parts[0].length > 0 ? parts[0] : 'zh-CN';
          const parsedPerson = Number.parseInt(parts[1], 10);
          if (!Number.isNaN(parsedPerson) && parsedPerson >= 0) {
            nextPerson = parsedPerson;
          }
        }
        if (parts.length >= 3) {
          const parsedOnline = Number.parseInt(parts[2], 10);
          if (parsedOnline === 0 || parsedOnline === 1) {
            nextOnline = parsedOnline;
          }
        }
      }
      const changed = nextLang !== this.selectedLanguage ||
        nextPerson !== this.selectedPerson ||
        nextOnline !== this.selectedOnline;
      this.selectedLanguage = nextLang;
      this.selectedPerson = nextPerson;
      this.selectedOnline = nextOnline;
      if (changed && this.engine !== null) {
        await this.stop();
        await this.shutdown();
        await this.delayMs(60);
        await this.init();
      }
      return true;
    } catch (_err) {
      this.selectedLanguage = prevLang;
      this.selectedPerson = prevPerson;
      this.selectedOnline = prevOnline;
      if (this.engine === null) {
        try {
          await this.delayMs(60);
          await this.init();
        } catch (_fallbackErr) {
          this.selectedLanguage = 'zh-CN';
          this.selectedPerson = 0;
          this.selectedOnline = 1;
        }
      }
      return false;
    }
  }

  private flushStopResolvers(): void {
    const resolvers = this.pendingStopResolvers.splice(0, this.pendingStopResolvers.length);
    for (let i = 0; i < resolvers.length; i++) {
      resolvers[i]();
    }
  }

  async speak(text: string, requestId: string, speed: number, pitch: number): Promise<void> {
    if (this.engine === null) {
      await this.init();
    }
    if (this.engine === null) {
      return;
    }
    try {
      if (this.engine.isBusy()) {
        await this.stop();
      }
    } catch {
      // Ignore busy check error
    }
    if (this.engine === null) {
      return;
    }
    const extraParams: Record<string, Object> = {
      'speed': speed,
      'pitch': pitch,
      'volume': 1,
      'playType': 1,
    };
    const params: textToSpeech.SpeakParams = {
      requestId,
      extraParams,
    };
    this.engine.speak(text, params);
  }

  async stop(): Promise<void> {
    if (this.engine === null) {
      return;
    }
    let wasBusy = true;
    try {
      wasBusy = this.engine.isBusy();
    } catch {
      wasBusy = true;
    }
    if (!wasBusy) {
      try {
        this.engine.stop();
      } catch {
        // Ignore
      }
      return;
    }
    await new Promise<void>((resolve: () => void) => {
      let settled = false;
      const done = (): void => {
        if (!settled) {
          settled = true;
          clearTimeout(timerId);
          resolve();
        }
      };
      const timerId = setTimeout(done, 120);
      this.pendingStopResolvers.push(done);
      try {
        this.engine?.stop();
      } catch {
        done();
      }
    });
  }

  async shutdown(): Promise<void> {
    this.flushStopResolvers();
    if (this.engine !== null) {
      this.engine.shutdown();
      this.engine = null;
    }
  }

  private bindListener(): void {
    if (this.engine === null || this.callbacks === null) {
      return;
    }
    const cb = this.callbacks;
    const listener: textToSpeech.SpeakListener = {
      onStart: (requestId: string, _response: textToSpeech.StartResponse): void => {
        cb.onStart(requestId);
      },
      onComplete: (requestId: string, response: textToSpeech.CompleteResponse): void => {
        // CoreSpeechKit emits onComplete twice per utterance:
        // type === 0 means synthesis complete (audio still playing),
        // type === 1 means playback complete. Only advance on playback complete.
        if (response !== undefined && response !== null && response.type === 1) {
          cb.onComplete(requestId);
        }
      },
      onStop: (requestId: string, _response: textToSpeech.StopResponse): void => {
        this.flushStopResolvers();
        cb.onStop(requestId);
      },
      onError: (requestId: string, _errorCode: number, errorMessage: string): void => {
        this.flushStopResolvers();
        cb.onError(requestId, errorMessage);
      },
    };
    this.engine.setListener(listener);
  }
}

/**
 * Pure predicate checking whether a `DeviceChangeAction` represents a headset/Bluetooth
 * disconnection that should auto-pause read-aloud playback.
 * DeviceType values: WIRED_HEADSET=3, WIRED_HEADPHONES=4, BLUETOOTH_SCO=7, BLUETOOTH_A2DP=8, USB_HEADSET=22.
 */
export function isHeadsetDisconnectAction(changeType: number, deviceTypes: number[]): boolean {
  if (changeType !== 1) {
    return false;
  }
  for (let i = 0; i < deviceTypes.length; i++) {
    const dt = deviceTypes[i];
    if (dt === 3 || dt === 4 || dt === 7 || dt === 8 || dt === 22) {
      return true;
    }
  }
  return false;
}

/**
 * Pure predicate checking whether an `AudioSessionDeactivatedEvent` reason should pause TTS.
 * AudioSessionDeactivatedReason: DEACTIVATED_LOWER_PRIORITY=0, DEACTIVATED_TIMEOUT=1.
 */
export function shouldPauseOnAudioSessionDeactivated(reason: number): boolean {
  return reason === 0 || reason === 1;
}

/**
 * Native HarmonyOS `@kit.AVSessionKit` + `@kit.BackgroundTasksKit` + `@kit.AudioKit` adapter.
 * Registers an audio AVSession for media center controls, requests `AUDIO_PLAYBACK`
 * continuous background task keep-alive, and pauses TTS on audio focus loss or headset disconnect.
 */
export class HarmonyMediaSessionAdapter implements MediaSessionAdapter {
  private readonly context: common.UIAbilityContext | null;
  private session: avSession.AVSession | null = null;
  private bgRunning: boolean = false;
  private sessionGeneration: number = 0;
  private routingManager: audio.AudioRoutingManager | null = null;
  private sessionManager: audio.AudioSessionManager | null = null;
  private deviceChangeListener: ((action: audio.DeviceChangeAction) => void) | null = null;
  private sessionDeactivatedListener: ((event: audio.AudioSessionDeactivatedEvent) => void) | null = null;
  private audioSessionActivated: boolean = false;

  constructor(context: common.UIAbilityContext | null) {
    this.context = context;
  }

  async startSession(
    bookTitle: string,
    chapterTitle: string,
    author: string,
    callbacks: MediaSessionCommandCallbacks,
  ): Promise<void> {
    if (this.context === null) {
      return;
    }
    const gen = ++this.sessionGeneration;
    try {
      if (this.session === null) {
        const created = await avSession.createAVSession(this.context, 'OmniReaderTts', 'audio');
        if (gen !== this.sessionGeneration) {
          try {
            await created.destroy();
          } catch {
            // ignore
          }
          return;
        }
        this.session = created;
        this.session.on('play', () => {
          callbacks.onPlay();
        });
        this.session.on('pause', () => {
          callbacks.onPause();
        });
        this.session.on('stop', () => {
          callbacks.onStop();
        });
        this.session.on('playNext', () => {
          callbacks.onNext();
        });
        this.session.on('playPrevious', () => {
          callbacks.onPrevious();
        });
        await this.session.activate();
      }
      if (gen !== this.sessionGeneration) {
        return;
      }
      await this.updateMetadata(bookTitle, chapterTitle, author);
      if (gen !== this.sessionGeneration) {
        return;
      }
      await this.startBackgroundKeepAlive();
      if (gen !== this.sessionGeneration) {
        return;
      }
      this.registerAudioListeners(callbacks);
    } catch {
      // Gracefully degrade when AVSession or background task is unavailable in previewer
    }
  }

  async updateMetadata(bookTitle: string, chapterTitle: string, author: string): Promise<void> {
    if (this.session === null) {
      return;
    }
    try {
      const metadata: avSession.AVMetadata = {
        assetId: bookTitle,
        title: chapterTitle.length > 0 ? chapterTitle : bookTitle,
        artist: author,
        subtitle: bookTitle,
      };
      await this.session.setAVMetadata(metadata);
    } catch {
      // Ignore metadata update failure
    }
  }

  async updatePlaybackState(status: TtsPlaybackStatus, speed: number): Promise<void> {
    if (this.session === null) {
      return;
    }
    try {
      let avState = avSession.PlaybackState.PLAYBACK_STATE_STOP;
      if (status === 'PLAYING') {
        avState = avSession.PlaybackState.PLAYBACK_STATE_PLAY;
        if (this.sessionManager !== null && !this.audioSessionActivated) {
          const gen = this.sessionGeneration;
          const strategy: audio.AudioSessionStrategy = {
            concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_DEFAULT,
          };
          this.sessionManager.activateAudioSession(strategy).then(() => {
            if (gen === this.sessionGeneration) {
              this.audioSessionActivated = true;
            } else {
              this.sessionManager?.deactivateAudioSession().catch(() => {});
            }
          }).catch(() => {});
        }
      } else if (status === 'PAUSED') {
        avState = avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
      }
      const state: avSession.AVPlaybackState = {
        state: avState,
        speed,
      };
      await this.session.setAVPlaybackState(state);
    } catch {
      // Ignore playback state update failure
    }
  }

  async stopSession(): Promise<void> {
    this.sessionGeneration += 1;
    this.unregisterAudioListeners();
    await this.stopBackgroundKeepAlive();
    if (this.session !== null) {
      try {
        await this.session.destroy();
      } catch {
        // Ignore destroy failure
      }
      this.session = null;
    }
  }

  private registerAudioListeners(callbacks: MediaSessionCommandCallbacks): void {
    try {
      const audioManager = audio.getAudioManager();
      if (this.routingManager === null) {
        this.routingManager = audioManager.getRoutingManager();
      }
      if (this.routingManager !== null && this.deviceChangeListener === null) {
        const listener = (action: audio.DeviceChangeAction): void => {
          const types: number[] = [];
          const descriptors = action.deviceDescriptors;
          for (let i = 0; i < descriptors.length; i++) {
            types.push(descriptors[i].deviceType as number);
          }
          if (isHeadsetDisconnectAction(action.type as number, types)) {
            callbacks.onPause();
          }
        };
        this.deviceChangeListener = listener;
        this.routingManager.on('deviceChange', audio.DeviceFlag.OUTPUT_DEVICES_FLAG, listener);
      }

      if (this.sessionManager === null) {
        this.sessionManager = audioManager.getSessionManager();
      }
      if (this.sessionManager !== null) {
        if (this.sessionDeactivatedListener === null) {
          const deactivatedCb = (event: audio.AudioSessionDeactivatedEvent): void => {
            if (shouldPauseOnAudioSessionDeactivated(event.reason as number)) {
              this.audioSessionActivated = false;
              callbacks.onPause();
            }
          };
          this.sessionDeactivatedListener = deactivatedCb;
          this.sessionManager.on('audioSessionDeactivated', deactivatedCb);
        }
        if (!this.audioSessionActivated) {
          const gen = this.sessionGeneration;
          const strategy: audio.AudioSessionStrategy = {
            concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_DEFAULT,
          };
          this.sessionManager.activateAudioSession(strategy).then(() => {
            if (gen === this.sessionGeneration) {
              this.audioSessionActivated = true;
            } else {
              this.sessionManager?.deactivateAudioSession().catch(() => {});
            }
          }).catch(() => {});
        }
      }
    } catch {
      // Gracefully degrade in previewer or offline unit test VMs where AudioKit is absent
    }
  }

  private unregisterAudioListeners(): void {
    try {
      if (this.routingManager !== null && this.deviceChangeListener !== null) {
        this.routingManager.off('deviceChange', this.deviceChangeListener);
      }
    } catch {
      // Ignore
    }
    this.deviceChangeListener = null;

    try {
      if (this.sessionManager !== null && this.sessionDeactivatedListener !== null) {
        this.sessionManager.off('audioSessionDeactivated', this.sessionDeactivatedListener);
      }
      if (this.sessionManager !== null && this.audioSessionActivated) {
        this.sessionManager.deactivateAudioSession().catch(() => {});
      }
    } catch {
      // Ignore
    }
    this.sessionDeactivatedListener = null;
    this.audioSessionActivated = false;
  }

  private async startBackgroundKeepAlive(): Promise<void> {
    if (this.context === null || this.bgRunning) {
      return;
    }
    const gen = this.sessionGeneration;
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name,
          },
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      const agent = await wantAgent.getWantAgent(wantAgentInfo);
      if (gen !== this.sessionGeneration) {
        return;
      }
      await backgroundTaskManager.startBackgroundRunning(
        this.context,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent,
      );
      if (gen !== this.sessionGeneration) {
        await backgroundTaskManager.stopBackgroundRunning(this.context).catch(() => {});
        return;
      }
      this.bgRunning = true;
    } catch {
      // Ignore if running in emulator/previewer without background task daemon
    }
  }

  private async stopBackgroundKeepAlive(): Promise<void> {
    if (this.context === null || !this.bgRunning) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context);
    } catch {
      // Ignore
    }
    this.bgRunning = false;
  }
}
