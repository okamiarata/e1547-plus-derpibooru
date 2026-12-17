package net.e1547

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.URL

// §471/§620: system playback notification with media controls.
// A foreground service (mediaPlayback) owns a MediaSession
// and a MediaStyle notification: previous / play-pause /
// next / stop, title, artist and cover, on the lock screen
// and in the shade. Control taps forward to Flutter over
// the fluffyhoof/media_notification channel; Flutter owns
// the actual player and queue.
class PlaybackNotificationService : Service() {
    private var session: MediaSession? = null
    private var title: String = ""
    private var artist: String = ""
    private var album: String = ""
    private var playing: Boolean = false
    private var buffering: Boolean = false
    private var live: Boolean = false
    private var seekable: Boolean = false
    private var positionMs: Long = -1L
    private var durationMs: Long = -1L
    private var rate: Float = 0f
    private var hasPrevious: Boolean = false
    private var hasNext: Boolean = false
    private var artworkKey: String = ""
    private var artwork: Bitmap? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Playback",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply { description = "Now playing controls" },
            )
        }
        session = MediaSession(this, "FluffyHoofsPlayback").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = forward("play")
                override fun onPause() = forward("pause")
                override fun onSkipToNext() = forward("next")
                override fun onSkipToPrevious() = forward("previous")
                override fun onStop() = forward("stop")
                // §620: the phone's progress bar seeks the
                // real player; live streams never advertise
                // ACTION_SEEK_TO, so this only fires for
                // finite media.
                override fun onSeekTo(pos: Long) = forward("seek", pos)
                override fun onFastForward() = forward("fastForward")
                override fun onRewind() = forward("rewind")
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_UPDATE -> {
                title = intent.getStringExtra("title") ?: ""
                artist = intent.getStringExtra("artist") ?: ""
                album = intent.getStringExtra("album") ?: ""
                playing = intent.getBooleanExtra("playing", false)
                buffering = intent.getBooleanExtra("buffering", false)
                live = intent.getBooleanExtra("live", false)
                seekable = intent.getBooleanExtra("seekable", false)
                positionMs = intent.getLongExtra("positionMs", -1L)
                durationMs = intent.getLongExtra("durationMs", -1L)
                rate = intent.getFloatExtra("rate", 0f)
                hasPrevious = intent.getBooleanExtra("hasPrevious", false)
                hasNext = intent.getBooleanExtra("hasNext", false)
                val art = intent.getStringExtra("artwork") ?: ""
                if (art != artworkKey) {
                    // Never keep the previous track's cover.
                    artwork = null
                    artworkKey = art
                    if (art.isNotEmpty()) loadArtwork(art)
                }
                showNotification()
            }
            ACTION_PLAY_PAUSE -> forward("playPause")
            ACTION_NEXT -> forward("next")
            ACTION_PREVIOUS -> forward("previous")
            ACTION_STOP -> forward("stop")
            ACTION_CLEAR -> {
                session?.isActive = false
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        session?.release()
        session = null
        super.onDestroy()
    }

    private fun forward(action: String, positionMs: Long = -1L) {
        // Flutter may be gone (swiped away): then there is
        // nothing playing to control; drop the notification.
        val channel = flutterChannel
        if (channel == null) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return
        }
        channel.invokeMethod(
            "action",
            mapOf("action" to action, "positionMs" to positionMs),
        )
    }

    private fun loadArtwork(source: String) {
        Thread {
            val bitmap: Bitmap? = try {
                if (source.startsWith("http://") || source.startsWith("https://")) {
                    URL(source).openStream().use { BitmapFactory.decodeStream(it) }
                } else {
                    val file = File(source)
                    if (file.exists()) BitmapFactory.decodeFile(source) else null
                }
            } catch (e: Exception) {
                null
            }
            if (bitmap != null && artworkKey == source) {
                artwork = bitmap
                showNotification()
            }
        }.start()
    }

    private fun actionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, PlaybackNotificationService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun showNotification() {
        val mediaSession = session ?: return
        // §620: full metadata + real timestamp state.
        // Without METADATA_KEY_DURATION and a real
        // position the phone showed --:-- and a dead
        // progress bar (Okami's Lethargy shot). Live
        // radio/streaming keeps duration/position
        // unknown and no seek action: honest live, not
        // the buffered fragment as a fake track.
        mediaSession.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST, artist)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, artist)
                .putString(MediaMetadata.METADATA_KEY_ALBUM, album)
                .putString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION, album)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .apply {
                    artwork?.let {
                        putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it)
                        putBitmap(MediaMetadata.METADATA_KEY_ART, it)
                    }
                    if (artworkKey.startsWith("http://") ||
                        artworkKey.startsWith("https://")
                    ) {
                        putString(MediaMetadata.METADATA_KEY_ALBUM_ART_URI, artworkKey)
                        putString(MediaMetadata.METADATA_KEY_ART_URI, artworkKey)
                    }
                }
                .build(),
        )
        var actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_STOP
        if (hasNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        if (hasPrevious) {
            actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        }
        if (seekable) {
            actions = actions or PlaybackState.ACTION_SEEK_TO or
                PlaybackState.ACTION_FAST_FORWARD or
                PlaybackState.ACTION_REWIND
        }
        mediaSession.setPlaybackState(
            PlaybackState.Builder()
                .setState(
                    when {
                        buffering -> PlaybackState.STATE_BUFFERING
                        playing -> PlaybackState.STATE_PLAYING
                        else -> PlaybackState.STATE_PAUSED
                    },
                    if (live || positionMs < 0) {
                        PlaybackState.PLAYBACK_POSITION_UNKNOWN
                    } else {
                        positionMs
                    },
                    if (playing) rate.coerceAtLeast(0.1f) else 0f,
                    SystemClock.elapsedRealtime(),
                )
                .setActions(actions)
                .build(),
        )
        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(artist)
            .setSubText(album)
            .setContentIntent(openApp)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(playing)
            .apply {
                artwork?.let { setLargeIcon(it) }
                // §620: progress only for finite media;
                // live shows indeterminate, never a fake
                // buffered-fragment bar.
                if (seekable && durationMs > 0) {
                    setProgress(
                        durationMs.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
                        positionMs.coerceIn(0L, durationMs)
                            .coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
                        false,
                    )
                } else if (live) {
                    setProgress(0, 0, true)
                }
                // §620: prev/next only when the queue can
                // really step that way (a single song
                // showed them greyed in Okami's shot).
                if (hasPrevious) {
                    addAction(
                        Notification.Action.Builder(
                            android.R.drawable.ic_media_previous,
                            "Previous",
                            actionIntent(ACTION_PREVIOUS, 1),
                        ).build(),
                    )
                }
                addAction(
                    Notification.Action.Builder(
                        if (playing) {
                            android.R.drawable.ic_media_pause
                        } else {
                            android.R.drawable.ic_media_play
                        },
                        if (playing) "Pause" else "Play",
                        actionIntent(ACTION_PLAY_PAUSE, 2),
                    ).build(),
                )
                if (hasNext) {
                    addAction(
                        Notification.Action.Builder(
                            android.R.drawable.ic_media_next,
                            "Next",
                            actionIntent(ACTION_NEXT, 3),
                        ).build(),
                    )
                }
                addAction(
                    Notification.Action.Builder(
                        android.R.drawable.ic_menu_close_clear_cancel,
                        "Stop",
                        actionIntent(ACTION_STOP, 4),
                    ).build(),
                )
            }
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(
                        *compactActionIndices(),
                    ),
            )
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    // Compact view: previous (when present), play/pause,
    // next (when present) — indices shift with the queue.
    private fun compactActionIndices(): IntArray {
        val indices = mutableListOf<Int>()
        var index = 0
        if (hasPrevious) indices.add(index++)
        indices.add(index++)
        if (hasNext) indices.add(index)
        return indices.toIntArray()
    }

    companion object {
        const val CHANNEL_ID = "fluffyhoofs_playback"
        const val NOTIFICATION_ID = 4710
        const val ACTION_UPDATE = "net.e1547.playback.UPDATE"
        const val ACTION_CLEAR = "net.e1547.playback.CLEAR"
        const val ACTION_PLAY_PAUSE = "net.e1547.playback.PLAY_PAUSE"
        const val ACTION_NEXT = "net.e1547.playback.NEXT"
        const val ACTION_PREVIOUS = "net.e1547.playback.PREVIOUS"
        const val ACTION_STOP = "net.e1547.playback.STOP"

        // Set by MainActivity while the Flutter engine lives.
        @Volatile
        var flutterChannel: MethodChannel? = null

        fun update(
            context: Context,
            title: String,
            artist: String,
            album: String,
            playing: Boolean,
            buffering: Boolean,
            live: Boolean,
            seekable: Boolean,
            positionMs: Long,
            durationMs: Long,
            rate: Float,
            hasPrevious: Boolean,
            hasNext: Boolean,
            artwork: String,
        ) {
            val intent = Intent(context, PlaybackNotificationService::class.java).apply {
                action = ACTION_UPDATE
                putExtra("title", title)
                putExtra("artist", artist)
                putExtra("album", album)
                putExtra("playing", playing)
                putExtra("buffering", buffering)
                putExtra("live", live)
                putExtra("seekable", seekable)
                putExtra("positionMs", positionMs)
                putExtra("durationMs", durationMs)
                putExtra("rate", rate)
                putExtra("hasPrevious", hasPrevious)
                putExtra("hasNext", hasNext)
                putExtra("artwork", artwork)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun clear(context: Context) {
            val intent = Intent(context, PlaybackNotificationService::class.java).apply {
                action = ACTION_CLEAR
            }
            try {
                context.startService(intent)
            } catch (e: Exception) {
                // Not running: nothing to clear.
            }
        }
    }
}
