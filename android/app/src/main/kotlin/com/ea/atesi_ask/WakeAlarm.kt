package com.ea.atesi_ask

import android.app.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.io.File
import java.time.*
import java.util.UUID

class WakeAlarm(private val app: Context) {
    private val device = app.createDeviceProtectedStorageContext()
    private val prefs = device.getSharedPreferences("wake", Context.MODE_PRIVATE)
    private val manager = app.getSystemService(AlarmManager::class.java)
    private val preparation by lazy { WakePreparation(app) }
    private val notifications = app.getSystemService(NotificationManager::class.java)
    private val audio = app.getSystemService(AudioManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val id get() = prefs.getString("id", null)
    val volume get() = prefs.getInt("volume", 85)
    val file get() = File(device.filesDir, "alarm-$id.mp3")
    private val catalog get() = File(app.filesDir, "wake-catalog.json")
    fun randomUrl(): String? = runCatching {
        val urls = JSONArray(catalog.readText())
        urls.getString((0 until urls.length()).random())
    }.getOrNull()

    private fun operation(kind: String) = PendingIntent.getBroadcast(app, 0,
        Intent(app, WakeReceiver::class.java).setAction(kind), PendingIntent.FLAG_IMMUTABLE)

    private fun schedule(kind: String, time: Long) {
        val show = PendingIntent.getActivity(app, 0, Intent(app, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE)
        manager.setAlarmClock(AlarmManager.AlarmClockInfo(time, show), operation(kind))
    }

    private fun next(hour: Int, minute: Int, days: List<Int>): Long {
        val now = ZonedDateTime.now()
        return (0L..7L).map {
            now.toLocalDate().plusDays(it).atTime(hour, minute).atZone(now.zone)
        }.first { it > now && (days.isEmpty() || it.dayOfWeek.value in days) }
            .toInstant().toEpochMilli()
    }

    private fun days() = prefs.getStringSet("days", emptySet())!!.map { it.toInt() }
    private fun allowed() = manager.canScheduleExactAlarms() && notifications.areNotificationsEnabled() &&
        notifications.getNotificationChannel("wake")?.importance != NotificationManager.IMPORTANCE_NONE

    private val xiaomi = Build.MANUFACTURER.equals("Xiaomi", true) ||
        Build.BRAND.lowercase() in setOf("redmi", "poco")

    // MIUI's Show on lock screen operation is independent of USE_FULL_SCREEN_INTENT.
    // Some Android builds do not expose the numeric overload. In that case require
    // a focused activity over the keyguard before playing the verification sound.
    private fun lockPermission(): Boolean? {
        if (!xiaomi) return null
        return runCatching {
            val ops = app.getSystemService(AppOpsManager::class.java)
            val method = AppOpsManager::class.java.getMethod("checkOpNoThrow",
                Integer.TYPE, Integer.TYPE, String::class.java)
            when (method.invoke(ops, 10020, app.applicationInfo.uid, app.packageName)) {
                AppOpsManager.MODE_ALLOWED -> true
                AppOpsManager.MODE_IGNORED, AppOpsManager.MODE_ERRORED -> false
                else -> null
            }
        }.getOrNull()
    }

    private fun screenAllowed(): Boolean {
        val channel = notifications.getNotificationChannel("wake") ?: return false
        return allowed() && lockPermission() != false &&
            channel.lockscreenVisibility != Notification.VISIBILITY_SECRET &&
            channel.importance >= NotificationManager.IMPORTANCE_HIGH &&
            (Build.VERSION.SDK_INT < 34 || notifications.canUseFullScreenIntent())
    }

    private fun canTest() = screenAllowed() && audio.getStreamVolume(AudioManager.STREAM_ALARM) > 0

    // Device-protected, per-install proof. Recheck after a system update or permission change.
    private val setup = device.getSharedPreferences("wake_setup", Context.MODE_PRIVATE)
    private fun resetProof() = setup.edit().remove("verifiedBuild").apply()

    private fun verified(): Boolean {
        if (!screenAllowed()) {
            if (setup.contains("verifiedBuild")) resetProof()
            return false
        }
        return setup.getString("verifiedBuild", null) == Build.FINGERPRINT
    }

    fun confirmLockedScreen() {
        if (WakeService.checking && screenAllowed() &&
            app.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
            setup.edit().putString("verifiedBuild", Build.FINGERPRINT).remove("checkFailure").apply()
        }
    }

    fun checkFailed(reason: String) {
        setup.edit().putString("checkFailure", reason).apply()
    }

    private fun canSave() = verified() && !WakeService.ringing &&
        audio.getStreamVolume(AudioManager.STREAM_ALARM) > 0

    private fun cancelExtra() {
        for (kind in listOf("test", "snooze")) {
            manager.cancel(operation(kind))
            preparation.cancel(kind)
        }
        prefs.edit().remove("test").remove("snooze").commit()
    }

    fun receive(kind: String) {
        if (kind.startsWith("prepare.")) {
            preparation.enqueue(kind.removePrefix("prepare."))
            return
        }
        if (kind == "verify") {
            val at = prefs.getLong(kind, 0)
            prefs.edit().remove(kind).commit()
            if (at > 0 && System.currentTimeMillis() - at in -1000L..30000L &&
                canTest() && !WakeService.ringing) {
                if (!app.getSystemService(KeyguardManager::class.java).isKeyguardLocked) {
                    checkFailed("unlocked")
                    return
                }
                app.startForegroundService(Intent(app, WakeService::class.java).setAction(kind))
            }
            return
        }
        if (id == null) return
        if (kind in WakePlan.kinds) {
            val at = prefs.getLong(kind, 0)
            if (at == 0L || at > System.currentTimeMillis() + 1000L) return
            prefs.edit().remove(kind).commit()
            if (kind == "test" && (!verified() || !canTest())) return
            app.startForegroundService(Intent(app, WakeService::class.java).setAction("ring")
                .putExtra("kind", kind).putExtra("at", at))
            if (kind != "wake") return
        }
        if (!manager.canScheduleExactAlarms()) return
        val now = System.currentTimeMillis()
        val previous = prefs.getLong("wake", 0)
        val weekdays = days()
        if (weekdays.isNotEmpty() || previous > now) {
            val at = next(prefs.getInt("hour", 0), prefs.getInt("minute", 0), weekdays)
            schedule("wake", at)
            prefs.edit().putLong("wake", at).commit()
            preparation.plan("wake", at)
        }
        for (key in listOf("snooze", "test")) {
            val at = prefs.getLong(key, 0)
            if (at > now) {
                schedule(key, at)
                preparation.plan(key, at)
            }
        }
    }

    fun delay(kind: String, seconds: Int) {
        check(id != null && allowed())
        val at = System.currentTimeMillis() + seconds * 1000L
        schedule(kind, at)
        prefs.edit().putLong(kind, at).commit()
        preparation.plan(kind, at, replace = true)
    }

    fun bind(activity: Activity, channel: MethodChannel) {
        // Re-arm future triggers removed by a force-stop, without shifting their times.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && id != null && manager.canScheduleExactAlarms()) {
            val now = System.currentTimeMillis()
            for (key in listOf("wake", "snooze", "test")) {
                val time = prefs.getLong(key, 0)
                if (time > now) runCatching {
                    schedule(key, time)
                    preparation.plan(key, time)
                }
            }
            if (prefs.getLong("wake", 0) <= now && days().isNotEmpty()) {
                runCatching { receive("restore") }
            }
        }
        channel.setMethodCallHandler { call, reply ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                reply.success(null)
                return@setMethodCallHandler
            }
            try {
                when (call.method) {
                    "theme" -> {
                        val edit = device.getSharedPreferences("wake_colors", Context.MODE_PRIVATE).edit()
                        for (key in listOf("background", "card", "text", "accent")) {
                            call.argument<Number>(key)?.let { edit.putInt(key, it.toInt()) }
                        }
                        edit.apply()
                        reply.success(null)
                    }
                    "preview" -> WakePreview.start(app, file, call.argument<String>("url"),
                        call.argument<Int>("volume")!!, reply)
                    "previewVolume" -> { WakePreview.volume(call.arguments as Int); reply.success(null) }
                    "stopPreview" -> { WakePreview.stop(); reply.success(null) }
                    "status" -> {
                        notifications.createNotificationChannel(NotificationChannel("wake",
                            "Uyandırma Hizmeti", NotificationManager.IMPORTANCE_HIGH).apply {
                            setSound(null, null)
                        })
                        val at = maxOf(prefs.getLong("wake", 0), 0L)
                        val snooze = prefs.getLong("snooze", 0)
                        val permission = when {
                            !notifications.areNotificationsEnabled() -> "notifications"
                            !manager.canScheduleExactAlarms() -> "exact"
                            !allowed() || notifications.getNotificationChannel("wake").lockscreenVisibility ==
                                Notification.VISIBILITY_SECRET -> "channel"
                            lockPermission() == false -> "appSettings"
                            audio.getStreamVolume(AudioManager.STREAM_ALARM) == 0 -> "volume"
                            else -> ""
                        }
                        reply.success(mapOf("permission" to permission, "title" to prefs.getString("title", null),
                            "alarmLevel" to audio.getStreamVolume(AudioManager.STREAM_ALARM),
                            "alarmMax" to audio.getStreamMaxVolume(AudioManager.STREAM_ALARM),
                            "hour" to prefs.getInt("hour", 7), "minute" to prefs.getInt("minute", 0),
                            "days" to days(), "volume" to volume, "ready" to (id != null && file.exists()),
                            "active" to (permission.isEmpty() && maxOf(at, snooze) > System.currentTimeMillis()),
                            "fullScreen" to (Build.VERSION.SDK_INT < 34 || notifications.canUseFullScreenIntent()),
                            "verified" to verified(), "nextAt" to at,
                            "checkFailure" to setup.getString("checkFailure", null),
                            "setupComplete" to setup.getBoolean("complete", false),
                            "checking" to (WakeService.checking || prefs.getLong("verify", 0) > System.currentTimeMillis()),
                            "xiaomi" to xiaomi,
                            "highPriority" to (notifications.getNotificationChannel("wake").importance >=
                                NotificationManager.IMPORTANCE_HIGH),
                            "testAt" to prefs.getLong("test", 0L),
                            "ringing" to WakeService.ringing))
                    }
                    "permission" -> {
                        val uri = Uri.parse("package:" + app.packageName)
                        when (call.arguments) {
                            "appSettings" -> {
                                resetProof()
                                val editor = Intent("miui.intent.action.APP_PERM_EDITOR")
                                    .setPackage("com.miui.securitycenter").putExtra("extra_pkgname", app.packageName)
                                try { activity.startActivity(editor) }
                                catch (_: ActivityNotFoundException) {
                                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
                                } catch (_: SecurityException) {
                                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
                                }
                            }
                            "fullScreen" -> if (Build.VERSION.SDK_INT >= 34) {
                                activity.startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, uri))
                            }
                            "exact" -> activity.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, uri))
                            "volume" -> activity.startActivity(Intent(Settings.ACTION_SOUND_SETTINGS))
                            "notifications" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                                !prefs.getBoolean("asked", false)) {
                                prefs.edit().putBoolean("asked", true).apply()
                                activity.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 770)
                            } else {
                                // Android 12/12L have app notification settings but no runtime permission.
                                val settings = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                                try { activity.startActivity(settings) }
                                catch (_: ActivityNotFoundException) {
                                    activity.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri))
                                }
                            }
                            else -> activity.startActivity(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                                .putExtra(Settings.EXTRA_CHANNEL_ID, "wake"))
                        }
                        reply.success(null)
                    }
                    "verify" -> {
                        if (!canTest() || WakeService.ringing || prefs.getLong("verify", 0) > System.currentTimeMillis()) {
                            reply.error("permission", "Deneme için önce telefon izinlerini ve alarm sesini kontrol edin.", null)
                            return@setMethodCallHandler
                        }
                        val now = System.currentTimeMillis()
                        val reserve = 10_000L + WakeService.SCREEN_WAIT_MS + WakeService.CHECK_MS
                        if (listOf("wake", "test", "snooze").any {
                            prefs.getLong(it, 0) - now in -1000L..reserve
                        }) {
                            reply.error("busy", "Yaklaşan alarmdan sonra tekrar deneyin.", null)
                            return@setMethodCallHandler
                        }
                        resetProof()
                        schedule("verify", now + 10000L)
                        setup.edit().remove("checkFailure").apply()
                        prefs.edit().putLong("verify", now + 10000L).commit()
                        reply.success(null)
                    }
                    "cancel" -> {
                        manager.cancel(operation("verify"))
                        manager.cancel(operation("wake"))
                        preparation.cancel("wake")
                        cancelExtra()
                        app.stopService(Intent(app, WakeService::class.java))
                        file.delete()
                        catalog.delete()
                        prefs.edit().clear().commit()
                        reply.success(null)
                    }
                    "test" -> {
                        if (!canSave() || prefs.getLong("verify", 0) > System.currentTimeMillis()) {
                            reply.error("permission", "Önce kilit ekranını doğrulayın.", null)
                            return@setMethodCallHandler
                        }
                        delay("test", 30)
                        reply.success(null)
                    }
                    "stop", "snooze" -> {
                        if (WakeService.ringing && call.method == "snooze") delay("snooze", 300)
                        app.stopService(Intent(app, WakeService::class.java))
                        reply.success(null)
                    }
                    "save" -> {
                        if (!canSave()) {
                            reply.error("locked", "Önce kilit ekranını doğrulayın.", null)
                            return@setMethodCallHandler
                        }
                        val bytes = call.argument<ByteArray>("bytes")
                        val token = if (bytes == null) checkNotNull(id) else UUID.randomUUID().toString()
                        val old = file
                        val target = File(device.filesDir, "alarm-$token.mp3")
                        val urls = call.argument<List<String>>("urls")!!
                        Thread {
                            try {
                                if (bytes != null) target.writeBytes(bytes)
                                val player = MediaPlayer()
                                try {
                                    player.setDataSource(target.path)
                                    player.prepare()
                                    check(player.duration > 0)
                                } finally { player.release() }
                                main.post {
                                    try {
                                        check(canSave())
                                        val hour = call.argument<Int>("hour")!!
                                        val minute = call.argument<Int>("minute")!!
                                        val days = call.argument<List<Int>>("days")!!
                                        val time = next(hour, minute, days)
                                        schedule("wake", time)
                                        setup.edit().putBoolean("complete", true).apply()
                                        if (urls.isNotEmpty()) runCatching { catalog.writeText(JSONArray(urls).toString()) }
                                        cancelExtra()
                                        prefs.edit().putLong("wake", time).putString("id", token)
                                            .putString("title", call.argument<String>("title"))
                                            .putInt("hour", hour).putInt("minute", minute)
                                            .putInt("volume", call.argument<Int>("volume")!!)
                                            .putStringSet("days", days.map { it.toString() }.toSet()).commit()
                                        preparation.plan("wake", time, replace = true)
                                        if (old != target) old.delete()
                                        reply.success(null)
                                    } catch (e: Exception) {
                                        if (old != target) target.delete()
                                        reply.error("schedule", "Alarm kurulamadı.", null)
                                    }
                                }
                            } catch (e: Exception) {
                                if (old != target) target.delete()
                                main.post { reply.error("audio", "Yedek parça doğrulanamadı.", null) }
                            }
                        }.start()
                    }
                    else -> reply.notImplemented()
                }
            } catch (e: Exception) { reply.error("wake", "Alarm işlemi tamamlanamadı.", null) }
        }
    }
}

class WakeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        val kind = intent.action ?: return
        if (kind in WakePlan.kinds || kind == "verify") {
            // AlarmManager releases its CPU lock as soon as onReceive returns.
            WakeHandoff.acquire(context)
        }
        WakeAlarm(context).receive(kind)
    }
}

internal object WakeHandoff {
    private var lock: PowerManager.WakeLock? = null

    fun acquire(context: Context) {
        val cpu = lock ?: context.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "atesi_ask:alarm_handoff")
            .apply { setReferenceCounted(false) }.also { lock = it }
        cpu.acquire(15_000L)
    }

    fun release() {
        lock?.let { if (it.isHeld) it.release() }
    }
}
