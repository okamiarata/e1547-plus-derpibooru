package net.e1547

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.google.android.apps.muzei.api.provider.Artwork
import com.google.android.apps.muzei.api.provider.MuzeiArtProvider
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream

/** §653 optional Muzei provider: still images from the
 * active Wallpapers folder. Muzei controls order/advance;
 * GIF/video stay in FluffyHoofs' own live wallpaper. */
class FluffyHoofsMuzeiProvider : MuzeiArtProvider() {
    override fun onLoadRequested(initial: Boolean) {
        val context = requireNotNull(context)
        val artworks = WallpaperNative.muzeiArtworks(context)
        if (artworks.isEmpty()) {
            context.contentResolver.delete(contentUri, null, null)
        } else {
            setArtwork(artworks)
        }
    }

    override fun openFile(artwork: Artwork): InputStream {
        val uri = artwork.persistentUri
            ?: throw IOException("Wallpaper has no image URI")
        if (uri.scheme != "file") {
            return super.openFile(artwork)
        }
        val file = File(requireNotNull(uri.path))
        if (!file.isFile) {
            throw IOException("Wallpaper file is missing")
        }
        val ext = file.extension.lowercase()
        if (ext == "jpg" || ext == "jpeg" || ext == "png") {
            return FileInputStream(file)
        }
        // Muzei artwork must resolve to JPEG/PNG: convert
        // WebP/BMP/AVIF stills on the way out.
        val bitmap = BitmapFactory.decodeFile(file.absolutePath)
            ?: throw IOException("Wallpaper image cannot be decoded")
        val output = ByteArrayOutputStream()
        if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
            throw IOException("Wallpaper image cannot be converted")
        }
        return ByteArrayInputStream(output.toByteArray())
    }
}
