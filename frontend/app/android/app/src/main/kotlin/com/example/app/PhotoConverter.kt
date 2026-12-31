package com.example.app

import android.graphics.Bitmap
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.os.Build
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import kotlin.math.sqrt

/**
 * 서버가 받지 않는 형식의 사진(HEIC 등)을 JPG로 바꾼다. Dart 쪽은 `photo_converter.dart`이다.
 *
 * - Android가 읽을 수 있는 사진만 바꾼다 (HEIC는 Android 9부터이고 기기에 따라 다르다). 읽을 줄 모르는 형식이면 null을,
 *   손상된 사진이면 `unreadable` 오류를 돌려준다
 * - 사진의 방향은 픽셀에 적용되고, 촬영 위치 같은 정보는 새 파일에 들어가지 않는다
 * - 큰 사진은 [MAX_PIXELS] 안으로 줄인다: 2억 화소를 그대로 풀면 메모리를 800MB 쓴다
 */
object PhotoConverter {
    private const val CHANNEL = "smash/photo_converter"
    private const val MAX_PIXELS = 4096L * 4096L // 1,677만 화소. 풀었을 때 64MB
    private const val QUALITY = 92

    fun listen(messenger: BinaryMessenger, cacheDir: File) {
        // 사진을 푸는 동안 화면이 멈추지 않게 뒤에서 한 장씩 처리한다
        val queue = messenger.makeBackgroundTaskQueue()
        MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE, queue)
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                when {
                    call.method != "toJpeg" || path == null -> result.notImplemented()
                    Build.VERSION.SDK_INT < Build.VERSION_CODES.P -> result.success(null)
                    else -> convert(File(path), call.argument("mime"), cacheDir, result)
                }
            }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun convert(source: File, mime: String?, cacheDir: File, result: MethodChannel.Result) {
        val bitmap = try {
            decode(source)
        } catch (_: IOException) {
            null
        } catch (_: OutOfMemoryError) {
            null
        }
        if (bitmap == null) {
            // 이 기기가 읽을 줄 모르는 형식이면 null, 읽을 줄 아는데 읽지 못했으면 손상된 사진이다
            if (mime != null && !ImageDecoder.isMimeTypeSupported(mime)) {
                result.success(null)
            } else {
                result.error("unreadable", null, null)
            }
            return
        }
        try {
            result.success(save(bitmap, cacheDir))
        } catch (_: IOException) {
            result.error("save_failed", null, null) // 저장 공간이 없다
        } finally {
            bitmap.recycle()
        }
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun decode(source: File): Bitmap =
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(source)) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            val pixels = info.size.width.toLong() * info.size.height
            if (pixels > MAX_PIXELS) {
                val scale = sqrt(MAX_PIXELS.toDouble() / pixels)
                decoder.setTargetSize(
                    (info.size.width * scale).toInt().coerceAtLeast(1),
                    (info.size.height * scale).toInt().coerceAtLeast(1),
                )
            }
        }

    private fun save(bitmap: Bitmap, cacheDir: File): String {
        val output = File.createTempFile("photo", ".jpg", cacheDir)
        try {
            val saved = output.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, QUALITY, it) }
            if (!saved) throw IOException()
            return output.path
        } catch (e: IOException) {
            output.delete()
            throw e
        }
    }
}
