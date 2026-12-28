package com.omnireader.feature.ui.tts

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState

enum class TtsMediaCommand {
    PLAY,
    PAUSE,
    STOP,
    NEXT,
    PREVIOUS,
    HEADPHONE_DISCONNECTED,
}

/**
 * Pure, framework-free command dispatcher for lockscreen/headphone media controls
 * so all state transitions can be unit-tested offline.
 */
class TtsMediaCommandDispatcher(
    private val onPlay: () -> Unit,
    private val onPause: () -> Unit,
    private val onStop: () -> Unit,
    private val onNext: () -> Unit,
    private val onPrevious: () -> Unit,
) {
    fun dispatch(command: TtsMediaCommand) {
        when (command) {
            TtsMediaCommand.PLAY -> onPlay()
            TtsMediaCommand.PAUSE, TtsMediaCommand.HEADPHONE_DISCONNECTED -> onPause()
            TtsMediaCommand.STOP -> onStop()
            TtsMediaCommand.NEXT -> onNext()
            TtsMediaCommand.PREVIOUS -> onPrevious()
        }
    }
}

/**
 * Android [MediaSession] + [AudioManager.ACTION_AUDIO_BECOMING_NOISY] wrapper.
 * Degrades silently without crashing on emulators or restricted devices.
 */
class TtsMediaSessionController(
    context: Context,
    private val dispatcher: TtsMediaCommandDispatcher,
) {
    private val appContext = context.applicationContext
    private var mediaSession: MediaSession? = null
    private var noisyReceiverRegistered = false

    fun sessionToken(): MediaSession.Token? = mediaSession?.sessionToken

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                dispatcher.dispatch(TtsMediaCommand.HEADPHONE_DISCONNECTED)
            }
        }
    }

    fun start(bookTitle: String, chapterTitle: String, author: String) {
        runCatching {
            if (mediaSession == null) {
                val session = MediaSession(appContext, "OmniReaderTts")
                session.setCallback(object : MediaSession.Callback() {
                    override fun onPlay() = dispatcher.dispatch(TtsMediaCommand.PLAY)
                    override fun onPause() = dispatcher.dispatch(TtsMediaCommand.PAUSE)
                    override fun onStop() = dispatcher.dispatch(TtsMediaCommand.STOP)
                    override fun onSkipToNext() = dispatcher.dispatch(TtsMediaCommand.NEXT)
                    override fun onSkipToPrevious() = dispatcher.dispatch(TtsMediaCommand.PREVIOUS)
                })
                session.isActive = true
                mediaSession = session
            }
            updateMetadata(bookTitle, chapterTitle, author)
            if (!noisyReceiverRegistered) {
                appContext.registerReceiver(noisyReceiver, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
                noisyReceiverRegistered = true
            }
        }
    }

    fun updateMetadata(bookTitle: String, chapterTitle: String, author: String) {
        runCatching {
            val session = mediaSession ?: return
            val meta = MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, chapterTitle.ifBlank { bookTitle })
                .putString(MediaMetadata.METADATA_KEY_ALBUM, bookTitle)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, author.ifBlank { "OmniReader" })
                .build()
            session.setMetadata(meta)
        }
    }

    fun updatePlaybackState(status: TtsPlaybackStatus, speed: Double) {
        runCatching {
            val session = mediaSession ?: return
            val stateCode = when (status) {
                TtsPlaybackStatus.PLAYING -> PlaybackState.STATE_PLAYING
                TtsPlaybackStatus.PAUSED -> PlaybackState.STATE_PAUSED
                TtsPlaybackStatus.ERROR -> PlaybackState.STATE_ERROR
                TtsPlaybackStatus.IDLE -> PlaybackState.STATE_STOPPED
            }
            val actions = PlaybackState.ACTION_PLAY or
                PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or
                PlaybackState.ACTION_SKIP_TO_NEXT or
                PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                PlaybackState.ACTION_STOP
            val state = PlaybackState.Builder()
                .setActions(actions)
                .setState(stateCode, PlaybackState.PLAYBACK_POSITION_UNKNOWN, speed.toFloat())
                .build()
            session.setPlaybackState(state)
        }
    }

    fun release() {
        runCatching {
            if (noisyReceiverRegistered) {
                appContext.unregisterReceiver(noisyReceiver)
                noisyReceiverRegistered = false
            }
        }
        runCatching {
            mediaSession?.isActive = false
            mediaSession?.release()
            mediaSession = null
        }
    }
}
