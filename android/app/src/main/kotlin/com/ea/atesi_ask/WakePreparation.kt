package com.ea.atesi_ask

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.UserManager
import android.util.Log
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.Future

internal class WakePreparation(private val app: Context) {
    private val device = app.createDeviceProtectedStorageContext()
    private val prefs = device.getSharedPreferences("wake", Context.MODE_PRIVATE)
    private val manager = app.getSystemService(AlarmManager::class.java)
    private val jobs = app.getSystemService(JobScheduler::class.java)
    private val folder get() = File(device.cacheDir, "wake-music")
    fun file(plan: WakePlan) = File(folder, plan.name)
    fun current(plan: WakePlan) = prefs.getLong(plan.kind, 0) == plan.at &&
        plan.inWindow(System.currentTimeMillis())

    private fun trigger(kind: String) = PendingIntent.getBroadcast(app, 0,
        Intent(app, WakeReceiver::class.java).setAction("prepare.$kind"), PendingIntent.FLAG_IMMUTABLE)

    // Never let a scheduling/quota/storage failure invalidate the real alarm.
    fun plan(kind: String, time: Long, replace: Boolean = false) {
        val slot = WakePlan(kind, time)
        runCatching {
            if (replace) cancel(kind)
            if (file(slot).isFile) return
            if (slot.prepareAt > System.currentTimeMillis()) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, slot.prepareAt, trigger(kind))
            } else {
                enqueue(kind)
            }
        }.onFailure { Log.w("WakePrep", "Could not plan $kind: ${it.javaClass.simpleName}") }
    }

    fun enqueue(kind: String) {
        val target = prefs.getLong(kind, 0)
        if (target <= 0 || kind !in WakePlan.kinds) return
        val slot = WakePlan(kind, target)
        runCatching {
            if (!current(slot) || file(slot).isFile ||
                !app.getSystemService(UserManager::class.java).isUserUnlocked) return
            if (jobs.getPendingJob(slot.jobId)?.extras?.getLong("at") == target) return
            val builder = JobInfo.Builder(slot.jobId, ComponentName(app, WakeDownloadJob::class.java))
                .setExtras(PersistableBundle().apply { putString("kind", kind); putLong("at", target) })
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setBackoffCriteria(10000L, JobInfo.BACKOFF_POLICY_LINEAR)
            val urgent = runCatching { jobs.schedule(builder.setExpedited(true).build()) }.getOrNull()
            if (urgent != JobScheduler.RESULT_SUCCESS) {
                check(jobs.schedule(builder.setExpedited(false).build()) == JobScheduler.RESULT_SUCCESS)
            }
            Log.i("WakePrep", "Queued $kind for $target")
        }.onFailure { Log.w("WakePrep", "Could not enqueue $kind: ${it.javaClass.simpleName}") }
    }

    fun cancel(kind: String) {
        runCatching { manager.cancel(trigger(kind)) }
        runCatching { jobs.cancel(77300 + WakePlan.kinds.indexOf(kind)) }
        runCatching {
            folder.listFiles()?.filter { it.name.startsWith("wake-$kind-") }?.forEach { it.delete() }
        }
    }
}

/** Android owns the execution wake lock and waits for network connectivity. No UI or audio playback. */
class WakeDownloadJob : JobService() {
    private val executor = Executors.newFixedThreadPool(2)
    private val main = Handler(Looper.getMainLooper())
    private val tasks = mutableMapOf<Int, Future<*>>()
    private val preparation by lazy { WakePreparation(this) }

    override fun onStartJob(params: JobParameters): Boolean {
        val kind = params.extras.getString("kind") ?: return false
        val slot = WakePlan(kind, params.extras.getLong("at"))
        val prep = preparation
        if (!prep.current(slot) || prep.file(slot).isFile) return false
        val target = prep.file(slot)
        lateinit var work: java.util.concurrent.FutureTask<Unit>
        work = java.util.concurrent.FutureTask<Unit> {
            var part: File? = null
            val ok = runCatching {
                val url = URL(checkNotNull(WakeAlarm(this).randomUrl()))
                require(url.protocol == "https" || url.protocol == "http")
                val directory = checkNotNull(target.parentFile)
                directory.mkdirs()
                val tmp = File.createTempFile(slot.name, ".part", directory)
                part = tmp
                val connection = url.openConnection() as HttpURLConnection
                try {
                    connection.connectTimeout = 8000
                    connection.readTimeout = 10000
                    connection.setRequestProperty("Accept-Encoding", "identity")
                    check(connection.responseCode == HttpURLConnection.HTTP_OK)
                    connection.inputStream.use { stream ->
                        slot.copy(stream, tmp, connection.contentLengthLong) {
                            !Thread.currentThread().isInterrupted && prep.current(slot)
                        }
                    }
                } finally { connection.disconnect() }
                val probe = MediaPlayer()
                try {
                    probe.setDataSource(tmp.path)
                    probe.prepare()
                    check(probe.duration > 0)
                } finally { probe.release() }
            }.onFailure { Log.w("WakePrep", "Download $kind: ${it.javaClass.simpleName}") }.isSuccess
            main.post {
                val tmp = part
                if (tasks[params.jobId] !== work) {
                    tmp?.delete()
                    return@post
                }
                tasks.remove(params.jobId)

                val ready = ok && prep.current(slot) && tmp?.renameTo(target) == true
                if (ready) Log.i("WakePrep", "Ready $kind for ${slot.at}") else tmp?.delete()
                jobFinished(params, !ready && prep.current(slot) &&
                    slot.canRetry(System.currentTimeMillis()))
            }
        }

        tasks[params.jobId] = work
        executor.execute(work)
        return true
    }


    override fun onStopJob(params: JobParameters): Boolean {

        tasks.remove(params.jobId)?.cancel(true)
        return params.extras.getLong("at") > System.currentTimeMillis() + 12000L
    }

    override fun onDestroy() {
        tasks.clear()

        executor.shutdownNow()
        super.onDestroy()
    }
}
