package cn.overblue.two.two_probe

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MessageService : Service() {
    companion object {
        private const val messagesChannel = "two_message_alerts"
        private val posted = LinkedHashSet<String>()

        @Synchronized
        fun postMessage(context: Context, id: Int, title: String, body: String, messageId: String = ""): Boolean {
            if (messageId.isNotEmpty() && posted.contains(messageId)) return true
            val manager = context.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26) {
                if (manager.getNotificationChannel("two_messages")?.importance == NotificationManager.IMPORTANCE_NONE) return false
                // Android keeps a channel's original importance after app updates.
                manager.createNotificationChannel(NotificationChannel(messagesChannel, "新消息提醒", NotificationManager.IMPORTANCE_HIGH))
                if (manager.getNotificationChannel(messagesChannel).importance == NotificationManager.IMPORTANCE_NONE) return false
            }
            if (!manager.areNotificationsEnabled()) return false
            return try {
                manager.notify(id, notice(context, messagesChannel, title, body))
                if (messageId.isNotEmpty()) {
                    posted.add(messageId)
                    if (posted.size > 200) posted.remove(posted.first())
                }
                true
            } catch (_: SecurityException) { false }
        }

        private fun notice(context: Context, channel: String, title: String, body: String): Notification {
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel) else Notification.Builder(context)
            return builder.setSmallIcon(R.drawable.ic_two_notification).setContentTitle(title).setContentText(body)
                .setCategory(Notification.CATEGORY_MESSAGE).setPriority(Notification.PRIORITY_HIGH)
                .setContentIntent(open).setAutoCancel(channel == messagesChannel)
                .setVisibility(Notification.VISIBILITY_PRIVATE).build()
        }
    }
    private val worker = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var session = listOf<String>()
    @Volatile private var cursor = ""
    private var scheduled = false
    private val manager get() = getSystemService(NotificationManager::class.java)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel("two_connection", "后台接收", NotificationManager.IMPORTANCE_LOW))
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val next = listOf(intent?.getStringExtra("url") ?: "", intent?.getStringExtra("token") ?: "", intent?.getStringExtra("space") ?: "")
        if (next.any { it.isBlank() }) { stopSelf(); return START_NOT_STICKY }
        if (session != next) {
            if (session.getOrNull(2) != next[2]) {
                cursor = intent?.getStringExtra("read") ?: ""
                if (session.isNotEmpty()) manager.cancel(2)
            }
            session = next
        }
        val connected = notice(this, "two_connection", "TWO 正在后台接收", "可在 TWO 设置中关闭")
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, connected, ServiceInfo.FOREGROUND_SERVICE_TYPE_REMOTE_MESSAGING)
        else startForeground(1, connected)
        if (!scheduled) {
            scheduled = true
            worker.scheduleWithFixedDelay({ poll() }, 0, 10, TimeUnit.SECONDS)
        }
        return START_REDELIVER_INTENT
    }

    private fun poll() {
        val current = session
        if (current.size != 3) return
        var connection: HttpURLConnection? = null
        try {
            val address = Uri.parse(current[0].trimEnd('/') + "/api/two/notifications").buildUpon()
                .appendQueryParameter("space", current[2]).appendQueryParameter("since", cursor).build()
            connection = URL(address.toString()).openConnection() as HttpURLConnection
            connection.connectTimeout = 8000
            connection.readTimeout = 8000
            connection.setRequestProperty("Authorization", current[1])
            if (connection.responseCode in listOf(401, 403, 404)) { stopSelf(); return }
            if (connection.responseCode != 200) return
            val data = JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
            if (current != session) return
            val messages = data.getJSONArray("items")
            if (messages.length() > 0) {
                val latest = messages.getJSONObject(messages.length() - 1)
                if (!postMessage(this, 2, "TWO · ${messages.length()} 条新消息", latest.getString("body"), latest.getString("id"))) return
            }
            cursor = data.getString("cursor")
        } catch (_: Exception) {
            // Retry on the next interval after network loss or temporary server errors.
        } finally { connection?.disconnect() }
    }

    override fun onDestroy() {
        session = emptyList()
        worker.shutdownNow()
        manager.cancel(2)
        manager.cancel(3)
        super.onDestroy()
    }
}
