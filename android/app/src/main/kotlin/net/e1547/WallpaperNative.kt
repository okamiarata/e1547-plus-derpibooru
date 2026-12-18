package net.e1547

import android.app.WallpaperManager
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Build
import com.google.android.apps.muzei.api.provider.Artwork
import com.google.android.apps.muzei.api.provider.ProviderContract
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/** §653 native wallpaper state shared by MainActivity, the
 * live wallpaper service and the optional Muzei provider.
 * Dart owns the library/folders/history JSON in Flutter
 * SharedPreferences; the live service only needs the one
 * currently selected local file + appearance, mirrored here
 * so it never has to start Flutter to draw. */
object WallpaperNative {
    const val PREFS_NAME = "fluffyhoofs_wallpapers"
    const val KEY_FILE = "live_file"
    const val KEY_KIND = "live_kind"
    const val KEY_FIT = "live_fit"
    const val KEY_BLUR = "live_blur"
    const val KEY_DIM = "live_dim"

    data class LiveConfig(
        val filePath: String,
        val kind: String,
        val fit: String,
        val blur: Float,
        val dim: Float,
    )

    fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun saveLiveConfig(context: Context, args: Map<*, *>): Boolean {
        val filePath = args["filePath"] as? String ?: return false
        if (filePath.isBlank() || !File(filePath).isFile) return false
        prefs(context).edit()
            .putString(KEY_FILE, filePath)
            .putString(KEY_KIND, args["kind"] as? String ?: "image")
            .putString(KEY_FIT, args["fit"] as? String ?: "cover")
            .putFloat(KEY_BLUR, (args["blur"] as? Number)?.toFloat() ?: 0f)
            .putFloat(KEY_DIM, (args["dim"] as? Number)?.toFloat() ?: 0f)
            .apply()
        return true
    }

    fun liveConfig(context: Context): LiveConfig? {
        val prefs = prefs(context)
        val filePath = prefs.getString(KEY_FILE, null) ?: return null
        if (!File(filePath).isFile) return null
        return LiveConfig(
            filePath = filePath,
            kind = prefs.getString(KEY_KIND, "image") ?: "image",
            fit = prefs.getString(KEY_FIT, "cover") ?: "cover",
            blur = prefs.getFloat(KEY_BLUR, 0f).coerceIn(0f, 1f),
            dim = prefs.getFloat(KEY_DIM, 0f).coerceIn(0f, 0.85f),
        )
    }

    /** §668: can this device decode the video track?
     * Some e621 webm/mp4 codec variants have no decoder;
     * the service then shows the poster frame and Dart
     * says so instead of a silent black wallpaper.
     * Probe failure never blocks applying. */
    fun videoSupported(filePath: String): Boolean {
        val extractor = MediaExtractor()
        return try {
            extractor.setDataSource(filePath)
            var supported = false
            var sawVideo = false
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (!mime.startsWith("video/")) continue
                sawVideo = true
                if (MediaCodecList(MediaCodecList.REGULAR_CODECS)
                        .findDecoderForFormat(format) != null
                ) {
                    supported = true
                    break
                }
            }
            !sawVideo || supported
        } catch (e: Exception) {
            true
        } finally {
            extractor.release()
        }
    }

    fun liveComponent(context: Context): ComponentName =
        ComponentName(context, FluffyHoofsWallpaperService::class.java)

    fun isLiveActive(context: Context): Boolean = try {
        val info = WallpaperManager.getInstance(context).wallpaperInfo
        info != null &&
            info.packageName == context.packageName &&
            info.serviceName == FluffyHoofsWallpaperService::class.java.name
    } catch (e: Exception) {
        false
    }

    /** Still wallpaper with target home/lock/both, cover or
     * contain crop, blur (downscale/upscale) and dim. */
    fun setStill(context: Context, arguments: Any?): Boolean {
        val args = arguments as? Map<*, *>
        val bytes = when {
            arguments is ByteArray -> arguments
            args != null -> args["bytes"] as? ByteArray
            else -> null
        } ?: return false
        if (bytes.isEmpty()) return false
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
            ?: return false
        val target = args?.get("target") as? String ?: "both"
        val fit = args?.get("fit") as? String ?: "cover"
        val blur = (args?.get("blur") as? Number)?.toFloat() ?: 0f
        val dim = (args?.get("dim") as? Number)?.toFloat() ?: 0f
        return try {
            val manager = WallpaperManager.getInstance(context)
            val bitmap = processBitmap(context, decoded, fit, blur, dim)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                val flags = when (target) {
                    "home" -> WallpaperManager.FLAG_SYSTEM
                    "lock" -> WallpaperManager.FLAG_LOCK
                    else -> WallpaperManager.FLAG_SYSTEM or
                        WallpaperManager.FLAG_LOCK
                }
                manager.setBitmap(bitmap, null, true, flags)
            } else {
                @Suppress("DEPRECATION")
                manager.setBitmap(bitmap)
            }
            true
        } catch (e: Exception) {
            false
        }
    }

    fun processBitmap(
        context: Context,
        source: Bitmap,
        fit: String,
        blur: Float,
        dim: Float,
    ): Bitmap {
        val manager = WallpaperManager.getInstance(context)
        val metrics = context.resources.displayMetrics
        val width = manager.desiredMinimumWidth
            .takeIf { it > 0 } ?: metrics.widthPixels
        val height = manager.desiredMinimumHeight
            .takeIf { it > 0 } ?: metrics.heightPixels
        val output = Bitmap.createBitmap(
            width.coerceIn(1, 4096),
            height.coerceIn(1, 4096),
            Bitmap.Config.ARGB_8888,
        )
        val canvas = Canvas(output)
        canvas.drawColor(Color.BLACK)
        val scale = if (fit == "contain") {
            minOf(
                output.width.toFloat() / source.width,
                output.height.toFloat() / source.height,
            )
        } else {
            maxOf(
                output.width.toFloat() / source.width,
                output.height.toFloat() / source.height,
            )
        }
        val drawnWidth = source.width * scale
        val drawnHeight = source.height * scale
        val left = (output.width - drawnWidth) / 2f
        val top = (output.height - drawnHeight) / 2f
        canvas.drawBitmap(
            source,
            null,
            RectF(left, top, left + drawnWidth, top + drawnHeight),
            Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
        )
        var result = output
        if (blur > 0.01f) {
            val factor = 1f / (1f + blur.coerceIn(0f, 1f) * 24f)
            val small = Bitmap.createScaledBitmap(
                result,
                (result.width * factor).toInt().coerceAtLeast(8),
                (result.height * factor).toInt().coerceAtLeast(8),
                true,
            )
            result = Bitmap.createScaledBitmap(
                small,
                output.width,
                output.height,
                true,
            )
        }
        if (dim > 0.01f) {
            val dimCanvas = Canvas(result)
            dimCanvas.drawColor(
                Color.argb(
                    (dim.coerceIn(0f, 0.85f) * 255).toInt(),
                    0,
                    0,
                    0,
                ),
            )
        }
        return result
    }

    /** Still images of the active folder, only while the
     * optional Muzei provider is enabled in Dart state.
     * GIF/video are deliberately excluded: Muzei artwork is
     * a still JPEG/PNG (other stills are converted in the
     * provider's openFile). */
    fun muzeiArtworks(context: Context): List<Artwork> {
        val raw = context
            .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            .getString("flutter.wallpapers.v1", null)
            ?: return emptyList()
        return try {
            val state = JSONObject(raw)
            if (!state.optBoolean("muzeiEnabled", false)) {
                return emptyList()
            }
            val activeFolderId = state.optString("activeFolderId", "")
            val folders = state.optJSONArray("folders") ?: JSONArray()
            var itemIds: JSONArray? = null
            for (i in 0 until folders.length()) {
                val folder = folders.optJSONObject(i) ?: continue
                if (folder.optString("id") == activeFolderId) {
                    itemIds = folder.optJSONArray("itemIds")
                    break
                }
            }
            val items = state.optJSONArray("items") ?: JSONArray()
            val byId = mutableMapOf<String, JSONObject>()
            for (i in 0 until items.length()) {
                val item = items.optJSONObject(i) ?: continue
                byId[item.optString("id")] = item
            }
            val orderedIds = mutableListOf<String>()
            if (itemIds != null) {
                for (i in 0 until itemIds.length()) {
                    orderedIds.add(itemIds.optString(i))
                }
            } else {
                orderedIds.addAll(byId.keys)
            }
            orderedIds.mapNotNull { id ->
                val item = byId[id] ?: return@mapNotNull null
                if (item.optString("kind") != "image") {
                    return@mapNotNull null
                }
                val filePath = item.optString("filePath", "")
                val mediaUrl = item.optString("mediaUrl", "")
                val persistentUri = when {
                    filePath.isNotBlank() && File(filePath).isFile ->
                        Uri.fromFile(File(filePath))
                    mediaUrl.startsWith("http") -> Uri.parse(mediaUrl)
                    else -> return@mapNotNull null
                }
                val postUrl = item.optString("postUrl", "")
                val artist = item.optString("artist", "")
                val host = item.optString("host", "")
                Artwork(
                    title = item.optString("title", "Wallpaper"),
                    byline = listOf(artist, host)
                        .filter { it.isNotBlank() }
                        .joinToString(" · ")
                        .ifBlank { null },
                    attribution = "FluffyHoofs",
                    token = id,
                    persistentUri = persistentUri,
                    webUri = postUrl
                        .takeIf { it.startsWith("http") }
                        ?.let { Uri.parse(it) },
                    metadata = id,
                )
            }
        } catch (e: Exception) {
            emptyList()
        }
    }

    fun refreshMuzei(context: Context): Boolean = try {
        val client = ProviderContract.getProviderClient(
            context,
            FluffyHoofsMuzeiProvider::class.java,
        )
        val artworks = muzeiArtworks(context)
        if (artworks.isEmpty()) {
            context.contentResolver.delete(client.contentUri, null, null)
            true
        } else {
            client.setArtwork(artworks).isNotEmpty()
        }
    } catch (e: Exception) {
        false
    }
}
