package com.github.wgh136.venera

import android.Manifest
import android.app.Activity
import android.app.ActivityManager.TaskDescription
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.Settings
import android.util.Log
import android.view.KeyEvent
import androidx.activity.BackEventCompat
import androidx.activity.OnBackPressedCallback
import androidx.activity.result.ActivityResultCallback
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.documentfile.provider.DocumentFile
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import dev.flutter.packages.file_selector_android.FileUtils
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : FlutterFragmentActivity() {
    companion object {
        internal var startedInProcess = false
            private set
    }

    override fun createFlutterFragment(): FlutterFragment {
        val fragment = super.createFlutterFragment()
        if (Build.VERSION.SDK_INT < 34) return fragment
        return PredictiveBackFragment().apply { arguments = fragment.arguments }
    }

    var volumeListen = VolumeListen()
    var listening = false

    private val storageRequestCode = 0x10
    private var storagePermissionRequest: ((Boolean) -> Unit)? = null

    private val nextLocalRequestCode = AtomicInteger()

    private val sharedTexts = ArrayList<String>()

    private var textShareHandler: ((String) -> Unit)? = null

    private val followNotifications by lazy { FollowNotifications(applicationContext) }
    private val launcherIcons by lazy { LauncherIcons(this) }
    private var flutterTask: TaskDescription? = null
    private var followChannel: MethodChannel? = null
    private var workerChannel: MethodChannel? = null
    private var scanResult: MethodChannel.Result? = null
    private val pairScanner = registerForActivityResult(ScanContract()) { scan ->
        scanResult?.success(scan.contents)
        scanResult = null
    }
    private var openUpdates = false
    private var notificationPermissionResult: MethodChannel.Result? = null
    private val notificationPermission = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        val result = notificationPermissionResult
        notificationPermissionResult = null
        result?.success(followNotifications.setEnabled(granted))
    }

    private fun isUpdateTap(intent: Intent): Boolean =
        intent.component?.className == FollowNotifications.OPEN_ACTIVITY &&
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0

    // Flutter republishes the title and color with an empty icon on route and
    // theme changes. Keep those updates and reapply the user's launcher icon.
    override fun setTaskDescription(taskDescription: TaskDescription) {
        flutterTask = taskDescription
        updateTaskIcon()
    }

    private fun updateTaskIcon() {
        super.setTaskDescription(launcherIcons.taskDescription(flutterTask))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        startedInProcess = true
        openUpdates = savedInstanceState?.getBoolean("openUpdates") ?: isUpdateTap(intent)
        super.onCreate(savedInstanceState)
        updateTaskIcon()

        if (intent?.action == Intent.ACTION_SEND) {
            if (intent.type == "text/plain") {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (text != null)
                    handleSharedText(text)
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("openUpdates", openUpdates)
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isUpdateTap(intent)) {
            openUpdates = true
            followChannel?.invokeMethod("openUpdates", null)
        }
        if (intent.action == Intent.ACTION_SEND) {
            if (intent.type == "text/plain") {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (text != null)
                    handleSharedText(text)
            }
        }
    }

    private fun handleSharedText(text: String) {
        if (textShareHandler != null) {
            textShareHandler?.invoke(text)
        } else {
            sharedTexts.add(text)
        }
    }

    private fun <I, O> startContractForResult(
        contract: ActivityResultContract<I, O>,
        input: I,
        callback: ActivityResultCallback<O>
    ) {
        val key = "activity_rq_for_result#${nextLocalRequestCode.getAndIncrement()}"
        val registry = activityResultRegistry
        var launcher: ActivityResultLauncher<I>? = null
        val observer = object : LifecycleEventObserver {
            override fun onStateChanged(source: LifecycleOwner, event: Lifecycle.Event) {
                if (Lifecycle.Event.ON_DESTROY == event) {
                    launcher?.unregister()
                    lifecycle.removeObserver(this)
                }
            }
        }
        lifecycle.addObserver(observer)
        val newCallback = ActivityResultCallback<O> {
            launcher?.unregister()
            lifecycle.removeObserver(observer)
            callback.onActivityResult(it)
        }
        launcher = registry.register(key, contract, newCallback)
        launcher.launch(input)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        GeneratedPluginRegistrant.registerWith(flutterEngine)
        workerChannel = FollowWorker.attach(flutterEngine)
        followChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger, "revenera/follow_notifications"
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        FollowWorker.schedule(applicationContext, call.arguments == true && followNotifications.needsWorker)
                        result.success(null)
                    }
                    "scanServer" -> {
                        if (scanResult != null || followNotifications.hasPairing) {
                            result.success(null)
                        } else {
                            scanResult = result
                            pairScanner.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                                .setBeepEnabled(false).setBarcodeImageEnabled(false).setOrientationLocked(false))
                        }
                    }
                    "importFcmPair" -> {
                        val client = application as? FcmPairing
                        val data = call.arguments as? Map<*, *>
                        if (client == null || data?.get("transport") != "fcm" || followNotifications.hasPairing) {
                            result.success(false)
                        } else {
                            startContractForResult(ActivityResultContracts.OpenDocument(), arrayOf("application/json", "text/plain")) { uri ->
                                if (uri == null) result.success(null)
                                else client.importPair(uri, data, result::success)
                            }
                        }
                    }
                    "savePair" -> result.success(followNotifications.savePair(call.arguments))
                    "serverMode" -> result.success(followNotifications.selectServer(call.arguments == true))
                    "forgetPair" -> result.success(followNotifications.forgetPair())
                    "setEnabled" -> {
                        val enable = call.arguments as? Boolean
                        if (enable == null) {
                            result.error("invalid_argument", "Expected a boolean", null)
                        } else if (enable && followNotifications.needsPermission) {
                            if (notificationPermissionResult == null) {
                                notificationPermissionResult = result
                                notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
                            } else {
                                result.success(false)
                            }
                        } else {
                            notificationPermissionResult?.success(false)
                            notificationPermissionResult = null
                            result.success(followNotifications.setEnabled(enable))
                        }
                    }
                    "registration" -> followNotifications.registration(result::success)
                    "consumeRemote" -> result.success(followNotifications.consumeRemote())
                    "fingerprint" -> followNotifications.fingerprint(result::success)
                    "prepare" -> {
                        val args = call.arguments as? Map<*, *>
                        val id = args?.get("eventId") as? String ?: ""
                        val count = args?.get("count") as? Int ?: -1
                        followNotifications.prepare(id, count, result::success)
                    }
                    "takeOpen" -> {
                        val pending = openUpdates
                        openUpdates = false
                        result.success(pending)
                    }
                    else -> followNotifications.handleBackgroundCall(call, result)
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "venera/method_channel"
        ).setMethodCallHandler { call, res ->
            when (call.method) {
                "androidEdition" -> res.success(getString(R.string.build_edition))
                "getLauncherIcons", "unlockDragonIcon", "setLauncherIcon" -> {
                    try {
                        res.success(when (call.method) {
                            "getLauncherIcons" -> launcherIcons.options()
                            "unlockDragonIcon" -> launcherIcons.unlockDragon()
                            else -> launcherIcons.select(call.arguments as? String).also { updateTaskIcon() }
                        })
                    } catch (e: RuntimeException) {
                        res.error("launcher_icon", e.message, null)
                    }
                }
                "getProxy" -> res.success(systemProxy())
                "setScreenOn" -> {
                    val set = call.argument<Boolean>("set") ?: false
                    if (set) {
                        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    res.success(null)
                }

                "getDirectoryPath" -> {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                    startContractForResult(ActivityResultContracts.StartActivityForResult(), intent) { activityResult ->
                        if (activityResult.resultCode != Activity.RESULT_OK) {
                            res.success(null)
                            return@startContractForResult
                        }
                        val pickedDirectoryUri = activityResult.data?.data
                        if (pickedDirectoryUri == null)
                            res.success(null)
                        else
                            onPickedDirectory(pickedDirectoryUri, res)
                    }
                }

                else -> res.notImplemented()
            }
        }

        val channel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "venera/volume")
        channel.setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    listening = true
                    volumeListen.onUp = {
                        events.success(1)
                    }
                    volumeListen.onDown = {
                        events.success(2)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    listening = false
                }
            })

        val storageChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "venera/storage")
        storageChannel.setMethodCallHandler { _, res ->
            requestStoragePermission { result ->
                res.success(result)
            }
        }

        val selectFileChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "venera/select_file")
        selectFileChannel.setMethodCallHandler { req, res ->
            val mimeType = req.arguments<String>()
            openFile(res, mimeType!!)
        }

        val shareTextChannel = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "venera/text_share")
        shareTextChannel.setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    textShareHandler = {text ->
                        events.success(text)
                    }
                    if (sharedTexts.isNotEmpty()) {
                        for (text in sharedTexts) {
                            events.success(text)
                        }
                        sharedTexts.clear()
                    }
                }

                override fun onCancel(arguments: Any?) {
                    textShareHandler = null
                }
            })
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        FollowWorker.detach(workerChannel)
        workerChannel = null
        followChannel?.setMethodCallHandler(null)
        followChannel = null
        scanResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (listening) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    volumeListen.down()
                    return true
                }

                KeyEvent.KEYCODE_VOLUME_UP -> {
                    volumeListen.up()
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    /// Ensure that the directory is accessible by dart:io
    private fun onPickedDirectory(uri: Uri, result: MethodChannel.Result) {
        if (hasStoragePermission()) {
            var plain = uri.toString()
            if(plain.contains("%3A")) {
                plain = Uri.decode(plain)
            }
            val externalStoragePrefix = "content://com.android.externalstorage.documents/tree/primary:";
            if(plain.startsWith(externalStoragePrefix)) {
                val path = plain.substring(externalStoragePrefix.length)
                result.success(Environment.getExternalStorageDirectory().absolutePath + "/" + path)
            }
            // The uri cannot be parsed to plain path, use copy method
        }
        // dart:io cannot access the directory without permission.
        // so we need to copy the directory to cache directory
        val contentResolver = contentResolver
        var tmp = cacheDir
        var dirName = DocumentFile.fromTreeUri(this, uri)?.name
        tmp = File(tmp, dirName!!)
        if(tmp.exists()) {
            tmp.deleteRecursively()
        }
        tmp.mkdir()
        Thread {
            try {
                copyDirectory(contentResolver, uri, tmp)
                result.success(tmp.absolutePath)
            }
            catch (e: Exception) {
                result.error("copy error", e.message, null)
            }
        }.start()

    }

    private fun copyDirectory(resolver: ContentResolver, srcUri: Uri, destDir: File) {
        val src = DocumentFile.fromTreeUri(this, srcUri) ?: return
        for (file in src.listFiles()) {
            if (file.isDirectory) {
                val newDir = File(destDir, file.name!!)
                newDir.mkdir()
                copyDirectory(resolver, file.uri, newDir)
            } else {
                val newFile = File(destDir, file.name!!)
                resolver.openInputStream(file.uri)?.use { input ->
                    FileOutputStream(newFile).use { output ->
                        input.copyTo(output, bufferSize = DEFAULT_BUFFER_SIZE)
                        output.flush()
                    }
                }
            }
        }
    }

    private fun hasStoragePermission(): Boolean {
        return if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED && ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            Environment.isExternalStorageManager()
        }
    }

    private fun requestStoragePermission(result: (Boolean) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            val readPermission = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.READ_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED

            val writePermission = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED

            if (!readPermission || !writePermission) {
                storagePermissionRequest = result
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(
                        Manifest.permission.READ_EXTERNAL_STORAGE,
                        Manifest.permission.WRITE_EXTERNAL_STORAGE
                    ),
                    storageRequestCode
                )
            } else {
                result(true)
            }
        } else {
            if (!Environment.isExternalStorageManager()) {
                try {
                    val intent = Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
                    intent.addCategory("android.intent.category.DEFAULT")
                    intent.data = Uri.parse("package:$packageName")
                    startContractForResult(ActivityResultContracts.StartActivityForResult(), intent){ _ ->
                        result(Environment.isExternalStorageManager())
                    }
                } catch (e: Exception) {
                    result(false)
                }
            } else {
                result(true)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == storageRequestCode) {
            storagePermissionRequest?.invoke(grantResults.all {
                it == PackageManager.PERMISSION_GRANTED
            })
            storagePermissionRequest = null
        }
    }

    private fun openFile(result: MethodChannel.Result, mimeType: String) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
        intent.addCategory(Intent.CATEGORY_OPENABLE)
        intent.type = mimeType
        startContractForResult(ActivityResultContracts.StartActivityForResult(), intent){ activityResult ->
            if (activityResult.resultCode != Activity.RESULT_OK) {
                result.success(null)
                return@startContractForResult
            }
            val uri = activityResult.data?.data
            if (uri == null) {
                result.success(null)
                return@startContractForResult
            }
            val contentResolver = contentResolver
            val file = DocumentFile.fromSingleUri(this, uri)
            if (file == null) {
                result.success(null)
                return@startContractForResult
            }
            val fileName = file.name
            if (fileName == null) {
                result.success(null)
                return@startContractForResult
            }
            if(hasStoragePermission()) {
                try {
                    val filePath = FileUtils.getPathFromUri(this, uri)
                    result.success(filePath)
                    return@startContractForResult
                }
                catch (e: Exception) {
                    // ignore
                }
            }
            // use copy method
            val tmp = File(cacheDir, fileName)
            if(tmp.exists()) {
                tmp.delete()
            }
            Log.i("Venera", "copy file (${fileName}) to ${tmp.absolutePath}")
            Thread {
                try {
                    contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(tmp).use { output ->
                            input.copyTo(output, bufferSize = DEFAULT_BUFFER_SIZE)
                            output.flush()
                        }
                    }
                    result.success(tmp.absolutePath)
                }
                catch (e: Exception) {
                    result.error("copy error", e.message, null)
                }
            }.start()
        }
    }
}

class VolumeListen {
    var onUp = fun() {}
    var onDown = fun() {}
    fun up() {
        onUp()
    }

    fun down() {
        onDown()
    }
}

// Flutter 3.41's FlutterFragment callback only handles the final press.
// Register after it so AndroidX delivers the entire gesture to one callback.
@androidx.annotation.RequiresApi(34)
class PredictiveBackFragment : FlutterFragment() {
    private val backCallback = object : OnBackPressedCallback(false) {
        private var started = false

        override fun handleOnBackStarted(backEvent: BackEventCompat) {
            val engine = flutterEngine ?: return
            engine.backGestureChannel.startBackGesture(backEvent.toBackEvent())
            started = true
        }

        override fun handleOnBackProgressed(backEvent: BackEventCompat) {
            if (started) flutterEngine?.backGestureChannel?.updateBackGestureProgress(backEvent.toBackEvent())
        }

        override fun handleOnBackCancelled() {
            if (started) flutterEngine?.backGestureChannel?.cancelBackGesture()
            started = false
        }

        override fun handleOnBackPressed() {
            if (started) {
                started = false
                flutterEngine?.backGestureChannel?.commitBackGesture()
            } else {
                this@PredictiveBackFragment.onBackPressed()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        backCallback.isEnabled = backCallbackState
        requireActivity().onBackPressedDispatcher.addCallback(this, backCallback)
    }

    override fun setFrameworkHandlesBack(frameworkHandlesBack: Boolean) {
        super.setFrameworkHandlesBack(frameworkHandlesBack)
        backCallback.isEnabled = frameworkHandlesBack
    }

    override fun popSystemNavigator(): Boolean {
        // FlutterFragment temporarily disables its own callback during dispatch.
        backCallback.isEnabled = false
        return try {
            super.popSystemNavigator()
        } finally {
            backCallback.isEnabled = backCallbackState
        }
    }
}
