package com.harsh.scan_keepalive

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder

/**
 * Foreground service whose only job is to keep the app process running (and
 * not frozen) while the on-device scan continues in Dart. It does no work of
 * its own and never touches photos.
 */
class ScanService : Service() {
    companion object {
        const val CHANNEL_ID = "scan_progress"
        const val NOTIFICATION_ID = 4711
        const val ACTION_STOP = "com.harsh.scan_keepalive.STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        /** Called on the main thread when the user taps "Stop" in the notification. */
        var onStopRequested: (() -> Unit)? = null

        fun ensureChannel(context: Context) {
            val nm = context.getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(CHANNEL_ID, "Scan progress", NotificationManager.IMPORTANCE_LOW)
                ch.description = "Shows progress while Photo Cleaner scans your photos on this phone."
                ch.setShowBadge(false)
                nm.createNotificationChannel(ch)
            }
        }

        fun build(context: Context, title: String, text: String, done: Int, total: Int): Notification {
            ensureChannel(context)
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val open = PendingIntent.getActivity(
                context, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val stop = PendingIntent.getService(
                context, 1, Intent(context, ScanService::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val b = Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .setContentTitle(title)
                .setContentText(text)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(open)
                .addAction(Notification.Action.Builder(null, "Stop", stop).build())
            if (total > 0) b.setProgress(total, done.coerceIn(0, total), false) else b.setProgress(0, 0, true)
            return b.build()
        }

        fun update(context: Context, title: String, text: String, done: Int, total: Int) {
            val nm = context.getSystemService(NotificationManager::class.java)
            nm.notify(NOTIFICATION_ID, build(context, title, text, done, total))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            onStopRequested?.invoke()
            return START_NOT_STICKY
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: "Scanning photos"
        val text = intent?.getStringExtra(EXTRA_TEXT) ?: "Everything stays on this phone"
        startForeground(
            NOTIFICATION_ID,
            build(this, title, text, 0, 0),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
        )
        return START_NOT_STICKY
    }

    // Android 15+: dataSync services get a time limit; stop cleanly when reached.
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
