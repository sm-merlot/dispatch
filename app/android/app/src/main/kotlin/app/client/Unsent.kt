package app.client

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle

/**
 * What was written and has not reached the server when the user leaves the app:
 * a job sends it, also after the app was swiped away. Only a force stop ends
 * that. Told by lib/push/push.dart, which also takes it back.
 */
object Unsent {
    private const val JOB = 74
    private const val SOON = 5_000L
    private const val OFFLINE = 10 * 60_000L
    private const val AGAIN = 60_000L

    /** What the user was told since the last message was written: once is enough, however often it is tried. */
    private fun said(context: Context) = context.getSharedPreferences("unsent", Context.MODE_PRIVATE)

    fun tell(context: Context, about: Map<String, String>, failed: Boolean) {
        val now = if (failed) "failed" else "waiting"
        if (said(context).getString("told", null) == now) return
        said(context).edit().putString("told", now).apply()
        Push.unsent(context, about, failed)
    }

    /** [accounts] have something to send, an empty one for not known whose. The first of it is in [session] of [account]. */
    fun later(context: Context, accounts: Collection<String>, account: String, session: String) {
        said(context).edit().clear().apply()
        val jobs = context.getSystemService(JobScheduler::class.java)
        val before = jobs.allPendingJobs.firstOrNull { it.id == JOB }?.extras?.getStringArray("accounts") ?: emptyArray()
        val about = PersistableBundle().apply {
            putStringArray("accounts", (before.toSet() + accounts).toTypedArray())
            putString("account", account)
            putString("session", session)
        }
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(context, UnsentService::class.java))
                // The app is mostly still sending it.
                .setMinimumLatency(SOON)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                // Then also without a connection, to tell the user.
                .setOverrideDeadline(OFFLINE)
                .setBackoffCriteria(AGAIN, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
                .setPersisted(true)
                .setExtras(about)
                .build(),
        )
    }

    /** All is sent, or the user is back in the app. */
    fun over(context: Context) {
        context.getSystemService(JobScheduler::class.java).cancel(JOB)
        Push.sent(context)
    }
}

class UnsentService : JobService() {
    private var running: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        running = params
        val about = mapOf(
            "accounts" to (params.extras.getStringArray("accounts") ?: emptyArray()).joinToString("\n"),
            "account" to (params.extras.getString("account") ?: ""),
            "session" to (params.extras.getString("session") ?: ""),
        )
        val done = { result: String? ->
            if (running === params) {
                running = null
                if (result == "sent") Push.sent(this)
                // In front, the app itself shows it.
                else if (!Push.inFront) Unsent.tell(this, about, failed = result == "failed")
                jobFinished(params, result != "sent" && result != "failed")
            }
        }
        try {
            Push.chats(this, "send", about, done)
        } catch (_: Exception) {
            done(null)
        }
        Handler(Looper.getMainLooper()).postDelayed({ done(null) }, 60_000)
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        running = null
        return true
    }
}
