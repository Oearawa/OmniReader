package com.omnireader.feature.ui.tts

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.session.MediaSession
import android.os.IBinder

/**
 * Pure state model for foreground TTS playback notification and lifecycle tracking,
 * enabling deterministic offline unit testing without Android framework dependencies.
 */
data class TtsForegroundNotificationSpec(
    val isActive: Boolean,
    val bookTitle: String,
    val chapterTitle: String,
    val isPlaying: Boolean,
) {
    val contentTitle: String
        get() = bookTitle.trim().ifEmpty { "OmniReader 听书" }

    val contentText: String
        get() {
            val statusLabel = if (isPlaying) "正在朗读" else "已暂停"
            val ch = chapterTitle.trim()
            return if (ch.isEmpty()) statusLabel else "$statusLabel · $ch"
        }
}

/**
 * Coordinates starting, updating, and cleanly tearing down [TtsPlaybackForegroundService]
 * while isolating all Android 13+ notification/foreground-start exceptions.
 */
object TtsPlaybackServiceController {
    const val ACTION_START_OR_UPDATE = "com.omnireader.tts.action.START_OR_UPDATE"
    const val ACTION_TOGGLE_PLAY_PAUSE = "com.omnireader.tts.action.TOGGLE_PLAY_PAUSE"
    const val ACTION_STOP = "com.omnireader.tts.action.STOP"

    internal const val EXTRA_BOOK_TITLE = "extra_book_title"
    internal const val EXTRA_CHAPTER_TITLE = "extra_chapter_title"
    internal const val EXTRA_IS_PLAYING = "extra_is_playing"

    @Volatile
    var activeDispatcher: TtsMediaCommandDispatcher? = null

    @Volatile
    internal var activeMediaToken: MediaSession.Token? = null

    @Volatile
    var lastSpec: TtsForegroundNotificationSpec = TtsForegroundNotificationSpec(
        isActive = false,
        bookTitle = "",
        chapterTitle = "",
        isPlaying = false,
    )

    fun startOrUpdate(
        context: Context,
        bookTitle: String,
        chapterTitle: String,
        isPlaying: Boolean,
        mediaToken: MediaSession.Token?,
        dispatcher: TtsMediaCommandDispatcher,
    ) {
        activeDispatcher = dispatcher
        activeMediaToken = mediaToken
        lastSpec = TtsForegroundNotificationSpec(
            isActive = true,
            bookTitle = bookTitle,
            chapterTitle = chapterTitle,
            isPlaying = isPlaying,
        )
        val appCtx = context.applicationContext
        val intent = Intent(appCtx, TtsPlaybackForegroundService::class.java).apply {
            action = ACTION_START_OR_UPDATE
            putExtra(EXTRA_BOOK_TITLE, bookTitle)
            putExtra(EXTRA_CHAPTER_TITLE, chapterTitle)
            putExtra(EXTRA_IS_PLAYING, isPlaying)
        }
        runCatching {
            appCtx.startForegroundService(intent)
        }
    }

    fun stop(context: Context) {
        activeMediaToken = null
        activeDispatcher = null
        lastSpec = TtsForegroundNotificationSpec(
            isActive = false,
            bookTitle = "",
            chapterTitle = "",
            isPlaying = false,
        )
        val appCtx = context.applicationContext
        runCatching {
            appCtx.stopService(Intent(appCtx, TtsPlaybackForegroundService::class.java))
        }
    }

    fun handleServiceAction(action: String?) {
        when (action) {
            ACTION_TOGGLE_PLAY_PAUSE -> {
                val cmd = if (lastSpec.isPlaying) TtsMediaCommand.PAUSE else TtsMediaCommand.PLAY
                activeDispatcher?.dispatch(cmd)
            }
            ACTION_STOP -> {
                activeDispatcher?.dispatch(TtsMediaCommand.STOP)
            }
        }
    }
}

/**
 * Lightweight mediaPlayback foreground service keeping Android TTS alive when screen locks
 * or app enters background, with graceful fallback if notification permission is denied.
 */
class TtsPlaybackForegroundService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            TtsPlaybackServiceController.ACTION_STOP -> {
                TtsPlaybackServiceController.handleServiceAction(TtsPlaybackServiceController.ACTION_STOP)
                stopSelfCleanly()
                return START_NOT_STICKY
            }
            TtsPlaybackServiceController.ACTION_TOGGLE_PLAY_PAUSE -> {
                TtsPlaybackServiceController.handleServiceAction(TtsPlaybackServiceController.ACTION_TOGGLE_PLAY_PAUSE)
                val spec = TtsPlaybackServiceController.lastSpec
                postForegroundNotification(spec)
                return START_NOT_STICKY
            }
            else -> {
                val bookTitle = intent?.getStringExtra(TtsPlaybackServiceController.EXTRA_BOOK_TITLE)
                    ?: TtsPlaybackServiceController.lastSpec.bookTitle
                val chapterTitle = intent?.getStringExtra(TtsPlaybackServiceController.EXTRA_CHAPTER_TITLE)
                    ?: TtsPlaybackServiceController.lastSpec.chapterTitle
                val isPlaying = intent?.getBooleanExtra(
                    TtsPlaybackServiceController.EXTRA_IS_PLAYING,
                    TtsPlaybackServiceController.lastSpec.isPlaying,
                ) ?: TtsPlaybackServiceController.lastSpec.isPlaying
                val spec = TtsForegroundNotificationSpec(
                    isActive = true,
                    bookTitle = bookTitle,
                    chapterTitle = chapterTitle,
                    isPlaying = isPlaying,
                )
                postForegroundNotification(spec)
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        super.onDestroy()
    }

    private fun stopSelfCleanly() {
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        runCatching { stopSelf() }
    }

    private fun postForegroundNotification(spec: TtsForegroundNotificationSpec) {
        runCatching {
            ensureNotificationChannel()
            val toggleIntent = PendingIntent.getService(
                this,
                101,
                Intent(this, TtsPlaybackForegroundService::class.java).apply {
                    action = TtsPlaybackServiceController.ACTION_TOGGLE_PLAY_PAUSE
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val stopIntent = PendingIntent.getService(
                this,
                102,
                Intent(this, TtsPlaybackForegroundService::class.java).apply {
                    action = TtsPlaybackServiceController.ACTION_STOP
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val launchIntent = packageManager?.getLaunchIntentForPackage(packageName)?.let { launch ->
                PendingIntent.getActivity(
                    this,
                    100,
                    launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }

            val toggleLabel = if (spec.isPlaying) "暂停" else "播放"
            val builder = Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setContentTitle(spec.contentTitle)
                .setContentText(spec.contentText)
                .setOngoing(spec.isPlaying)
                .setOnlyAlertOnce(true)
                .addAction(
                    Notification.Action.Builder(null, toggleLabel, toggleIntent).build(),
                )
                .addAction(
                    Notification.Action.Builder(null, "停止", stopIntent).build(),
                )

            if (launchIntent != null) {
                builder.setContentIntent(launchIntent)
            }

            val token = TtsPlaybackServiceController.activeMediaToken
            val mediaStyle = Notification.MediaStyle()
                .setShowActionsInCompactView(0, 1)
            if (token != null) {
                mediaStyle.setMediaSession(token)
            }
            builder.setStyle(mediaStyle)

            startForeground(
                NOTIFICATION_ID,
                builder.build(),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        }
    }

    private fun ensureNotificationChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "朗读后台播放",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "听书朗读后台播放控制与保活通知"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val CHANNEL_ID = "omnireader_tts_playback"
        private const val NOTIFICATION_ID = 4201
    }
}
