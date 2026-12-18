package net.e1547

import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Movie
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.graphics.drawable.AnimatedImageDrawable
import android.graphics.drawable.Drawable
import android.media.AudioAttributes
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.service.wallpaper.WallpaperService
import android.view.Surface
import android.view.SurfaceHolder
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/** §653/§668 FluffyHoofs live wallpaper: still/GIF drawn on the
 * wallpaper canvas, video through MediaPlayer + an OpenGL
 * external texture so crop/contain, blur and dim apply.
 * Always muted and looping; playback/drawing pause when
 * the wallpaper is not visible (including screen off), and
 * the player/GL resources are released with the surface. */
class FluffyHoofsWallpaperService : WallpaperService() {
    override fun onCreateEngine(): Engine = WallpaperEngine()

    private inner class WallpaperEngine : Engine() {
        private val handler = Handler(Looper.getMainLooper())
        private var visible = false
        private var surfaceReady = false
        private var surfaceWidth = 0
        private var surfaceHeight = 0
        private var config: WallpaperNative.LiveConfig? = null

        private var bitmap: Bitmap? = null
        private var animatedDrawable: AnimatedImageDrawable? = null
        private var movie: Movie? = null
        private var movieStartedAt = 0L

        private var mediaPlayer: MediaPlayer? = null
        private var playerSurface: Surface? = null
        private var videoPrepared = false
        private var videoFailed = false
        private var videoFrameAvailable = false
        private var directVideo = false
        private var videoSwapFailures = 0
        private var videoWidth = 0
        private var videoHeight = 0
        private val gl = GlVideoRenderer()

        private val prefsListener =
            SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
                handler.post { reloadConfig(force = true) }
            }

        private val movieFrame = object : Runnable {
            override fun run() {
                if (!visible || movie == null) return
                drawFrame()
                handler.postDelayed(this, 40L)
            }
        }

        override fun onCreate(surfaceHolder: SurfaceHolder) {
            super.onCreate(surfaceHolder)
            WallpaperNative.prefs(this@FluffyHoofsWallpaperService)
                .registerOnSharedPreferenceChangeListener(prefsListener)
        }

        override fun onSurfaceCreated(holder: SurfaceHolder) {
            super.onSurfaceCreated(holder)
            surfaceReady = true
            // §668: onSurfaceChanged may arrive after the
            // player is created; seed real dimensions now so
            // EGL never starts on a 0x0 surface (black video).
            surfaceWidth = holder.surfaceFrame.width()
            surfaceHeight = holder.surfaceFrame.height()
            reloadConfig(force = true)
            startMedia()
            drawFrame()
        }

        override fun onSurfaceChanged(
            holder: SurfaceHolder,
            format: Int,
            width: Int,
            height: Int,
        ) {
            super.onSurfaceChanged(holder, format, width, height)
            surfaceWidth = width
            surfaceHeight = height
            gl.resize(width, height)
            if (config?.kind == "video" && !videoFailed) {
                if (visible) startMedia()
                if (videoFrameAvailable) drawVideo()
            } else {
                drawFrame()
            }
        }

        override fun onSurfaceDestroyed(holder: SurfaceHolder) {
            surfaceReady = false
            pauseMedia()
            releaseVideo()
            super.onSurfaceDestroyed(holder)
        }

        override fun onVisibilityChanged(isVisible: Boolean) {
            visible = isVisible
            if (visible) {
                reloadConfig(force = false)
                startMedia()
                drawFrame()
            } else {
                pauseMedia()
            }
        }

        override fun onDestroy() {
            WallpaperNative.prefs(this@FluffyHoofsWallpaperService)
                .unregisterOnSharedPreferenceChangeListener(prefsListener)
            handler.removeCallbacks(movieFrame)
            pauseMedia()
            releaseVideo()
            animatedDrawable?.stop()
            animatedDrawable = null
            movie = null
            bitmap = null
            super.onDestroy()
        }

        private fun reloadConfig(force: Boolean) {
            val next = WallpaperNative.liveConfig(
                this@FluffyHoofsWallpaperService,
            )
            if (!force && next == config) return
            if (next == config && !videoFailed &&
                (bitmap != null || animatedDrawable != null ||
                    movie != null || mediaPlayer != null)
            ) {
                // Reapply/rotate in place: healthy media keeps
                // playing; a failed video falls through and
                // retries instead of staying black.
                if (visible) startMedia()
                if (videoFrameAvailable) drawVideo()
                return
            }
            config = next
            pauseMedia()
            releaseVideo()
            animatedDrawable?.stop()
            animatedDrawable = null
            movie = null
            bitmap = null
            videoFailed = false
            videoFrameAvailable = false
            directVideo = false
            videoSwapFailures = 0
            if (next == null) {
                drawFrame()
                return
            }
            when (next.kind) {
                "video" -> loadVideo(next)
                "gif" -> loadGif(next)
                else -> bitmap = BitmapFactory.decodeFile(next.filePath)
            }
            if (visible) startMedia()
            drawFrame()
        }

        private fun loadGif(next: WallpaperNative.LiveConfig) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                try {
                    val source = ImageDecoder.createSource(File(next.filePath))
                    val drawable = ImageDecoder.decodeDrawable(source)
                    if (drawable is AnimatedImageDrawable) {
                        drawable.repeatCount =
                            AnimatedImageDrawable.REPEAT_INFINITE
                        drawable.callback = object : Drawable.Callback {
                            override fun invalidateDrawable(who: Drawable) {
                                if (visible) drawFrame()
                            }

                            override fun scheduleDrawable(
                                who: Drawable,
                                what: Runnable,
                                `when`: Long,
                            ) {
                                handler.postAtTime(what, `when`)
                            }

                            override fun unscheduleDrawable(
                                who: Drawable,
                                what: Runnable,
                            ) {
                                handler.removeCallbacks(what)
                            }
                        }
                        animatedDrawable = drawable
                        return
                    }
                } catch (e: Exception) {
                    // Fall through to Movie / first frame.
                }
            }
            try {
                @Suppress("DEPRECATION")
                movie = Movie.decodeStream(FileInputStream(next.filePath))
            } catch (e: Exception) {
                movie = null
            }
            if (movie == null) {
                bitmap = BitmapFactory.decodeFile(next.filePath)
            }
        }

        private fun loadVideo(next: WallpaperNative.LiveConfig) {
            if (!surfaceReady) return
            try {
                // §668: never lockCanvas() over the EGL surface
                // (that posted a black frame and could starve
                // the GL swap). GL owns the surface while video
                // is healthy; Canvas only returns for the
                // poster fallback after a real failure.
                val glReady = surfaceWidth > 0 && surfaceHeight > 0 &&
                    gl.create(surfaceHolder.surface, surfaceWidth, surfaceHeight)
                directVideo = !glReady
                val player = MediaPlayer()
                mediaPlayer = player
                videoPrepared = false
                FileInputStream(next.filePath).use { input ->
                    player.setDataSource(input.fd)
                }
                player.isLooping = true
                player.setVolume(0f, 0f)
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build(),
                )
                player.setVideoScalingMode(
                    if (next.fit == "contain") {
                        MediaPlayer.VIDEO_SCALING_MODE_SCALE_TO_FIT
                    } else {
                        MediaPlayer.VIDEO_SCALING_MODE_SCALE_TO_FIT_WITH_CROPPING
                    },
                )
                if (directVideo) {
                    // GL unavailable: MediaPlayer renders
                    // straight to the wallpaper surface with
                    // crop/contain scaling instead of black.
                    player.setSurface(surfaceHolder.surface)
                } else {
                    val texture = gl.surfaceTexture
                    if (texture == null) {
                        directVideo = true
                        player.setSurface(surfaceHolder.surface)
                    } else {
                        texture.setOnFrameAvailableListener(
                            {
                                handler.post {
                                    videoFrameAvailable = true
                                    if (visible) drawVideo()
                                }
                            },
                            handler,
                        )
                        val surface = Surface(texture)
                        playerSurface = surface
                        player.setSurface(surface)
                    }
                }
                player.setOnVideoSizeChangedListener { _, width, height ->
                    if (width > 0 && height > 0) {
                        videoWidth = width
                        videoHeight = height
                        gl.setVideoSize(width, height)
                        if (visible && videoFrameAvailable) drawVideo()
                    }
                }
                player.setOnPreparedListener { prepared ->
                    videoPrepared = true
                    videoWidth = prepared.videoWidth
                    videoHeight = prepared.videoHeight
                    if (videoWidth > 0 && videoHeight > 0) {
                        gl.setVideoSize(videoWidth, videoHeight)
                    }
                    if (visible) {
                        try {
                            prepared.start()
                        } catch (e: Exception) {
                            showVideoPoster(next)
                        }
                    }
                }
                player.setOnInfoListener { _, what, _ ->
                    if (what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START) {
                        videoFrameAvailable = true
                        if (visible) drawVideo()
                    }
                    true
                }
                player.setOnErrorListener { _, _, _ ->
                    // Unsupported codec/container (some e621
                    // webm/mp4 variants): poster, not black.
                    showVideoPoster(next)
                    true
                }
                player.prepareAsync()
            } catch (e: Exception) {
                showVideoPoster(next)
            }
        }

        private fun showVideoPoster(next: WallpaperNative.LiveConfig) {
            releaseVideo()
            videoFailed = true
            videoFrameAvailable = false
            bitmap = try {
                val retriever = MediaMetadataRetriever()
                try {
                    retriever.setDataSource(next.filePath)
                    retriever.getFrameAtTime(
                        0L,
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    ) ?: retriever.frameAtTime
                } finally {
                    retriever.release()
                }
            } catch (e: Exception) {
                null
            }
            if (visible) drawFrame()
        }

        private fun drawVideo() {
            val current = config ?: return
            if (current.kind != "video" || videoFailed || directVideo) return
            if (!visible || !surfaceReady) return
            if (gl.draw(
                    videoWidth,
                    videoHeight,
                    current.fit,
                    current.blur,
                    current.dim,
                )
            ) {
                videoSwapFailures = 0
            } else if (++videoSwapFailures >= 3) {
                // Repeated EGL swap failure: poster instead
                // of a silent black wallpaper.
                showVideoPoster(current)
            }
        }

        private fun startMedia() {
            if (!visible) return
            animatedDrawable?.start()
            if (movie != null) {
                if (movieStartedAt == 0L) {
                    movieStartedAt = SystemClock.uptimeMillis()
                }
                handler.removeCallbacks(movieFrame)
                handler.post(movieFrame)
            }
            if (videoPrepared && !videoFailed) {
                try {
                    mediaPlayer?.start()
                } catch (e: Exception) {
                    // Prepared/surface race; next visibility retries.
                }
                if (videoFrameAvailable) drawVideo()
            }
        }

        private fun pauseMedia() {
            animatedDrawable?.stop()
            handler.removeCallbacks(movieFrame)
            movieStartedAt = 0L
            try {
                if (videoPrepared && mediaPlayer?.isPlaying == true) {
                    mediaPlayer?.pause()
                }
            } catch (e: Exception) {
                // Player already released.
            }
        }

        private fun releaseVideo() {
            try {
                mediaPlayer?.stop()
            } catch (e: Exception) {
                // Not started.
            }
            mediaPlayer?.release()
            mediaPlayer = null
            playerSurface?.release()
            playerSurface = null
            videoPrepared = false
            directVideo = false
            gl.release()
        }

        private fun destRect(sourceWidth: Int, sourceHeight: Int): Rect {
            val fit = config?.fit ?: "cover"
            val scale = if (fit == "contain") {
                minOf(
                    surfaceWidth.toFloat() / sourceWidth,
                    surfaceHeight.toFloat() / sourceHeight,
                )
            } else {
                maxOf(
                    surfaceWidth.toFloat() / sourceWidth,
                    surfaceHeight.toFloat() / sourceHeight,
                )
            }
            val width = (sourceWidth * scale).toInt().coerceAtLeast(1)
            val height = (sourceHeight * scale).toInt().coerceAtLeast(1)
            val left = (surfaceWidth - width) / 2
            val top = (surfaceHeight - height) / 2
            return Rect(left, top, left + width, top + height)
        }

        private fun drawFrame() {
            if (!surfaceReady || surfaceWidth <= 0 || surfaceHeight <= 0) {
                return
            }
            // §668: healthy video owns the surface through
            // EGL/MediaPlayer; Canvas black frames must not
            // cover it. Poster fallback (videoFailed) draws.
            if (config?.kind == "video" && !videoFailed) return
            val holder = surfaceHolder
            var canvas: Canvas? = null
            try {
                canvas = holder.lockCanvas() ?: return
                canvas.drawColor(Color.BLACK)
                val current = config
                if (current != null) {
                    drawContent(canvas, current)
                    if (current.dim > 0.01f) {
                        canvas.drawColor(
                            Color.argb(
                                (current.dim * 255).toInt(),
                                0,
                                0,
                                0,
                            ),
                        )
                    }
                }
            } catch (e: Exception) {
                // Surface went away mid-draw.
            } finally {
                if (canvas != null) {
                    try {
                        holder.unlockCanvasAndPost(canvas)
                    } catch (e: Exception) {
                        // Surface went away mid-draw.
                    }
                }
            }
        }

        private fun drawContent(
            canvas: Canvas,
            current: WallpaperNative.LiveConfig,
        ) {
            val drawable = animatedDrawable
            val gifMovie = movie
            val still = bitmap
            val sourceWidth: Int
            val sourceHeight: Int
            when {
                drawable != null -> {
                    sourceWidth = drawable.intrinsicWidth.coerceAtLeast(1)
                    sourceHeight = drawable.intrinsicHeight.coerceAtLeast(1)
                }
                gifMovie != null -> {
                    sourceWidth = gifMovie.width().coerceAtLeast(1)
                    sourceHeight = gifMovie.height().coerceAtLeast(1)
                }
                still != null -> {
                    sourceWidth = still.width
                    sourceHeight = still.height
                }
                else -> return
            }
            val dest = destRect(sourceWidth, sourceHeight)
            if (current.blur <= 0.01f) {
                drawSource(canvas, dest, sourceWidth, sourceHeight)
                return
            }
            // Blur by rendering small, then upscaling filtered.
            val factor = 1f / (1f + current.blur * 24f)
            val smallWidth = (surfaceWidth * factor).toInt().coerceAtLeast(8)
            val smallHeight = (surfaceHeight * factor).toInt().coerceAtLeast(8)
            val small = Bitmap.createBitmap(
                smallWidth,
                smallHeight,
                Bitmap.Config.ARGB_8888,
            )
            val smallCanvas = Canvas(small)
            smallCanvas.drawColor(Color.BLACK)
            val scaleX = smallWidth.toFloat() / surfaceWidth
            val scaleY = smallHeight.toFloat() / surfaceHeight
            val smallDest = Rect(
                (dest.left * scaleX).toInt(),
                (dest.top * scaleY).toInt(),
                (dest.right * scaleX).toInt(),
                (dest.bottom * scaleY).toInt(),
            )
            drawSource(smallCanvas, smallDest, sourceWidth, sourceHeight)
            canvas.drawBitmap(
                small,
                null,
                Rect(0, 0, surfaceWidth, surfaceHeight),
                Paint(Paint.FILTER_BITMAP_FLAG),
            )
        }

        private fun drawSource(
            canvas: Canvas,
            dest: Rect,
            sourceWidth: Int,
            sourceHeight: Int,
        ) {
            val drawable = animatedDrawable
            val gifMovie = movie
            val still = bitmap
            when {
                drawable != null -> {
                    drawable.bounds = dest
                    drawable.draw(canvas)
                }
                gifMovie != null -> {
                    val duration = gifMovie.duration().coerceAtLeast(1)
                    val elapsed = if (movieStartedAt == 0L) {
                        0L
                    } else {
                        SystemClock.uptimeMillis() - movieStartedAt
                    }
                    gifMovie.setTime((elapsed % duration).toInt())
                    canvas.save()
                    canvas.translate(dest.left.toFloat(), dest.top.toFloat())
                    canvas.scale(
                        dest.width().toFloat() / sourceWidth,
                        dest.height().toFloat() / sourceHeight,
                    )
                    @Suppress("DEPRECATION")
                    gifMovie.draw(canvas, 0f, 0f)
                    canvas.restore()
                }
                still != null -> canvas.drawBitmap(
                    still,
                    null,
                    dest,
                    Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
                )
            }
        }
    }

    /** Minimal external-texture renderer: fit quad, blur
     * taps and dim in the fragment shader. */
    private class GlVideoRenderer {
        var surfaceTexture: SurfaceTexture? = null
            private set

        private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
        private var context: EGLContext = EGL14.EGL_NO_CONTEXT
        private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
        private var program = 0
        private var textureId = 0
        private var width = 0
        private var height = 0
        private val transformMatrix = FloatArray(16)

        fun setVideoSize(width: Int, height: Int) {
            if (width > 0 && height > 0) {
                surfaceTexture?.setDefaultBufferSize(width, height)
            }
        }

        fun create(surface: Surface, width: Int, height: Int): Boolean {
            release()
            if (width <= 0 || height <= 0) return false
            this.width = width
            this.height = height
            display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            if (display == EGL14.EGL_NO_DISPLAY) return false
            val version = IntArray(2)
            if (!EGL14.eglInitialize(display, version, 0, version, 1)) {
                release()
                return false
            }
            val configAttributes = intArrayOf(
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                EGL14.EGL_NONE,
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val configCount = IntArray(1)
            EGL14.eglChooseConfig(
                display,
                configAttributes,
                0,
                configs,
                0,
                1,
                configCount,
                0,
            )
            val eglConfig = configs[0]
            if (configCount[0] <= 0 || eglConfig == null) {
                release()
                return false
            }
            context = EGL14.eglCreateContext(
                display,
                eglConfig,
                EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE),
                0,
            )
            eglSurface = EGL14.eglCreateWindowSurface(
                display,
                eglConfig,
                surface,
                intArrayOf(EGL14.EGL_NONE),
                0,
            )
            if (context == EGL14.EGL_NO_CONTEXT ||
                eglSurface == EGL14.EGL_NO_SURFACE || !makeCurrent()
            ) {
                release()
                return false
            }
            program = buildProgram()
            if (program == 0) {
                release()
                return false
            }
            val textures = IntArray(1)
            GLES20.glGenTextures(1, textures, 0)
            textureId = textures[0]
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MIN_FILTER,
                GLES20.GL_LINEAR,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_MAG_FILTER,
                GLES20.GL_LINEAR,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_S,
                GLES20.GL_CLAMP_TO_EDGE,
            )
            GLES20.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GLES20.GL_TEXTURE_WRAP_T,
                GLES20.GL_CLAMP_TO_EDGE,
            )
            surfaceTexture = SurfaceTexture(textureId)
            return true
        }

        fun resize(width: Int, height: Int) {
            this.width = width
            this.height = height
        }

        fun draw(
            videoWidth: Int,
            videoHeight: Int,
            fit: String,
            blur: Float,
            dim: Float,
        ): Boolean {
            val texture = surfaceTexture ?: return false
            if (program == 0 || width <= 0 || height <= 0) return false
            if (!makeCurrent()) return false
            try {
                texture.updateTexImage()
            } catch (e: Exception) {
                return false
            }
            texture.getTransformMatrix(transformMatrix)
            GLES20.glViewport(0, 0, width, height)
            GLES20.glClearColor(0f, 0f, 0f, 1f)
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            GLES20.glUseProgram(program)

            val videoAspect = if (videoWidth > 0 && videoHeight > 0) {
                videoWidth.toFloat() / videoHeight
            } else {
                width.toFloat() / height
            }
            val surfaceAspect = width.toFloat() / height
            var scaleX = 1f
            var scaleY = 1f
            if (fit == "contain") {
                if (videoAspect > surfaceAspect) {
                    scaleY = surfaceAspect / videoAspect
                } else {
                    scaleX = videoAspect / surfaceAspect
                }
            } else {
                if (videoAspect > surfaceAspect) {
                    scaleX = videoAspect / surfaceAspect
                } else {
                    scaleY = surfaceAspect / videoAspect
                }
            }
            val vertices = floatArrayOf(
                -scaleX, -scaleY,
                scaleX, -scaleY,
                -scaleX, scaleY,
                scaleX, scaleY,
            )
            val texCoords = floatArrayOf(
                0f, 0f,
                1f, 0f,
                0f, 1f,
                1f, 1f,
            )
            val positionHandle = GLES20.glGetAttribLocation(program, "aPosition")
            val texCoordHandle = GLES20.glGetAttribLocation(program, "aTexCoord")
            GLES20.glEnableVertexAttribArray(positionHandle)
            GLES20.glVertexAttribPointer(
                positionHandle,
                2,
                GLES20.GL_FLOAT,
                false,
                0,
                floatBuffer(vertices),
            )
            GLES20.glEnableVertexAttribArray(texCoordHandle)
            GLES20.glVertexAttribPointer(
                texCoordHandle,
                2,
                GLES20.GL_FLOAT,
                false,
                0,
                floatBuffer(texCoords),
            )
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
            GLES20.glUniform1i(
                GLES20.glGetUniformLocation(program, "uTexture"),
                0,
            )
            GLES20.glUniformMatrix4fv(
                GLES20.glGetUniformLocation(program, "uTexMatrix"),
                1,
                false,
                transformMatrix,
                0,
            )
            GLES20.glUniform1f(
                GLES20.glGetUniformLocation(program, "uBlur"),
                blur.coerceIn(0f, 1f) * 0.012f,
            )
            GLES20.glUniform1f(
                GLES20.glGetUniformLocation(program, "uDim"),
                dim.coerceIn(0f, 0.85f),
            )
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glDisableVertexAttribArray(positionHandle)
            GLES20.glDisableVertexAttribArray(texCoordHandle)
            return EGL14.eglSwapBuffers(display, eglSurface)
        }

        fun release() {
            surfaceTexture?.setOnFrameAvailableListener(null)
            surfaceTexture?.release()
            surfaceTexture = null
            if (program != 0 && makeCurrent()) {
                GLES20.glDeleteProgram(program)
            }
            if (textureId != 0 && makeCurrent()) {
                GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
            }
            if (display != EGL14.EGL_NO_DISPLAY) {
                EGL14.eglMakeCurrent(
                    display,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_SURFACE,
                    EGL14.EGL_NO_CONTEXT,
                )
                if (eglSurface != EGL14.EGL_NO_SURFACE) {
                    EGL14.eglDestroySurface(display, eglSurface)
                }
                if (context != EGL14.EGL_NO_CONTEXT) {
                    EGL14.eglDestroyContext(display, context)
                }
                EGL14.eglTerminate(display)
            }
            display = EGL14.EGL_NO_DISPLAY
            context = EGL14.EGL_NO_CONTEXT
            eglSurface = EGL14.EGL_NO_SURFACE
            program = 0
            textureId = 0
        }

        private fun makeCurrent(): Boolean {
            if (display == EGL14.EGL_NO_DISPLAY ||
                eglSurface == EGL14.EGL_NO_SURFACE ||
                context == EGL14.EGL_NO_CONTEXT
            ) {
                return false
            }
            return EGL14.eglMakeCurrent(
                display,
                eglSurface,
                eglSurface,
                context,
            )
        }

        private fun floatBuffer(values: FloatArray): FloatBuffer =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply {
                    put(values)
                    position(0)
                }

        private fun buildProgram(): Int {
            val vertexShader = compileShader(
                GLES20.GL_VERTEX_SHADER,
                """
                attribute vec4 aPosition;
                attribute vec2 aTexCoord;
                uniform mat4 uTexMatrix;
                varying vec2 vTexCoord;
                void main() {
                    gl_Position = aPosition;
                    vTexCoord = (uTexMatrix * vec4(aTexCoord, 0.0, 1.0)).xy;
                }
                """.trimIndent(),
            )
            val fragmentShader = compileShader(
                GLES20.GL_FRAGMENT_SHADER,
                """
                #extension GL_OES_EGL_image_external : require
                precision mediump float;
                varying vec2 vTexCoord;
                uniform samplerExternalOES uTexture;
                uniform float uBlur;
                uniform float uDim;
                void main() {
                    vec4 color = texture2D(uTexture, vTexCoord) * 0.25;
                    color += texture2D(uTexture, vTexCoord + vec2(uBlur, 0.0)) * 0.125;
                    color += texture2D(uTexture, vTexCoord - vec2(uBlur, 0.0)) * 0.125;
                    color += texture2D(uTexture, vTexCoord + vec2(0.0, uBlur)) * 0.125;
                    color += texture2D(uTexture, vTexCoord - vec2(0.0, uBlur)) * 0.125;
                    color += texture2D(uTexture, vTexCoord + vec2(uBlur, uBlur)) * 0.0625;
                    color += texture2D(uTexture, vTexCoord - vec2(uBlur, uBlur)) * 0.0625;
                    color += texture2D(uTexture, vTexCoord + vec2(uBlur, -uBlur)) * 0.0625;
                    color += texture2D(uTexture, vTexCoord - vec2(uBlur, -uBlur)) * 0.0625;
                    gl_FragColor = vec4(color.rgb * (1.0 - uDim), color.a);
                }
                """.trimIndent(),
            )
            if (vertexShader == 0 || fragmentShader == 0) return 0
            val created = GLES20.glCreateProgram()
            if (created == 0) return 0
            GLES20.glAttachShader(created, vertexShader)
            GLES20.glAttachShader(created, fragmentShader)
            GLES20.glLinkProgram(created)
            val linked = IntArray(1)
            GLES20.glGetProgramiv(created, GLES20.GL_LINK_STATUS, linked, 0)
            GLES20.glDeleteShader(vertexShader)
            GLES20.glDeleteShader(fragmentShader)
            if (linked[0] == 0) {
                GLES20.glDeleteProgram(created)
                return 0
            }
            return created
        }

        private fun compileShader(type: Int, source: String): Int {
            val shader = GLES20.glCreateShader(type)
            if (shader == 0) return 0
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            val compiled = IntArray(1)
            GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, compiled, 0)
            if (compiled[0] == 0) {
                GLES20.glDeleteShader(shader)
                return 0
            }
            return shader
        }
    }
}
