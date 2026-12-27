package app.client

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.widget.Toast
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import kotlin.concurrent.thread

/**
 * Installs new versions of the app: lib/update/update.dart has the switch.
 *
 * They are in a public container registry, as an artifact with one file, which
 * the release puts there. It need not be trusted: Android only takes an update
 * with the signature of the app it replaces, and never an older one.
 */
object Update {
    const val REQUEST = 73
    private const val JOB = 73
    private const val REPOSITORY = "sm-merlot/dispatch-app"
    private const val CHANNEL = "updates"

    /** How long after its last use the app may be closed for an update. */
    private const val QUIET = 10 * 60 * 1000L

    private var activity: Activity? = null
    private var asking: MethodChannel.Result? = null

    @Volatile private var leftAt: Long? = null
    @Volatile var inCall = false

    class Newest(val version: String, val code: Long, val digest: String)

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        // Google Play brings the updates itself, and wants no app to do it.
        if (BuildConfig.PLAY) return
        this.activity = activity
        MethodChannel(messenger, "dispatch/update").setMethodCallHandler { call, result ->
            when (call.method) {
                // Null: this phone is too old for it.
                "on" -> result.success(if (Build.VERSION.SDK_INT < 26) null else on(activity))
                "set" -> set(activity, call.arguments == true, result)
                "now" -> thread {
                    val said = try {
                        if (run(activity.applicationContext, asked = true)) "found" else "newest"
                    } catch (_: Exception) {
                        "failed"
                    }
                    Handler(Looper.getMainLooper()).post { result.success(said) }
                }
                else -> result.notImplemented()
            }
        }
        if (on(activity)) schedule(activity)
    }

    fun detach(activity: Activity) {
        if (this.activity !== activity) return
        this.activity = null
        asking = null
    }

    fun left() {
        leftAt = SystemClock.elapsedRealtime()
    }

    private fun settings(context: Context) = context.getSharedPreferences("update", Context.MODE_PRIVATE)

    private fun allowed(context: Context) = Build.VERSION.SDK_INT >= 26 && context.packageManager.canRequestPackageInstalls()

    fun on(context: Context) = !BuildConfig.PLAY && settings(context).getBoolean("on", false) && allowed(context)

    private fun set(activity: Activity, on: Boolean, result: MethodChannel.Result) {
        if (on && Build.VERSION.SDK_INT >= 26 && !allowed(activity)) {
            asking?.success(false)
            asking = result
            val ask = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.fromParts("package", activity.packageName, null))
            @Suppress("DEPRECATION")
            activity.startActivityForResult(ask, REQUEST)
            return
        }
        keep(activity, on)
        result.success(on(activity))
    }

    /** Back from the phone's settings. */
    fun answered(context: Context) {
        keep(context, allowed(context))
        asking?.success(on(context))
        asking = null
    }

    private fun keep(context: Context, on: Boolean) {
        settings(context).edit().putBoolean("on", on).apply()
        if (on) schedule(context) else context.getSystemService(JobScheduler::class.java).cancel(JOB)
    }

    fun schedule(context: Context) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        if (jobs.allPendingJobs.any { it.id == JOB }) return
        jobs.schedule(
            JobInfo.Builder(JOB, ComponentName(context, UpdateService::class.java))
                .setPeriodic(6 * 60 * 60 * 1000L)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
                .setBackoffCriteria(QUIET, JobInfo.BACKOFF_POLICY_LINEAR)
                .setPersisted(true)
                .build(),
        )
    }

    private fun inUse() = Push.inFront || inCall || leftAt.let { it != null && SystemClock.elapsedRealtime() - it < QUIET }

    class InUse : Exception()

    /**
     * Gets the newest version and has Android install it, which ends the app.
     * False when this is the newest. Not on the main thread. Throws [InUse]
     * when it was not [asked] for by the user, who is using the app.
     */
    @Synchronized
    fun run(context: Context, asked: Boolean): Boolean {
        val folder = File(context.cacheDir, "update").apply { mkdirs() }
        val newest = newest()
        val file = File(folder, "${newest.code}.apk")
        folder.listFiles()?.forEach { if (it != file) it.delete() }
        if (newest.code <= mine(context)) {
            file.delete()
            return false
        }
        if (!file.exists()) download(newest, file)
        if (!asked && inUse()) throw InUse()
        install(context, file, newest)
        return true
    }

    private fun mine(context: Context): Long {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        @Suppress("DEPRECATION")
        return if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
    }

    private fun token() = open("https://ghcr.io/token?service=ghcr.io&scope=repository:$REPOSITORY:pull")
        .text().let { JSONObject(it).getString("token") }

    private fun newest(): Newest {
        val manifest = open(
            "https://ghcr.io/v2/$REPOSITORY/manifests/latest",
            "Authorization" to "Bearer ${token()}", "Accept" to "application/vnd.oci.image.manifest.v1+json",
        ).text().let(::JSONObject)
        val about = manifest.getJSONObject("annotations")
        return Newest(
            about.getString("dispatch.version"),
            about.getString("dispatch.code").toLong(),
            manifest.getJSONArray("layers").getJSONObject(0).getString("digest"),
        )
    }

    private fun download(newest: Newest, to: File) {
        var from = open("https://ghcr.io/v2/$REPOSITORY/blobs/${newest.digest}", "Authorization" to "Bearer ${token()}")
        // To where the files are, which must not get the token.
        if (from.responseCode in 300..399) from = open(from.getHeaderField("Location"))
        val part = File(to.path + ".part")
        val sum = MessageDigest.getInstance("SHA-256")
        from.ok().inputStream.use { input ->
            part.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    sum.update(buffer, 0, n)
                    output.write(buffer, 0, n)
                }
            }
        }
        val got = "sha256:" + sum.digest().joinToString("") { "%02x".format(it) }
        if (got != newest.digest || !part.renameTo(to)) {
            part.delete()
            throw IOException("The download is damaged")
        }
    }

    private fun open(url: String, vararg headers: Pair<String, String>) = (URL(url).openConnection() as HttpURLConnection).apply {
        connectTimeout = 20_000
        readTimeout = 60_000
        instanceFollowRedirects = false
        for ((name, value) in headers) setRequestProperty(name, value)
    }

    private fun HttpURLConnection.ok() = apply { if (responseCode != 200) throw IOException("$responseCode") }
    private fun HttpURLConnection.text() = ok().inputStream.use { it.readBytes().decodeToString() }

    private fun install(context: Context, file: File, newest: Newest) {
        val installer = context.packageManager.packageInstaller
        // What an earlier try left.
        installer.mySessions.forEach { installer.abandonSession(it.sessionId) }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            setSize(file.length())
            if (Build.VERSION.SDK_INT >= 31) setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        installer.openSession(installer.createSession(params)).use { session ->
            session.openWrite("app", 0, file.length()).use { output ->
                file.inputStream().use { it.copyTo(output) }
                session.fsync(output)
            }
            val heard = Intent(context, UpdateReceiver::class.java).setAction("installed").putExtra("version", newest.version)
            // Android adds how it went.
            val open = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            session.commit(PendingIntent.getBroadcast(context, 0, heard, open or PendingIntent.FLAG_UPDATE_CURRENT).intentSender)
        }
    }

    /** Android wants to hear from the user first, as it may at the first time. */
    fun confirm(context: Context, question: Intent, version: String) {
        activity?.takeIf { Push.inFront }?.let { return it.startActivity(question) }
        if (Build.VERSION.SDK_INT < 26) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, Words.tr(context, "Updates"), NotificationManager.IMPORTANCE_LOW))
        question.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        manager.notify(
            CHANNEL, 1,
            Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(Words.tr(context, "Dispatch %s is ready", version))
                .setContentText(Words.tr(context, "Tap to install it"))
                .setAutoCancel(true)
                .setContentIntent(PendingIntent.getActivity(context, REQUEST, question, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
                .build(),
        )
    }
}

/** Looks for a new version now and then, also when the app isn't running. */
class UpdateService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        if (!Update.on(this)) return false
        thread {
            val again = try {
                Update.run(applicationContext, asked = false)
                false
            } catch (_: Exception) {
                true // no connection, or the app is being used
            }
            jobFinished(params, again)
        }
        return true
    }

    override fun onStopJob(params: JobParameters) = true
}

class UpdateReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Of the new version, after it took the place of the old one.
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            File(context.cacheDir, "update").deleteRecursively()
            if (Update.on(context)) Update.schedule(context)
            return
        }
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) {
            // Aborted: the user said no.
            if (status > PackageInstaller.STATUS_SUCCESS && status != PackageInstaller.STATUS_FAILURE_ABORTED && Push.inFront) {
                Toast.makeText(context, Words.tr(context, "Android did not install the update (%s)", status), Toast.LENGTH_LONG).show()
            }
            return
        }
        @Suppress("DEPRECATION")
        val question = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
        Update.confirm(context, question, intent.getStringExtra("version") ?: "")
    }
}
