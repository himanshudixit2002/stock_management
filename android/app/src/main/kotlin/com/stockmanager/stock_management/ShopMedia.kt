package com.stockmanager.stock_management

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max

/**
 * Pictures and sound out of a video the shopkeeper filmed.
 *
 * The other half is lib/services/shop_scan/shop_media_device.dart. Everything
 * runs on one background thread: decoding a frame takes long enough to stall
 * the screen, and phones have few decoders to share.
 */
class ShopMedia(messenger: BinaryMessenger, private val context: Context) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, "smartshelfkart/shop_media").setMethodCallHandler { call, result ->
            worker.execute {
                val reply = runCatching { answer(call) }
                main.post {
                    reply.fold(
                        onSuccess = { if (it === Unknown) result.notImplemented() else result.success(it) },
                        onFailure = { result.error("media", it.javaClass.simpleName, null) },
                    )
                }
            }
        }
    }

    private object Unknown

    private fun answer(call: MethodCall): Any? {
        val path = call.argument<String>("path") ?: throw IllegalArgumentException("path")
        fun ms(name: String) = (call.argument<Number>(name) ?: 0).toLong()
        return when (call.method) {
            "length" -> withVideo(path) {
                it.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toInt()
            }
            "thumbs" -> withVideo(path) { video ->
                val width = ms("width").toInt()
                call.argument<List<Number>>("at").orEmpty().map { thumb(video, it.toLong(), width) }
            }
            "photo" -> withVideo(path) { photo(it, ms("at"), ms("side").toInt(), ms("quality").toInt()) }
            "sound" -> sound(path, ms("from") * 1000, ms("to") * 1000)
            else -> Unknown
        }
    }

    private fun <T> withVideo(path: String, use: (MediaMetadataRetriever) -> T): T {
        val video = MediaMetadataRetriever()
        try {
            video.setDataSource(path)
            return use(video)
        } finally {
            video.release()
        }
    }

    /** The frame at [ms], no larger than [side] either way and the right way up. */
    private fun frame(video: MediaMetadataRetriever, ms: Long, side: Int): Bitmap? {
        val option = MediaMetadataRetriever.OPTION_CLOSEST
        val scaled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            video.getScaledFrameAtTime(ms * 1000, option, side, side)
        } else {
            null
        }
        val full = scaled ?: video.getFrameAtTime(ms * 1000, option) ?: return null
        val longest = max(full.width, full.height)
        if (longest <= side) return full
        val scale = side.toFloat() / longest
        val small = Bitmap.createScaledBitmap(
            full, max(1, (full.width * scale).toInt()), max(1, (full.height * scale).toInt()), true,
        )
        if (small !== full) full.recycle()
        return small
    }

    private fun thumb(video: MediaMetadataRetriever, ms: Long, width: Int): Map<String, Any>? {
        val found = frame(video, ms, width) ?: return null
        val plain = if (found.config == Bitmap.Config.ARGB_8888) {
            found
        } else {
            found.copy(Bitmap.Config.ARGB_8888, false).also { found.recycle() }
        }
        val pixels = ByteBuffer.allocate(plain.width * plain.height * 4)
        plain.copyPixelsToBuffer(pixels)
        return mapOf("pixels" to pixels.array(), "width" to plain.width, "height" to plain.height)
            .also { plain.recycle() }
    }

    private fun photo(video: MediaMetadataRetriever, ms: Long, side: Int, quality: Int): ByteArray? {
        val found = frame(video, ms, side) ?: return null
        val out = ByteArrayOutputStream()
        found.compress(Bitmap.CompressFormat.JPEG, quality, out)
        found.recycle()
        return out.toByteArray()
    }

    /** The sound track between two moments, copied without re-encoding. */
    private fun sound(path: String, fromUs: Long, toUs: Long): ByteArray? {
        val source = MediaExtractor()
        val clip = File.createTempFile("walk", ".m4a", context.cacheDir)
        var muxer: MediaMuxer? = null
        try {
            source.setDataSource(path)
            val track = (0 until source.trackCount).firstOrNull {
                source.getTrackFormat(it).getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_AAC
            } ?: return null
            source.selectTrack(track)
            source.seekTo(fromUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)

            val out = MediaMuxer(clip.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4).also { muxer = it }
            val to = out.addTrack(source.getTrackFormat(track))
            out.start()
            val buffer = ByteBuffer.allocate(256 * 1024)
            val info = MediaCodec.BufferInfo()
            var start = -1L
            var written = 0
            while (true) {
                val size = source.readSampleData(buffer, 0)
                val at = source.sampleTime
                if (size < 0 || at > toUs) break
                if (start < 0) start = at
                info.set(0, size, max(0, at - start), MediaCodec.BUFFER_FLAG_KEY_FRAME)
                out.writeSampleData(to, buffer, info)
                written++
                if (!source.advance()) break
            }
            // Stopping a muxer that was given nothing throws.
            if (written == 0) return null
            out.stop()
            return clip.readBytes()
        } finally {
            runCatching { muxer?.release() }
            source.release()
            clip.delete()
        }
    }
}
