package com.omnireader.feature.ui.tts

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import com.omnireader.core.model.TtsVoiceOption
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.Locale

/**
 * Android platform [TtsSpeechDriver] backed by [TextToSpeech] + [UtteranceProgressListener].
 * Handles missing TTS engines, missing voice data, chunk limits, and strict shutdown cleanup.
 */
class AndroidTtsDriver(
    context: Context,
) : TtsSpeechDriver {
    private val appContext: Context = context.applicationContext
    private val initMutex = Mutex()
    private var tts: TextToSpeech? = null
    private var pendingVoiceId: String? = null
    @Volatile
    private var callbacks: TtsSpeechCallbacks? = null
    @Volatile
    private var initGeneration: Long = 0L

    override fun setCallbacks(callbacks: TtsSpeechCallbacks) {
        this.callbacks = callbacks
    }

    override suspend fun init(): Result<Unit> = initMutex.withLock {
        if (tts != null) return Result.success(Unit)
        val gen = initGeneration
        withContext(Dispatchers.Main) {
            val initSignal = CompletableDeferred<Int>()
            var instance: TextToSpeech? = null
            try {
                instance = TextToSpeech(appContext) { status ->
                    if (!initSignal.isCompleted) {
                        initSignal.complete(status)
                    }
                }
            } catch (t: Throwable) {
                return@withContext Result.failure(
                    IllegalStateException("无法启动系统 TTS 服务：${t.message ?: "未知异常"}"),
                )
            }

            val enginesEmpty = runCatching { instance.engines.isNullOrEmpty() }.getOrDefault(false)
            if (enginesEmpty) {
                runCatching { instance.shutdown() }
                return@withContext Result.failure(
                    IllegalStateException("当前设备未安装或未启用可用的 TTS 语音引擎"),
                )
            }

            val status = withTimeoutOrNull(8_000L) { initSignal.await() }
            if (status != TextToSpeech.SUCCESS) {
                runCatching { instance.shutdown() }
                val reason = if (status == null) "初始化超时" else "错误码 $status"
                return@withContext Result.failure(
                    IllegalStateException("系统 TTS 引擎初始化失败（$reason）"),
                )
            }

            val langResult = selectLanguage(instance)
            if (langResult.isFailure) {
                runCatching { instance.shutdown() }
                return@withContext langResult
            }

            instance.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {
                    val id = utteranceId ?: return
                    callbacks?.onStart(id)
                }

                override fun onDone(utteranceId: String?) {
                    val id = utteranceId ?: return
                    callbacks?.onComplete(id)
                }

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    val id = utteranceId ?: return
                    callbacks?.onError(id, "TTS 语音播报失败")
                }

                override fun onError(utteranceId: String?, errorCode: Int) {
                    val id = utteranceId ?: return
                    callbacks?.onError(id, "TTS 语音播报失败（错误码 $errorCode）")
                }

                override fun onStop(utteranceId: String?, interrupted: Boolean) {
                    val id = utteranceId ?: return
                    callbacks?.onStop(id)
                }
            })

            if (gen != initGeneration) {
                runCatching { instance.setOnUtteranceProgressListener(null) }
                runCatching { instance.shutdown() }
                return@withContext Result.failure(IllegalStateException("TTS 初始化已取消"))
            }

            tts = instance
            pendingVoiceId?.let { vid ->
                applyVoiceOnMain(instance, vid)
            }
            Result.success(Unit)
        }
    }

    override suspend fun listVoices(): List<TtsVoiceOption> = withContext(Dispatchers.Main) {
        val engine = tts ?: return@withContext emptyList()
        val rawVoices: Set<Voice> = runCatching { engine.voices }.getOrNull() ?: return@withContext emptyList()
        val deviceLang = Locale.getDefault().language.lowercase(Locale.US)
        rawVoices
            .filter { voice ->
                !voice.name.isNullOrBlank() &&
                    !voice.features.orEmpty().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
            }
            .distinctBy { it.name }
            .sortedWith(
                compareByDescending<Voice> { v ->
                    val lang = normalizeTtsLangCode(v.locale)
                    when {
                        lang == "zh" -> 3
                        lang == deviceLang -> 2
                        lang == "en" -> 1
                        else -> 0
                    }
                }
                    .thenBy { it.isNetworkConnectionRequired }
                    .thenByDescending { it.quality }
                    .thenBy { it.name },
            )
            .map { v ->
                formatAndroidVoiceOption(v)
            }
    }

    override suspend fun setVoice(voiceId: String?): Boolean = withContext(Dispatchers.Main) {
        pendingVoiceId = voiceId?.trim()?.takeIf { it.isNotEmpty() }
        val engine = tts ?: return@withContext true
        runCatching { engine.stop() }
        applyVoiceOnMain(engine, pendingVoiceId)
    }

    private fun applyVoiceOnMain(engine: TextToSpeech, voiceId: String?): Boolean {
        if (voiceId.isNullOrBlank()) {
            selectLanguage(engine)
            return true
        }
        val matched = runCatching { engine.voices?.firstOrNull { it.name == voiceId } }.getOrNull()
        if (matched == null) {
            selectLanguage(engine)
            return false
        }
        val res = runCatching { engine.setVoice(matched) }.getOrDefault(TextToSpeech.ERROR)
        return if (res == TextToSpeech.SUCCESS) {
            true
        } else {
            // Some OEM engines require setting language before voice; retry once.
            matched.locale?.let { loc -> runCatching { engine.setLanguage(loc) } }
            val retry = runCatching { engine.setVoice(matched) }.getOrDefault(TextToSpeech.ERROR)
            if (retry == TextToSpeech.SUCCESS) {
                true
            } else {
                selectLanguage(engine)
                false
            }
        }
    }

    override suspend fun speak(text: String, requestId: String, speed: Double, pitch: Double): Result<Unit> =
        withContext(Dispatchers.Main) {
            val engine = tts ?: return@withContext Result.failure(
                IllegalStateException("TTS 语音引擎尚未初始化"),
            )
            val desiredVoice = pendingVoiceId
            if (!desiredVoice.isNullOrBlank()) {
                val curName = runCatching { engine.voice?.name }.getOrNull()
                if (curName != desiredVoice) {
                    applyVoiceOnMain(engine, desiredVoice)
                }
            }
            val maxLen = runCatching { TextToSpeech.getMaxSpeechInputLength() }
                .getOrDefault(TTS_DEFAULT_MAX_CHUNK_CHARS)
                .coerceAtLeast(16)
            val safeText = if (text.length > maxLen) text.substring(0, maxLen) else text
            engine.setSpeechRate(speed.toFloat())
            engine.setPitch(pitch.toFloat())
            val params = Bundle()
            if (!desiredVoice.isNullOrBlank()) {
                params.putString("voiceName", desiredVoice)
            }
            val code = engine.speak(safeText, TextToSpeech.QUEUE_FLUSH, params, requestId)
            if (code == TextToSpeech.ERROR) {
                Result.failure(IllegalStateException("系统 TTS 调度播报失败"))
            } else {
                Result.success(Unit)
            }
        }

    override suspend fun stop() {
        withContext(Dispatchers.Main) {
            runCatching { tts?.stop() }
        }
    }

    override suspend fun shutdown() {
        withContext(Dispatchers.Main) {
            shutdownImmediate()
        }
    }

    override fun shutdownImmediate() {
        initGeneration += 1L
        val current = tts
        tts = null
        callbacks = null
        if (current != null) {
            runCatching { current.setOnUtteranceProgressListener(null) }
            runCatching { current.stop() }
            runCatching { current.shutdown() }
        }
    }

    private fun selectLanguage(engine: TextToSpeech): Result<Unit> {
        val candidates = listOf(
            Locale.SIMPLIFIED_CHINESE,
            Locale.CHINESE,
            Locale.getDefault(),
        )
        for (locale in candidates) {
            val code = runCatching { engine.setLanguage(locale) }.getOrDefault(TextToSpeech.LANG_NOT_SUPPORTED)
            if (code >= TextToSpeech.LANG_AVAILABLE) {
                return Result.success(Unit)
            }
        }
        return Result.failure(
            IllegalStateException("系统未安装中文或默认语音数据包，请在系统 TTS 设置中下载语音包"),
        )
    }
}

internal fun normalizeTtsLangCode(locale: Locale?): String {
    val raw = locale?.language?.lowercase(Locale.US).orEmpty()
    return when (raw) {
        "zh", "chn", "zho", "cmn", "yue" -> "zh"
        "en", "eng", "usa", "gbr", "aus" -> "en"
        "ja", "jpn" -> "ja"
        "ko", "kor" -> "ko"
        else -> raw
    }
}

fun formatTtsVoiceDisplay(
    voiceName: String,
    localeTagRaw: String,
    localeDisplayRaw: String?,
): Pair<String, String> {
    val lowerTag = localeTagRaw.lowercase(Locale.US)
    val normalizedLocale = when {
        lowerTag == "chn" || lowerTag.startsWith("chn-") || lowerTag == "zho" || lowerTag == "cmn" -> "zh-CN"
        lowerTag == "usa" || lowerTag.startsWith("usa-") || lowerTag == "eng" -> "en-US"
        lowerTag == "gbr" -> "en-GB"
        lowerTag == "jpn" -> "ja-JP"
        lowerTag == "kor" -> "ko-KR"
        localeTagRaw.isBlank() -> "default"
        else -> localeTagRaw
    }
    val langLabel = when {
        normalizedLocale.startsWith("zh", ignoreCase = true) -> "中文"
        normalizedLocale.startsWith("en", ignoreCase = true) -> "英文"
        normalizedLocale.startsWith("ja", ignoreCase = true) -> "日文"
        normalizedLocale.startsWith("ko", ignoreCase = true) -> "韩文"
        !localeDisplayRaw.isNullOrBlank() && !localeDisplayRaw.contains("奇努克") -> localeDisplayRaw
        else -> normalizedLocale
    }
    val shortId = voiceName.substringAfterLast('#').substringAfterLast('-').trim().ifBlank { voiceName.trim() }
    val hasReadableCjk = shortId.any { it.code in 0x4E00..0x9FFF }
    val displayName = when {
        hasReadableCjk -> shortId
        shortId.equals(langLabel, ignoreCase = true) -> langLabel
        else -> "$langLabel · $shortId"
    }
    return displayName to normalizedLocale
}

private fun formatAndroidVoiceOption(v: Voice): TtsVoiceOption {
    val localeTagRaw = v.locale?.toLanguageTag().orEmpty()
    val localeDisplayRaw = v.locale?.getDisplayName(Locale.getDefault())?.takeIf { it.isNotBlank() }
    val (displayName, normalizedLocale) = formatTtsVoiceDisplay(
        voiceName = v.name,
        localeTagRaw = localeTagRaw,
        localeDisplayRaw = localeDisplayRaw,
    )
    return TtsVoiceOption(
        voiceId = v.name,
        displayName = displayName,
        locale = normalizedLocale,
        isNetworkRequired = v.isNetworkConnectionRequired,
        quality = v.quality,
    )
}

/**
 * Opens Android system TTS voice-pack download flow on demand, falling back to system TTS settings.
 */
fun launchAndroidTtsVoiceInstall(context: Context): Boolean {
    val installIntent = Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    if (runCatching { context.startActivity(installIntent) }.isSuccess) {
        return true
    }
    return launchAndroidTtsSettings(context)
}

/**
 * Opens Android system Text-to-Speech engine settings so users can switch preferred TTS engine.
 */
fun launchAndroidTtsSettings(context: Context): Boolean {
    val settingsIntent = Intent("com.android.settings.TTS_SETTINGS").apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    return runCatching { context.startActivity(settingsIntent) }.isSuccess
}

/**
 * Requests transient audio focus for read-aloud speech and auto-pauses when audio focus is lost.
 */
class AndroidAudioFocusController(
    context: Context,
) : TtsAudioFocusController {
    private val audioManager = context.applicationContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private var activeRequest: AudioFocusRequest? = null

    override fun requestFocus(onFocusLost: () -> Unit): Boolean {
        val manager = audioManager ?: return true
        abandonFocus()
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attrs)
            .setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener { change ->
                if (change == AudioManager.AUDIOFOCUS_LOSS ||
                    change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT ||
                    change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK
                ) {
                    onFocusLost()
                }
            }
            .build()
        val res = runCatching { manager.requestAudioFocus(req) }.getOrDefault(AudioManager.AUDIOFOCUS_REQUEST_FAILED)
        return if (res == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            activeRequest = req
            true
        } else {
            false
        }
    }

    override fun abandonFocus() {
        val manager = audioManager ?: return
        val req = activeRequest ?: return
        activeRequest = null
        runCatching { manager.abandonAudioFocusRequest(req) }
    }
}
