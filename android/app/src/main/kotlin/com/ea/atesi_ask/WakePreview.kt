package com.ea.atesi_ask

import android.content.Context
import android.media.*
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Foreground-only sample. Never changes the device volume or the stored alarm. */
object WakePreview {
    private val main = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null
    private var audio: AudioManager? = null
    private var pending: MethodChannel.Result? = null
    private val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()

    fun stop(message: String? = null) {
        val previous = player ?: return
        player = null
        main.removeCallbacksAndMessages(null)
        runCatching { previous.setVolume(0f, 0f) }
        focus?.let { audio?.abandonAudioFocusRequest(it) }
        focus = null
        audio = null
        val reply = pending
        pending = null
        if (message == null) reply?.success(false) else reply?.error("preview", message, null)
        Thread { previous.release() }.start()
    }

    fun volume(level: Int) {
        val gain = level.coerceIn(20, 100) / 100f
        player?.setVolume(gain, gain)
    }

    fun start(context: Context, file: File, url: String?, level: Int, reply: MethodChannel.Result) {
        stop()
        val manager = context.getSystemService(AudioManager::class.java)
        if (WakeService.ringing || manager.getStreamVolume(AudioManager.STREAM_ALARM) == 0) {
            reply.error("preview", "Alarm çalarken veya alarm sesi kapalıyken dinleyemezsiniz.", null)
            return
        }
        val sample = MediaPlayer()
        player = sample
        pending = reply
        audio = manager
        val failure = "Parça çalınamadı. Bağlantınızı kontrol edip tekrar deneyin."
        try {
            sample.setAudioAttributes(attrs)
            sample.setOnErrorListener { _, _, _ ->
                if (player === sample) stop(failure)
                true
            }
            sample.setOnCompletionListener { if (player === sample) stop() }
            sample.setOnPreparedListener {
                if (player !== sample) return@setOnPreparedListener
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attrs)
                    .setOnAudioFocusChangeListener { change ->
                        if (change < 0 && player === sample) stop()
                    }.build()
                focus = request
                if (WakeService.ringing || manager.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                    stop("Ses şu anda başka bir uygulamada kullanılıyor.")
                    return@setOnPreparedListener
                }
                main.removeCallbacksAndMessages(null)
                sample.start()
                pending = null
                reply.success(true)
                main.postDelayed({ if (player === sample) stop() }, 10000L)
            }
            volume(level)
            if (url == null) sample.setDataSource(file.path)
            else {
                require(android.net.Uri.parse(url).scheme in setOf("http", "https"))
                sample.setDataSource(url)
            }
            sample.prepareAsync()
            main.postDelayed({ if (player === sample) stop(failure) }, 12000L)
        } catch (_: Exception) { stop(failure) }
    }
}
