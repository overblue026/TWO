package cn.overblue.two.two_probe

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Environment
import android.os.Build
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class AttachmentSaver(private val activity: FlutterActivity) {
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var selected: Uri? = null
    private var writing = false
    @Volatile private var connection: HttpURLConnection? = null
    @Volatile private var closed = false

    fun choose(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null || selected != null) {
            result.error("save_busy", "请先完成当前保存操作", null)
            return
        }
        val name = fileName(call)
        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime
            putExtra(Intent.EXTRA_TITLE, name)
        }
        val target = activity.packageManager.resolveActivity(intent, 0)?.activityInfo
        if (target == null || target.packageName == "com.google.android.wearable.frameworkpackagestubs") {
            result.error("file_picker_unavailable", "系统未提供文件管理器", null)
            return
        }
        try {
            pending = result
            activity.startActivityForResult(intent, 901)
        } catch (_: Exception) {
            pending = null
            result.error("file_picker_unavailable", "无法打开文件管理器", null)
        }
    }

    fun onActivityResult(code: Int, status: Int, data: Intent?) {
        if (code != 901) return
        val reply = pending ?: return
        pending = null
        selected = if (status == Activity.RESULT_OK) data?.data else null
        reply.success(selected?.toString())
    }

    private fun directory(raw: String): String {
        val parts = raw.trim('/').split('/')
        require(parts.first() in listOf("Download", "Documents"))
        require(parts.none { it.isEmpty() || it == "." || it == ".." || '\\' in it || '\u0000' in it })
        return parts.joinToString("/") + "/"
    }

    private fun fileName(call: MethodCall): String =
        (call.argument<String>("name") ?: "attachment").substringAfterLast('/').substringAfterLast('\\')
            .takeIf { it.isNotBlank() && it != "." && it != ".." } ?: "attachment"

    fun folders(call: MethodCall, result: MethodChannel.Result) {
        val path = try { directory(call.argument<String>("directory") ?: "") } catch (_: Exception) {
            result.error("invalid_directory", "保存位置无效", null)
            return
        }
        worker.execute {
            val names = sortedSetOf<String>()
            val root = File(Environment.getExternalStorageDirectory(), path)
            try {
                root.listFiles()?.filter { it.isDirectory && !it.name.startsWith(".") }?.forEach { names.add(it.name) }
            } catch (_: SecurityException) { }
            // Scoped storage may only expose this app's existing document folders.
            try {
                if (Build.VERSION.SDK_INT >= 29) activity.contentResolver.query(MediaStore.Files.getContentUri("external"),
                    arrayOf(MediaStore.MediaColumns.RELATIVE_PATH), null, null, null)?.use { rows ->
                    while (rows.moveToNext()) {
                        val relative = rows.getString(0) ?: continue
                        if (relative.startsWith(path)) {
                            val child = relative.removePrefix(path).substringBefore('/')
                            if (child.isNotEmpty()) names.add(child)
                        }
                    }
                }
            } catch (_: SecurityException) { }
            activity.runOnUiThread { result.success(names.toList()) }
        }
    }

    private fun deleteCreated(uri: Uri) {
        try {
            if (DocumentsContract.isDocumentUri(activity, uri)) {
                DocumentsContract.deleteDocument(activity.contentResolver, uri)
            } else activity.contentResolver.delete(uri, null, null)
        } catch (_: Exception) { }
    }

    fun discard(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("save_busy", "保存正在进行", null)
            return
        }
        val uri = selected
        selected = null
        worker.execute {
            if (uri != null) deleteCreated(uri)
            activity.runOnUiThread { result.success(true) }
        }
    }

    fun save(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("save_busy", "保存正在进行", null)
            return
        }
        val address = call.argument<String>("url") ?: ""
        val uri = Uri.parse(address)
        val path = call.argument<String>("directory")
        val destination = call.argument<String>("destination")
        try {
            require(uri.scheme == "https" && !uri.host.isNullOrBlank())
            if (path == null) require(selected != null && selected.toString() == destination)
            else {
                require(Build.VERSION.SDK_INT >= 29)
                directory(path)
            }
        } catch (_: Exception) {
            result.error("invalid_destination", "保存位置或下载地址无效", null)
            return
        }
        val name = fileName(call)
        val destinationUri = selected
        pending = result
        writing = true
        worker.execute {
            var target = destinationUri
            var succeeded = false
            try {
                if (closed) throw IOException("Activity closed")
                val managed = path != null
                if (managed) {
                    val values = ContentValues().apply {
                        put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                        put(MediaStore.MediaColumns.RELATIVE_PATH, directory(path!!))
                        put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                        put(MediaStore.MediaColumns.IS_PENDING, 1)
                    }
                    target = activity.contentResolver.insert(MediaStore.Files.getContentUri("external"), values)
                }
                val outputUri = target ?: throw IOException("No destination")
                val download = URL(address).openConnection() as HttpURLConnection
                connection = download
                download.connectTimeout = 15000
                download.readTimeout = 30000
                if (closed || download.responseCode != 200) throw IOException("Download unavailable")
                download.inputStream.use { input ->
                    activity.contentResolver.openOutputStream(outputUri, "w")?.use { output ->
                        val written = input.copyTo(output)
                        if (closed || (download.contentLengthLong >= 0 && written != download.contentLengthLong)) {
                            throw IOException("Incomplete download")
                        }
                    } ?: throw IOException("Cannot write selected file")
                }
                if (managed) {
                    val updated = activity.contentResolver.update(outputUri, ContentValues().apply {
                        put(MediaStore.MediaColumns.IS_PENDING, 0)
                    }, null, null)
                    if (updated != 1) throw IOException("Cannot publish saved file")
                }
                succeeded = true
            } catch (_: Exception) {
                target?.let { deleteCreated(it) }
            } finally {
                connection?.disconnect()
                connection = null
                activity.runOnUiThread {
                    selected = null
                    writing = false
                    val reply = pending
                    pending = null
                    if (!closed) {
                        if (succeeded) reply?.success(true)
                        else reply?.error("save_failed", "文件未能保存，请重试", null)
                    }
                }
            }
        }
    }

    fun close() {
        closed = true
        connection?.disconnect()
        val uri = if (writing) null else selected
        selected = null
        pending = null
        if (uri != null) worker.execute { deleteCreated(uri) }
        worker.shutdown()
    }
}
