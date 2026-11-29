package cn.overblue.two.two_probe

import android.content.Intent
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.graphics.Paint
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val attachmentSaver = AttachmentSaver(this)
    private var pendingPermission: (() -> Unit)? = null
    private var permissionResult: MethodChannel.Result? = null
    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 701) {
            if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) pendingPermission?.invoke()
            else permissionResult?.success(false)
            pendingPermission = null
            permissionResult = null
        }
    }
    override fun onActivityResult(code: Int, status: Int, data: Intent?) {
        super.onActivityResult(code, status, data)
        attachmentSaver.onActivityResult(code, status, data)
    }

    override fun onDestroy() {
        attachmentSaver.close()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "two/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "voiceAwake" -> {
                        if (call.arguments == true) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    "chooseAttachmentDestination" -> { attachmentSaver.choose(call, result); return@setMethodCallHandler }
                    "listAttachmentFolders" -> { attachmentSaver.folders(call, result); return@setMethodCallHandler }
                    "discardAttachmentDestination" -> { attachmentSaver.discard(result); return@setMethodCallHandler }
                    "saveAttachment" -> { attachmentSaver.save(call, result); return@setMethodCallHandler }
                }
                if (call.method == "showMessage") {
                    result.success(MessageService.postMessage(this, 2, "TWO · 新消息", call.argument<String>("body") ?: "打开 TWO 查看聊天", call.argument<String>("id") ?: ""))
                    return@setMethodCallHandler
                }
                if (call.method == "testNotification") {
                    result.success(MessageService.postMessage(this, 3, "TWO 通知测试", "这台设备可以显示 TWO 的通知。"))
                    return@setMethodCallHandler
                }
                if (call.method == "notifications") {
                    val enabled = call.argument<Boolean>("enabled") == true
                    val intent = Intent(this, MessageService::class.java)
                    if (!enabled) { stopService(intent); result.success(true); return@setMethodCallHandler }
                    val start = {
                        intent.putExtra("url", call.argument<String>("url"))
                        intent.putExtra("token", call.argument<String>("token"))
                        intent.putExtra("space", call.argument<String>("space"))
                        intent.putExtra("read", call.argument<String>("read"))
                        try {
                            val allowed = getSystemService(NotificationManager::class.java).areNotificationsEnabled()
                            if (allowed) {
                                if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                            } else stopService(intent)
                            result.success(allowed)
                        } catch (_: Exception) { result.success(false) }
                    }
                    if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS") != PackageManager.PERMISSION_GRANTED) {
                        if (call.argument<Boolean>("request") == true && permissionResult == null) {
                            pendingPermission = start
                            permissionResult = result
                            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 701)
                        } else result.success(false)
                    } else start()
                    return@setMethodCallHandler
                }
                if (call.method == "hasGlyph") {
                    result.success((call.arguments as? String)?.let { Paint().hasGlyph(it) } ?: false)
                    return@setMethodCallHandler
                }
                if (call.method != "getDeviceInfo") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                result.success(
                    mapOf(
                        "isWatch" to packageManager.hasSystemFeature(PackageManager.FEATURE_WATCH),
                        "isRound" to resources.configuration.isScreenRound,
                        "api" to Build.VERSION.SDK_INT,
                        "abis" to Build.SUPPORTED_ABIS.joinToString(", "),
                        "model" to Build.MODEL,
                    ),
                )
            }
    }
}
