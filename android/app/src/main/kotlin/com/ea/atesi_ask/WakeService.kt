package com.ea.atesi_ask

import android.app.*
import android.content.Intent
import android.media.*
import android.os.*

class WakeService : Service() {
    companion object {
        var ringing = false
            private set
        var checking = false
            private set
        const val CHECK_MS = 60_000L
        const val SCREEN_WAIT_MS = 20_000L
        var checkEndsAt = 0L
            private set
        private const val STREAM_WAIT_MS = 2500L
    }
    private val startupLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "atesi_ask:wake_start")
    }
    private val handler = Handler(Looper.getMainLooper())
    private val alarm by lazy { WakeAlarm(this) }
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build()
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(attributes).build()
    private var backup: MediaPlayer? = null
    private var online: MediaPlayer? = null
    private var tone: MediaPlayer? = null
    private val gain get() = alarm.volume / 100f
    private val endCheck = Runnable {
        if (checking) {
            alarm.checkFailed(if (checkEndsAt == 0L) "hidden" else "timeout")
            stopSelf()
        }
    }

    private fun trace(event: String) {
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            android.util.Log.i("WakePlayback", event)
        }
    }

    override fun onBind(intent: Intent?) = null
    private fun action(label: String, command: String): Notification.Action {
        val pending = PendingIntent.getService(this, 0, Intent(this, WakeService::class.java)
            .setAction(command), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(null as android.graphics.drawable.Icon?, label, pending).build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "controlsVisible") {
            if (checking && ringing && checkEndsAt == 0L &&
                getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
                emergency()
                handler.removeCallbacks(endCheck)
                checkEndsAt = SystemClock.elapsedRealtime() + CHECK_MS
                handler.postDelayed(endCheck, CHECK_MS)
            } else if (!ringing) stopSelf()
            return START_NOT_STICKY
        }
        val probe = intent?.action == "verify"
        if (!probe && intent?.action != "ring") {
            if (ringing && intent?.action == "snooze" && runCatching { alarm.delay("snooze", 300) }.isFailure) {
                android.widget.Toast.makeText(this, "Alarm ertelenemedi. İzinleri kontrol edin.", android.widget.Toast.LENGTH_LONG).show()
                return START_NOT_STICKY
            }
            stopSelf()
            return START_NOT_STICKY
        }
        if (ringing && (!checking || probe)) return START_NOT_STICKY
        WakePreview.stop()
        if (checking) {
            handler.removeCallbacks(endCheck)
            tone?.release()
            tone = null
        }
        checking = probe
        checkEndsAt = 0L
        val controls = PendingIntent.getActivity(this, 771,
            Intent(this, WakeActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE)
        val locked = getSystemService(KeyguardManager::class.java).isKeyguardLocked
        val importance = getSystemService(NotificationManager::class.java)
            .getNotificationChannel("wake")?.importance
        trace("locked=$locked channelImportance=$importance")
        val notification = Notification.Builder(this, "wake")
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle(if (probe) "Kilit ekranı denemesi" else "Uyandırma Hizmeti")
            .setContentText(if (probe) "Kilidi açmadan Eyvallah düğmesine dokunun" else "Alarmı durdurmak veya ertelemek için dokunun")
            .setCategory(Notification.CATEGORY_ALARM).setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(true).setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(controls)
            .setFullScreenIntent(controls, true)
            .apply {
                if (!probe) {
                    addAction(action("Eyvallah", "stop"))
                    addAction(action("5 dk ertele", "snooze"))
                }
            }.build()
        ringing = true
        startForeground(771, notification)
        trace("ring")
        getSystemService(AudioManager::class.java).requestAudioFocus(focus)
        if (probe) {
            handler.postDelayed(endCheck, SCREEN_WAIT_MS)
            if (!locked) {
                alarm.checkFailed("unlocked")
                stopSelf()
            }
            return START_NOT_STICKY
        }
        // Keep the CPU awake until a player takes over, even on a locked device.
        startupLock.acquire(6000L)
        val url = alarm.randomUrl()
        if (url == null) playLocal() else playRemote(url)
        handler.postDelayed({ stopSelf() }, 30 * 60 * 1000L)
        return START_NOT_STICKY
    }

    private fun emergency() {
        if (tone != null || !ringing) return
        trace("emergency")
        tone = MediaPlayer.create(this, R.raw.wake_tone, attributes, 0)?.apply {
            setWakeMode(this@WakeService, PowerManager.PARTIAL_WAKE_LOCK)
            isLooping = true
            setVolume(gain, gain)
            start()
        }
    }

    private fun player() = MediaPlayer().apply {
        setAudioAttributes(attributes)
        setWakeMode(this@WakeService, PowerManager.PARTIAL_WAKE_LOCK)
        isLooping = true
        setVolume(gain, gain)
    }

    private fun playLocal() {
        if (backup != null || tone != null) return
        val local = player()
        backup = local
        fun fail() {
            if (backup !== local) return
            backup = null
            local.release()
            emergency()
        }
        try {
            local.setOnErrorListener { _, _, _ -> fail(); true }
            local.setOnPreparedListener {
                if (backup === local) {
                    local.start()
                    trace("backup started")
                }
            }
            local.setDataSource(alarm.file.path)
            local.prepareAsync()
            handler.postDelayed({ if (backup === local && !local.isPlaying) fail() }, 1500)
        } catch (e: Exception) { fail() }
    }

    private fun playRemote(url: String) {
        val remote = player()
        online = remote
        fun fail() {
            if (online !== remote) return
            online = null
            trace("stream unavailable")
            runCatching { remote.setVolume(0f, 0f) }
            playLocal()
            Thread { remote.release() }.start()
        }
        var started = false
        var position = 0
        val watch = object : Runnable {
            override fun run() {
                if (online !== remote) return
                val current = remote.currentPosition
                if (current == position && started) { fail(); return }
                if (current > 0 && !started) {
                    started = true
                    remote.setVolume(gain, gain)
                    trace("stream playing at ${current}ms")
                }
                position = current
                handler.postDelayed(this, if (started) 1500 else 100)
            }
        }
        try {
            remote.setVolume(0f, 0f)
            remote.setOnErrorListener { _, _, _ -> fail(); true }
            remote.setOnPreparedListener {
                if (online === remote) {
                    remote.start()
                    handler.postDelayed(watch, 100)
                }
            }
            remote.setDataSource(url)
            remote.prepareAsync()
            // Once the local track starts, late network callbacks must stay silent.
            handler.postDelayed({ if (!started) fail() }, STREAM_WAIT_MS)
            remote.setOnCompletionListener { fail() }
        } catch (e: Exception) { fail() }
    }

    override fun onDestroy() {
        trace("stopped")
        ringing = false
        checking = false
        checkEndsAt = 0L
        if (startupLock.isHeld) startupLock.release()
        handler.removeCallbacksAndMessages(null)
        val remote = online
        online = null
        remote?.setVolume(0f, 0f)
        if (remote != null) Thread { remote.release() }.start()
        backup?.release()
        backup = null
        tone?.release()
        tone = null
        getSystemService(AudioManager::class.java).abandonAudioFocusRequest(focus)
        super.onDestroy()
    }
}
