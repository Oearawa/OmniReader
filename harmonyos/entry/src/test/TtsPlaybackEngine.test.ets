import { describe, it, expect } from '@ohos/hypium';
import {
  MediaSessionAdapter,
  MediaSessionCommandCallbacks,
  TtsChapterPayload,
  TtsChapterProvider,
  TtsPlaybackEngine,
  TtsPlaybackStatus,
  TtsSentenceSplitter,
  TtsSpeechAdapter,
  TtsSpeechCallbacks,
} from '../main/ets/tts/TtsPlaybackEngine';

class FakeTtsSpeechAdapter implements TtsSpeechAdapter {
  callbacks: TtsSpeechCallbacks | null = null;
  spokenTexts: string[] = [];
  lastRequestId: string = '';
  lastSpeed: number = 1.0;
  lastPitch: number = 1.0;
  stopCount: number = 0;
  shutdownCount: number = 0;

  async init(): Promise<void> {}

  setCallbacks(callbacks: TtsSpeechCallbacks): void {
    this.callbacks = callbacks;
  }

  async speak(text: string, requestId: string, speed: number, pitch: number): Promise<void> {
    this.spokenTexts.push(text);
    this.lastRequestId = requestId;
    this.lastSpeed = speed;
    this.lastPitch = pitch;
    if (this.callbacks !== null) {
      this.callbacks.onStart(requestId);
    }
  }

  async stop(): Promise<void> {
    this.stopCount++;
  }

  async shutdown(): Promise<void> {
    this.shutdownCount++;
  }

  simulateComplete(): void {
    if (this.callbacks !== null && this.lastRequestId.length > 0) {
      this.callbacks.onComplete(this.lastRequestId);
    }
  }
}

class FakeMediaSessionAdapter implements MediaSessionAdapter {
  callbacks: MediaSessionCommandCallbacks | null = null;
  sessionActive: boolean = false;
  lastStatus: TtsPlaybackStatus = 'IDLE';
  lastSpeed: number = 1.0;
  lastChapterTitle: string = '';

  async startSession(
    _bookTitle: string,
    chapterTitle: string,
    _author: string,
    callbacks: MediaSessionCommandCallbacks,
  ): Promise<void> {
    this.sessionActive = true;
    this.callbacks = callbacks;
    this.lastChapterTitle = chapterTitle;
  }

  async updateMetadata(_bookTitle: string, chapterTitle: string, _author: string): Promise<void> {
    this.lastChapterTitle = chapterTitle;
  }

  async updatePlaybackState(status: TtsPlaybackStatus, speed: number): Promise<void> {
    this.lastStatus = status;
    this.lastSpeed = speed;
  }

  async stopSession(): Promise<void> {
    this.sessionActive = false;
  }
}

class FakeChapterProvider implements TtsChapterProvider {
  private readonly chapters: TtsChapterPayload[];

  constructor(chapters: TtsChapterPayload[]) {
    this.chapters = chapters;
  }

  async loadChapter(chapterIndex: number): Promise<TtsChapterPayload | null> {
    if (chapterIndex < 0 || chapterIndex >= this.chapters.length) {
      return null;
    }
    return this.chapters[chapterIndex];
  }
}

export default function ttsPlaybackEngineTest(): void {
  describe('TtsPlaybackEngineTest', () => {
    it('sentenceSplitter_handlesPunctuationNewlinesAndLongChunks', 0, () => {
      const sample = '第一句结束了。第二句在这里！Hello world? \n第三行没有标点';
      const sentences = TtsSentenceSplitter.split(sample, 400);
      expect(sentences.length).assertEqual(4);
      expect(sentences[0].text).assertEqual('第一句结束了。');
      expect(sentences[0].startCharOffset).assertEqual(0);
      expect(sentences[1].text).assertEqual('第二句在这里！');
      expect(sentences[2].text).assertEqual('Hello world?');
      expect(sentences[3].text).assertEqual('第三行没有标点');

      // Ultra-long unpunctuated paragraph -> must split into <= 400 char chunks
      let huge = '';
      for (let i = 0; i < 950; i++) {
        huge += '字';
      }
      const chunks = TtsSentenceSplitter.split(huge, 400);
      expect(chunks.length).assertEqual(3);
      expect(chunks[0].text.length).assertEqual(400);
      expect(chunks[1].text.length).assertEqual(400);
      expect(chunks[2].text.length).assertEqual(150);
      expect(chunks[1].startCharOffset).assertEqual(400);
      expect(chunks[2].startCharOffset).assertEqual(800);
    });

    it('clampsSpeedPitch_preservesPauseResumeOffset_andAutoAdvancesChapters', 0, async () => {
      const speech = new FakeTtsSpeechAdapter();
      const media = new FakeMediaSessionAdapter();
      const engine = new TtsPlaybackEngine(speech, media);

      engine.setSpeed(3.5);
      expect(engine.getSnapshot().speed).assertEqual(2.0);
      engine.setSpeed(0.1);
      expect(engine.getSnapshot().speed).assertEqual(0.5);
      engine.setSpeed(1.25);

      engine.setPitch(5.0);
      expect(engine.getSnapshot().pitch).assertEqual(2.0);

      const provider = new FakeChapterProvider([
        { chapterIndex: 0, chapterTitle: '第一章', chapterText: '一章第一句。一章第二句。' },
        { chapterIndex: 1, chapterTitle: '第二章', chapterText: '二章第一句。' },
      ]);
      engine.setChapterProvider(provider);

      let syncedChapter = -1;
      let syncedOffset = -1;
      engine.setProgressSyncListener((chIdx: number, offset: number, _anchor: string) => {
        syncedChapter = chIdx;
        syncedOffset = offset;
      });

      await engine.startChapter('book:1', '测试书', '作者', 0, '第一章', '一章第一句。一章第二句。', 0);
      expect(engine.getSnapshot().status).assertEqual('PLAYING');
      expect(engine.getSnapshot().sentenceIndex).assertEqual(0);
      expect(speech.lastSpeed).assertEqual(1.25);
      expect(media.sessionActive).assertTrue();

      // Advance to sentence 1
      speech.simulateComplete();
      expect(engine.getSnapshot().sentenceIndex).assertEqual(1);
      expect(syncedChapter).assertEqual(0);
      expect(syncedOffset).assertEqual(6);

      // Pause & resume should stay on sentence 1 (offset 6)
      await engine.pause();
      expect(engine.getSnapshot().status).assertEqual('PAUSED');
      expect(engine.getSnapshot().sentenceIndex).assertEqual(1);

      await engine.resume();
      expect(engine.getSnapshot().status).assertEqual('PLAYING');
      expect(engine.getSnapshot().sentenceIndex).assertEqual(1);

      // Finish sentence 1 -> should auto-advance to Chapter 2!
      speech.simulateComplete();
      // Wait a microtask for async nextChapter()
      await Promise.resolve();
      await Promise.resolve();
      expect(engine.getSnapshot().chapterIndex).assertEqual(1);
      expect(engine.getSnapshot().chapterTitle).assertEqual('第二章');
      expect(media.lastChapterTitle).assertEqual('第二章');
    });

    it('avSessionExternalCallbacksDriveEngineState', 0, async () => {
      const speech = new FakeTtsSpeechAdapter();
      const media = new FakeMediaSessionAdapter();
      const engine = new TtsPlaybackEngine(speech, media);
      engine.setChapterProvider(new FakeChapterProvider([
        { chapterIndex: 0, chapterTitle: '第一章', chapterText: '测试第一章。' },
        { chapterIndex: 1, chapterTitle: '第二章', chapterText: '测试第二章。' },
      ]));

      await engine.startChapter('book:2', '听书测试', '作者', 0, '第一章', '测试第一章。', 0);
      expect(media.callbacks !== null).assertTrue();

      // Media center Pause -> engine PAUSED
      media.callbacks?.onPause();
      await Promise.resolve();
      expect(engine.getSnapshot().status).assertEqual('PAUSED');

      // Media center Play -> engine PLAYING
      media.callbacks?.onPlay();
      await Promise.resolve();
      expect(engine.getSnapshot().status).assertEqual('PLAYING');

      // Media center Next -> Chapter 2
      media.callbacks?.onNext();
      await Promise.resolve();
      await Promise.resolve();
      expect(engine.getSnapshot().chapterIndex).assertEqual(1);

      // Media center Stop -> IDLE & session stopped
      media.callbacks?.onStop();
      for (let i = 0; i < 6; i++) {
        await Promise.resolve();
      }
      expect(engine.getSnapshot().status).assertEqual('IDLE');
      expect(media.sessionActive).assertFalse();
    });
  });
}
