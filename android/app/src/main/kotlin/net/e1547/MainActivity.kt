package net.e1547

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.Bitmap
import android.app.WallpaperManager
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import java.io.ByteArrayOutputStream
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.util.Base64
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var shareChannel: MethodChannel? = null
    private var initialSharedText: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialSharedText = sharedText(intent)
        shareChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fluffyhoof/share",
        )
        shareChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialSharedText" -> {
                    result.success(initialSharedText)
                    initialSharedText = null
                }
                else -> result.notImplemented()
            }
        }
        // §362/§363 appearance + pinned source shortcuts.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fluffyhoof/appearance",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setLauncherIcon" -> {
                    result.success(setLauncherIcon(call.arguments as? String))
                }
                "requestPinnedShortcut" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(
                        requestPinnedShortcut(
                            id = args?.get("id") as? String,
                            label = args?.get("label") as? String,
                            longLabel = args?.get("longLabel") as? String,
                            uri = args?.get("uri") as? String,
                            iconBase64 = args?.get("iconBase64") as? String,
                        ),
                    )
                }
                // §399/§653 Set as background: bytes, or a map
                // with target home/lock/both, fit, blur, dim.
                "setWallpaper" -> {
                    result.success(WallpaperNative.setStill(this, call.arguments))
                }
                // §653 live wallpaper: save the selected local
                // file for the service. If FluffyHoofs is already
                // the live wallpaper it updates in place; else
                // Android's picker asks the user to confirm and
                // chooses home/lock there.
                "setLiveWallpaper" -> {
                    val args = call.arguments as? Map<*, *>
                    val saved = args != null &&
                        WallpaperNative.saveLiveConfig(this, args)
                    val videoSupported = if (
                        args?.get("kind") == "video"
                    ) {
                        WallpaperNative.videoSupported(
                            args["filePath"] as? String ?: "",
                        )
                    } else {
                        true
                    }
                    if (!saved) {
                        result.success(
                            mapOf(
                                "success" to false,
                                "active" to false,
                                "pickerOpened" to false,
                                "videoSupported" to videoSupported,
                            ),
                        )
                    } else if (WallpaperNative.isLiveActive(this)) {
                        result.success(
                            mapOf(
                                "success" to true,
                                "active" to true,
                                "pickerOpened" to false,
                                "videoSupported" to videoSupported,
                            ),
                        )
                    } else {
                        val opened = try {
                            val intent = Intent(
                                WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER,
                            ).putExtra(
                                WallpaperManager.EXTRA_LIVE_WALLPAPER_COMPONENT,
                                WallpaperNative.liveComponent(this),
                            )
                            startActivity(intent)
                            true
                        } catch (e: Exception) {
                            false
                        }
                        result.success(
                            mapOf(
                                "success" to false,
                                "active" to false,
                                "pickerOpened" to opened,
                                "videoSupported" to videoSupported,
                            ),
                        )
                    }
                }
                // §653 optional Muzei provider refresh.
                "refreshMuzei" -> {
                    var refreshed = false
                    val worker = Thread {
                        refreshed = WallpaperNative.refreshMuzei(this)
                    }
                    worker.start()
                    worker.join(10_000)
                    result.success(refreshed)
                }
                else -> result.notImplemented()
            }
        }
        // §471 system playback notification: Flutter sends
        // update/clear, notification controls come back as
        // "action" calls on the same channel.
        val mediaChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fluffyhoof/media_notification",
        )
        PlaybackNotificationService.flutterChannel = mediaChannel
        mediaChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val args = call.arguments as? Map<*, *>
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(
                            android.Manifest.permission.POST_NOTIFICATIONS,
                        ) != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(
                            arrayOf(
                                android.Manifest.permission.POST_NOTIFICATIONS,
                            ),
                            471,
                        )
                    }
                    PlaybackNotificationService.update(
                        this,
                        title = args?.get("title") as? String ?: "",
                        artist = args?.get("artist") as? String ?: "",
                        album = args?.get("album") as? String ?: "",
                        playing = args?.get("playing") as? Boolean ?: false,
                        buffering = args?.get("buffering") as? Boolean ?: false,
                        live = args?.get("live") as? Boolean ?: false,
                        seekable = args?.get("seekable") as? Boolean ?: false,
                        positionMs = (args?.get("positionMs") as? Number)
                            ?.toLong() ?: -1L,
                        durationMs = (args?.get("durationMs") as? Number)
                            ?.toLong() ?: -1L,
                        rate = (args?.get("rate") as? Number)
                            ?.toFloat() ?: 0f,
                        hasPrevious = args?.get("hasPrevious") as? Boolean
                            ?: false,
                        hasNext = args?.get("hasNext") as? Boolean ?: false,
                        artwork = args?.get("artwork") as? String ?: "",
                    )
                    result.success(true)
                }
                "clear" -> {
                    PlaybackNotificationService.clear(this)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        // §365 embedded cover / video frame fallback.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "fluffyhoof/media_cover",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "extract" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(
                        extractMediaCover(
                            args?.get("path") as? String,
                            args?.get("video") as? Boolean ?: false,
                        ),
                    )
                }
                else -> result.notImplemented()
            }
        }
    }

    // MediaMetadataRetriever knows containers the pure-Dart
    // parser does not (MKV attachments, ASF, odd MP4s) and
    // can grab a useful video frame when there is no
    // embedded picture. Runs off the UI thread via a plain
    // thread; failures are a quiet null.
    private fun extractMediaCover(path: String?, video: Boolean): ByteArray? {
        if (path.isNullOrBlank()) return null
        var output: ByteArray? = null
        val worker = Thread {
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(path)
                output = retriever.embeddedPicture
                if (output == null && video) {
                    // First useful frame: try 1s, then start,
                    // skipping near-black frames when possible.
                    var best: Bitmap? = null
                    var bestScore = -1.0
                    for (atUs in longArrayOf(1_000_000, 3_000_000, 0)) {
                        val frame = retriever.getFrameAtTime(
                            atUs,
                            MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        ) ?: continue
                        val small = Bitmap.createScaledBitmap(frame, 32, 32, true)
                        var sum = 0.0
                        for (x in 0 until 32) {
                            for (y in 0 until 32) {
                                val pixel = small.getPixel(x, y)
                                sum += ((pixel shr 16) and 0xFF) +
                                    ((pixel shr 8) and 0xFF) +
                                    (pixel and 0xFF)
                            }
                        }
                        val score = sum / (32 * 32 * 3)
                        if (score > bestScore) {
                            bestScore = score
                            best = frame
                        }
                        if (score > 24) break
                    }
                    val frame = best
                    if (frame != null) {
                        val scaled = if (frame.width > 1024) {
                            Bitmap.createScaledBitmap(
                                frame,
                                1024,
                                (frame.height * 1024 / frame.width).coerceAtLeast(1),
                                true,
                            )
                        } else {
                            frame
                        }
                        val stream = ByteArrayOutputStream()
                        scaled.compress(Bitmap.CompressFormat.JPEG, 88, stream)
                        output = stream.toByteArray()
                    }
                }
            } catch (e: Exception) {
                output = null
            } finally {
                try {
                    retriever.release()
                } catch (e: Exception) {
                    // Nothing to release cleanly; ignore.
                }
            }
        }
        worker.start()
        worker.join(20_000)
        return output
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        sharedText(intent)?.let { text ->
            shareChannel?.invokeMethod("sharedText", text)
        }
    }

    private fun sharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        if (intent.type != "text/plain") return null
        return intent.getStringExtra(Intent.EXTRA_TEXT)
    }

    // §362: Android only switches between activity-aliases
    // shipped in the APK. Enable the chosen one first, then
    // disable the rest, without killing the running app or
    // touching the package/data.
    private fun setLauncherIcon(choice: String?): Boolean {
        val aliases = mapOf(
            "default" to "LauncherDefault",
            "paw" to "LauncherPaw",
            "heart" to "LauncherHeart",
            "star" to "LauncherStar",
            "moon" to "LauncherMoon",
            "custom" to "LauncherDefault",
        )
        val selected = aliases[choice] ?: "LauncherDefault"
        return try {
            val pm = packageManager
            pm.setComponentEnabledSetting(
                ComponentName(this, "$packageName.$selected"),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for (alias in aliases.values.toSet()) {
                if (alias == selected) continue
                pm.setComponentEnabledSetting(
                    ComponentName(this, "$packageName.$alias"),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    // §363: pinned shortcut to one Gallery source/account.
    private fun requestPinnedShortcut(
        id: String?,
        label: String?,
        longLabel: String?,
        uri: String?,
        iconBase64: String?,
    ): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        if (id.isNullOrBlank() || label.isNullOrBlank() || uri.isNullOrBlank()) {
            return false
        }
        return try {
            val manager = getSystemService(ShortcutManager::class.java)
                ?: return false
            if (!manager.isRequestPinShortcutSupported) return false
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uri)).apply {
                setPackage(packageName)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
            }
            val info = ShortcutInfo.Builder(this, id)
                .setShortLabel(label.take(25))
                .setLongLabel((longLabel ?: label).take(50))
                .setIcon(shortcutIcon(iconBase64))
                .setIntent(intent)
                .build()
            manager.requestPinShortcut(info, null)
        } catch (e: Exception) {
            false
        }
    }

    private fun shortcutIcon(iconBase64: String?): Icon {
        if (!iconBase64.isNullOrBlank()) {
            try {
                val bytes = Base64.decode(iconBase64, Base64.DEFAULT)
                val bitmap: Bitmap? =
                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                if (bitmap != null) {
                    val scaled =
                        Bitmap.createScaledBitmap(bitmap, 192, 192, true)
                    return Icon.createWithBitmap(scaled)
                }
            } catch (e: Exception) {
                // Fall through to the app icon.
            }
        }
        return Icon.createWithResource(this, R.mipmap.ic_launcher)
    }

    // This is a hack to prevent media_kit from hard-crashing the app
    override fun finishAfterTransition() {
        moveTaskToBack(true)
    }
}
