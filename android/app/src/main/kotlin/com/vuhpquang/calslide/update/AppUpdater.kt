package com.vuhpquang.calslide.update

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.provider.Settings
import android.util.Log
import com.vuhpquang.calslide.BuildConfig
import com.vuhpquang.calslide.CalSlideApplication
import com.vuhpquang.calslide.core.Release
import com.vuhpquang.calslide.core.Releases
import com.vuhpquang.calslide.data.Prefs
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Updates from the `android-v*` GitHub releases. Android checks that the new APK is signed with the same key and
 * asks before installing. With App Depot on the phone this stays idle: App Depot updates the whole family.
 */
class AppUpdater(private val context: Context, private val prefs: Prefs, private val scope: CoroutineScope) {
    sealed interface State {
        data object Idle : State
        data object Checking : State
        data object UpToDate : State
        data class Available(val release: Release) : State
        data class Downloading(val percent: Int) : State
        data object Installing : State
        /** Android wants "Install unknown apps" allowed for CalSlide first. */
        data class NeedsPermission(val release: Release) : State
        data class Failed(val message: String) : State
    }

    private val _state = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = _state.asStateFlow()
    private val _whatsNew = MutableStateFlow<Release?>(null)
    /** The running version's notes, to show once after an update or when asked. */
    val whatsNew: StateFlow<Release?> = _whatsNew.asStateFlow()

    val version: String = BuildConfig.VERSION_NAME
    val managedByDepot: Boolean
        get() = runCatching { context.packageManager.getPackageInfo(DEPOT, 0) }.isSuccess

    fun openDepot() {
        context.packageManager.getLaunchIntentForPackage(DEPOT)
            ?.let { context.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    /** App in front: carry on after the permission screen, show news once, look for updates every six hours. */
    fun onForeground() {
        val s = _state.value
        if (s is State.NeedsPermission && context.packageManager.canRequestPackageInstalls()) install()
        val seen = prefs.lastSeenVersion
        prefs.lastSeenVersion = version
        if (seen != null && seen != version) showWhatsNew(quiet = true)
        if (managedByDepot || !prefs.autoCheck || System.currentTimeMillis() - prefs.lastUpdateCheck < CHECK_EVERY) return
        scope.launch {
            delay(FIRST_CHECK)
            // A background check never replaces something the user hasn't acted on, and never reports an error.
            if (_state.value == State.Idle || _state.value == State.UpToDate) check(quiet = true)
        }
    }

    fun checkNow() {
        scope.launch { check(quiet = false) }
    }

    private suspend fun check(quiet: Boolean) {
        if (_state.value.let { it is State.Checking || it is State.Downloading || it is State.Installing }) return
        val before = _state.value
        _state.value = State.Checking
        _state.value = try {
            val newest = Releases.newest(fetch())
            prefs.lastUpdateCheck = System.currentTimeMillis()
            if (newest != null && Releases.compareVersions(newest.version, version) > 0) State.Available(newest) else State.UpToDate
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "update check failed", e)
            if (quiet) before else State.Failed("Couldn't check for updates. Check the connection and try again.")
        }
    }

    fun install() {
        val release = when (val s = _state.value) {
            is State.Available -> s.release
            is State.NeedsPermission -> s.release
            else -> return
        }
        if (context.packageName != RELEASE_PACKAGE) {
            _state.value = State.Failed("Updates install on the release build only.")
            return
        }
        if (!context.packageManager.canRequestPackageInstalls()) {
            _state.value = State.NeedsPermission(release)
            context.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            return
        }
        pending = release
        scope.launch {
            try {
                val apk = withContext(Dispatchers.IO) { download(release.apkUrl) }
                _state.value = State.Installing
                withContext(Dispatchers.IO) { commit(apk) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "update failed", e)
                _state.value = State.Failed("The update didn't download. Try again.")
            }
        }
    }

    private var pending: Release? = null

    internal fun installerResult(status: Int) {
        _state.value = when (status) {
            PackageInstaller.STATUS_SUCCESS -> State.UpToDate
            PackageInstaller.STATUS_FAILURE_ABORTED -> pending?.let { State.Available(it) } ?: State.Idle
            PackageInstaller.STATUS_FAILURE_CONFLICT, PackageInstaller.STATUS_FAILURE_INCOMPATIBLE ->
                State.Failed("Android refused the update because it isn't signed like this copy. Download it from GitHub instead.")
            else -> State.Failed("Android couldn't install the update. Try again.")
        }
    }

    fun showWhatsNew(quiet: Boolean = false) {
        scope.launch {
            try {
                val own = fetch().firstOrNull { it.version == version }
                if (own != null) _whatsNew.value = own else if (!quiet) _whatsNew.value = Release(version, "No notes for this version yet.", "")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(TAG, "release notes failed", e)
                if (!quiet) _whatsNew.value = Release(version, "Couldn't load the notes. Check the connection and try again.", "")
            }
        }
    }

    fun dismissWhatsNew() {
        _whatsNew.value = null
    }

    private suspend fun fetch(): List<Release> = withContext(Dispatchers.IO) {
        val c = open(Releases.LIST_URL)
        c.setRequestProperty("Accept", "application/vnd.github+json")
        try {
            if (c.responseCode != 200) error("HTTP ${c.responseCode}")
            Releases.parse(c.inputStream.bufferedReader().use { it.readText() })
        } finally {
            c.disconnect()
        }
    }

    private fun open(url: String) = (URL(url).openConnection() as HttpURLConnection).apply {
        setRequestProperty("User-Agent", "CalSlide-Android/$version")
        connectTimeout = 20_000
        readTimeout = 60_000
    }

    private fun download(url: String): File {
        val dir = File(context.cacheDir, "updates").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, "calslide.apk")
        val c = open(url)
        try {
            if (c.responseCode != 200) error("HTTP ${c.responseCode}")
            val total = c.contentLengthLong
            var done = 0L
            _state.value = State.Downloading(0)
            c.inputStream.use { input ->
                file.outputStream().use { out ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        out.write(buffer, 0, n)
                        done += n
                        if (total > 0) _state.value = State.Downloading((done * 100 / total).toInt())
                    }
                }
            }
        } finally {
            c.disconnect()
        }
        return file
    }

    private fun commit(apk: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
            session.openWrite("calslide.apk", 0, apk.length()).use { out ->
                apk.inputStream().use { it.copyTo(out) }
                session.fsync(out)
            }
            val status = PendingIntent.getBroadcast(
                context, id, Intent(context, UpdateInstallReceiver::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE,
            )
            session.commit(status.intentSender)
        }
    }

    private companion object {
        const val TAG = "CalSlideUpdater"
        const val RELEASE_PACKAGE = "com.vuhpquang.calslide"
        const val DEPOT = "com.vuhpquang.appdepot"
        const val CHECK_EVERY = 6 * 60 * 60 * 1000L
        const val FIRST_CHECK = 10_000L
    }
}

/** Android's answers to an install: show its confirmation, or report the result. */
class UpdateInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val confirm = intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java) ?: return
            context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            return
        }
        (context.applicationContext as CalSlideApplication).updater.installerResult(status)
    }
}
