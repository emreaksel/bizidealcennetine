package com.ea.atesi_ask

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioManager
import android.os.SystemClock
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.*

/** Only alarm controls may be displayed over the keyguard. */
class WakeActivity : Activity() {
    private var remaining: TextView? = null
    private val watch = object : Runnable {
        override fun run() {
            if (!WakeService.ringing) {
                finishAndRemoveTask()
                return
            }
            val end = WakeService.checkEndsAt
            if (end > 0) {
                val seconds = ((end - SystemClock.elapsedRealtime() + 999) / 1000).coerceAtLeast(0)
                remaining?.text = "Kalan süre $seconds saniye"
            }
            window.decorView.postDelayed(this, 350)
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if (!WakeService.ringing) {
            finishAndRemoveTask()
            return
        }
        setShowWhenLocked(true)
        volumeControlStream = AudioManager.STREAM_ALARM
        setTurnScreenOn(true)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val colors = createDeviceProtectedStorageContext().getSharedPreferences("wake_colors", MODE_PRIVATE)
        val pageColor = colors.getInt("background", Color.rgb(16, 23, 34))
        val card = colors.getInt("card", Color.rgb(43, 56, 76))
        val accent = colors.getInt("accent", Color.rgb(255, 205, 139))
        val ink = colors.getInt("text", Color.WHITE)
        val onAccent = if (Color.luminance(accent) > 0.179f) Color.BLACK else Color.WHITE
        fun dp(n: Int) = (n * resources.displayMetrics.density).toInt()
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(24), dp(30), dp(24), dp(30))
        }
        content.addView(TextView(this).apply {
            gravity = Gravity.CENTER
            text = if (WakeService.checking) "Kilit ekranı denemesi" else "Uyandırma Hizmeti"
            textSize = 21f
            setTextColor(ink)
        })
        content.addView(TextClock(this).apply {
            gravity = Gravity.CENTER
            format12Hour = "HH:mm"
            format24Hour = "HH:mm"
            textSize = 64f
            typeface = Typeface.create("sans-serif-light", Typeface.NORMAL)
            setTextColor(ink)
            setPadding(0, dp(12), 0, dp(34))
        })
        fun control(label: String, command: String, primary: Boolean) {
            val button = Button(this).apply {
                text = label
                isAllCaps = false
                textSize = 19f
                minHeight = dp(64)
                setTextColor(if (primary) onAccent else ink)
                setBackground(GradientDrawable().apply {
                    cornerRadius = dp(32).toFloat()
                    setColor(if (primary) accent else card)
                })
                setOnClickListener {
                    if (WakeService.ringing) {
                        if (command == "stop" && WakeService.checking && hasWindowFocus()) {
                            WakeAlarm(applicationContext).confirmLockedScreen()
                        }
                        startService(Intent(this@WakeActivity, WakeService::class.java).setAction(command))
                    }
                }
            }
            content.addView(button, LinearLayout.LayoutParams(
                minOf(dp(330), resources.displayMetrics.widthPixels - dp(48)), LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(14) })
        }
        if (!WakeService.checking) control("5 dakika ertele", "snooze", false)
        control("Eyvallah", "stop", true)
        if (WakeService.checking) {
            remaining = TextView(this).apply {
                gravity = Gravity.CENTER
                textSize = 19f
                setTextColor(ink)
                setPadding(0, dp(16), 0, dp(8))
            }
            content.addView(remaining)
            content.addView(TextView(this).apply {
                gravity = Gravity.CENTER
                textSize = 17f
                setTextColor(ink)
                text = "Alarm sesini telefonun yan ses tuşlarıyla ayarlayabilirsiniz."
            })
        }
        setContentView(ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(pageColor)
            addView(content)
        })
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            android.util.Log.i("WakePlayback", "alarm screen created")
        }
    }

    override fun onStart() {
        super.onStart()
        window.decorView.post(watch)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            val locked = getSystemService(android.app.KeyguardManager::class.java).isKeyguardLocked
            if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) {
                android.util.Log.i("WakePlayback", "controls focused locked=$locked")
            }
            if (locked && WakeService.checking) {
                startService(Intent(this, WakeService::class.java).setAction("controlsVisible"))
            }
        }
    }

    override fun onStop() {
        window.decorView.removeCallbacks(watch)
        super.onStop()
    }
}
