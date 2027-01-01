package ir.dastresa.dastresa_mobile

import android.Manifest
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    companion object {
        private const val LAUNCHER_CHANNEL = "ir.dastresa.dastresa_mobile/launcher"
        private const val SECURITY_CHANNEL = "ir.dastresa.dastresa_mobile/security"
        private const val STORAGE_CHANNEL = "ir.dastresa.dastresa_mobile/storage"
        private const val FOCUS_DND_CHANNEL = "ir.dastresa.dastresa_mobile/focus_dnd"
        private const val LAUNCHER_ALIAS = "ir.dastresa.dastresa_mobile.LauncherAlias"
        private const val REQUEST_CODE_READ_STORAGE = 4107
        private const val MAX_DEVICE_PDFS = 500
        private const val MAX_SCAN_DEPTH = 6
    }

    private val scanExecutor = Executors.newSingleThreadExecutor()
    private var pendingStorageResult: MethodChannel.Result? = null
    private var savedInterruptionFilter: Int? = null
    private var focusDndActive: Boolean = false

    private fun notificationManager(): NotificationManager? =
        getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun isNotificationPolicyGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return notificationManager()?.isNotificationPolicyAccessGranted == true
    }

    private fun openNotificationPolicySettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun setFocusDndEnabled(enabled: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val nm = notificationManager() ?: return false
        if (!nm.isNotificationPolicyAccessGranted) {
            if (!enabled) {
                savedInterruptionFilter = null
                focusDndActive = false
            }
            return false
        }
        return try {
            if (enabled) {
                if (!focusDndActive) {
                    savedInterruptionFilter = nm.currentInterruptionFilter
                }
                nm.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALARMS)
                focusDndActive = true
                true
            } else {
                if (focusDndActive) {
                    val restore = savedInterruptionFilter
                        ?: NotificationManager.INTERRUPTION_FILTER_ALL
                    nm.setInterruptionFilter(restore)
                }
                savedInterruptionFilter = null
                focusDndActive = false
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        setFocusDndEnabled(false)
        scanExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun hasStoragePermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            Environment.isExternalStorageManager()
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE,
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun openAllFilesAccessSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        return try {
            val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == REQUEST_CODE_READ_STORAGE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            val callback = pendingStorageResult
            pendingStorageResult = null
            callback?.success(granted)
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun shouldSkipDirectory(dir: File): Boolean {
        val name = dir.name
        if (name.startsWith(".")) return true
        val normalized = dir.absolutePath.replace('\\', '/').lowercase(Locale.ROOT)
        return normalized.contains("/android/data") ||
            normalized.contains("/android/obb") ||
            normalized.contains("/shared_prefs") ||
            normalized.contains("/databases") ||
            normalized.contains("/tts_cache")
    }

    private fun addPdfEntry(
        file: File,
        seenCanonical: MutableSet<String>,
        entries: MutableList<Map<String, Any>>,
    ) {
        if (entries.size >= MAX_DEVICE_PDFS) return
        if (!file.isFile || !file.canRead()) return
        val lowerName = file.name.lowercase(Locale.ROOT)
        if (!lowerName.endsWith(".pdf")) return
        val size = file.length()
        if (size <= 8L) return
        val canonical = try {
            file.canonicalPath
        } catch (_: Exception) {
            file.absolutePath
        }
        val normalized = canonical.replace('\\', '/').lowercase(Locale.ROOT)
        if (normalized.contains("/android/data/") || normalized.contains("/android/obb/")) {
            return
        }
        if (!seenCanonical.add(canonical)) return
        val folder = file.parentFile?.name?.takeIf { it.isNotBlank() } ?: ""
        entries.add(
            mapOf(
                "path" to file.absolutePath,
                "title" to file.name,
                "sizeBytes" to size,
                "modifiedMs" to file.lastModified(),
                "folder" to folder,
            ),
        )
    }

    private fun walkForPdfs(
        dir: File,
        depth: Int,
        seenCanonical: MutableSet<String>,
        entries: MutableList<Map<String, Any>>,
    ) {
        if (depth > MAX_SCAN_DEPTH || entries.size >= MAX_DEVICE_PDFS) return
        if (!dir.isDirectory || !dir.canRead() || shouldSkipDirectory(dir)) return
        val children = try {
            dir.listFiles()
        } catch (_: Exception) {
            null
        } ?: return
        for (child in children) {
            if (entries.size >= MAX_DEVICE_PDFS) break
            if (child.isDirectory) {
                walkForPdfs(child, depth + 1, seenCanonical, entries)
            } else if (child.isFile && child.name.lowercase(Locale.ROOT).endsWith(".pdf")) {
                addPdfEntry(child, seenCanonical, entries)
            }
        }
    }

    private fun scanDevicePdfs(): List<Map<String, Any>> {
        if (!hasStoragePermission()) return emptyList()
        val seenCanonical = LinkedHashSet<String>()
        val entries = ArrayList<Map<String, Any>>()

        // 1. Query MediaStore first (fast, covers indexed downloads and documents).
        try {
            val collection = MediaStore.Files.getContentUri("external")
            val projection = arrayOf(
                MediaStore.Files.FileColumns.DATA,
                MediaStore.Files.FileColumns.DISPLAY_NAME,
                MediaStore.Files.FileColumns.MIME_TYPE,
            )
            val selection =
                "${MediaStore.Files.FileColumns.MIME_TYPE} = ? OR LOWER(${MediaStore.Files.FileColumns.DISPLAY_NAME}) LIKE ?"
            val selectionArgs = arrayOf("application/pdf", "%.pdf")
            val sortOrder = "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC"
            contentResolver.query(collection, projection, selection, selectionArgs, sortOrder)
                ?.use { cursor ->
                    val dataIdx = cursor.getColumnIndex(MediaStore.Files.FileColumns.DATA)
                    while (cursor.moveToNext() && entries.size < MAX_DEVICE_PDFS) {
                        val path = if (dataIdx >= 0) cursor.getString(dataIdx) else null
                        if (!path.isNullOrBlank()) {
                            addPdfEntry(File(path), seenCanonical, entries)
                        }
                    }
                }
        } catch (_: Exception) {
            // Fall through to bounded filesystem scan below if permitted.
        }

        // 2. Bounded walk on Android 11+ when all-files access is explicitly granted
        // to also pick up unindexed PDFs (e.g. freshly copied or messaging folders).
        if (entries.size < MAX_DEVICE_PDFS) {
            try {
                val root = Environment.getExternalStorageDirectory()
                if (root != null && root.exists()) {
                    walkForPdfs(root, 0, seenCanonical, entries)
                }
            } catch (_: Exception) {
                // Ignore inaccessible roots safely.
            }
        }

        entries.sortByDescending { (it["modifiedMs"] as? Long) ?: 0L }
        return if (entries.size > MAX_DEVICE_PDFS) {
            entries.subList(0, MAX_DEVICE_PDFS)
        } else {
            entries
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAUNCHER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isLauncherEnabled" -> {
                        val component = ComponentName(this, LAUNCHER_ALIAS)
                        val state = packageManager.getComponentEnabledSetting(component)
                        result.success(state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED)
                    }
                    "setLauncherEnabled" -> {
                        val rawEnabled = call.argument<Any?>("enabled")
                        if (rawEnabled !is Boolean) {
                            result.error("INVALID_ARG", "Expected boolean 'enabled'", null)
                            return@setMethodCallHandler
                        }
                        val enabled = rawEnabled
                        val component = ComponentName(this, LAUNCHER_ALIAS)
                        val newState = if (enabled) {
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        } else {
                            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                        }
                        packageManager.setComponentEnabledSetting(
                            component,
                            newState,
                            PackageManager.DONT_KILL_APP,
                        )
                        result.success(enabled)
                    }
                    "openHomeSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_HOME_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SECURITY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureScreen" -> {
                        val rawEnabled = call.argument<Any?>("enabled")
                        if (rawEnabled !is Boolean) {
                            result.error("INVALID_ARG", "Expected boolean 'enabled'", null)
                            return@setMethodCallHandler
                        }
                        runOnUiThread {
                            if (rawEnabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                            result.success(rawEnabled)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasStoragePermission" -> {
                        result.success(hasStoragePermission())
                    }
                    "requestStoragePermission" -> {
                        if (hasStoragePermission()) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            val opened = openAllFilesAccessSettings()
                            if (!opened) {
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            // Caller re-checks permission on AppLifecycleState.resumed.
                            result.success(hasStoragePermission())
                        } else {
                            if (pendingStorageResult != null) {
                                result.error("BUSY", "Permission request already active", null)
                                return@setMethodCallHandler
                            }
                            pendingStorageResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE),
                                REQUEST_CODE_READ_STORAGE,
                            )
                        }
                    }
                    "scanDevicePdfs" -> {
                        if (!hasStoragePermission()) {
                            result.success(emptyList<Map<String, Any>>())
                            return@setMethodCallHandler
                        }
                        scanExecutor.execute {
                            val pdfs = scanDevicePdfs()
                            runOnUiThread {
                                result.success(pdfs)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FOCUS_DND_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAccessGranted" -> {
                        result.success(isNotificationPolicyGranted())
                    }
                    "openAccessSettings" -> {
                        result.success(openNotificationPolicySettings())
                    }
                    "setFocusDndEnabled" -> {
                        val rawEnabled = call.argument<Any?>("enabled")
                        if (rawEnabled !is Boolean) {
                            result.error("INVALID_ARG", "Expected boolean 'enabled'", null)
                            return@setMethodCallHandler
                        }
                        result.success(setFocusDndEnabled(rawEnabled))
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
