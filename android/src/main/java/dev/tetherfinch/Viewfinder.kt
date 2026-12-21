package dev.tetherfinch

import android.graphics.*
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import kotlin.math.abs

// Independent, small preview output. Removing the phone UI never invalidates
// the encoder surface or closes the USB session.
class Viewfinder(val lens: Lens) {
    private val worker = HandlerThread("Viewfinder").apply { start() }
    private val h = Handler(worker.looper)
    private val size = lens.caps[android.hardware.camera2.CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP]!!
        .getOutputSizes(ImageFormat.YUV_420_888)
        .filter { it.width <= 1280 && it.width >= 320 }
        .minBy { abs(it.width * 9 - it.height * 16) * 10 + abs(it.width - 640) }
    private val reader = ImageReader.newInstance(size.width,size.height,ImageFormat.YUV_420_888,3)
    val surface = reader.surface
    private var last = 0L
    private var frames = 0
    private val data = ByteArray(size.width*size.height*3/2)
    private val jpeg = java.io.ByteArrayOutputStream()
    @Volatile private var closed = false
    init {
        reader.setOnImageAvailableListener({ source ->
            if (closed) return@setOnImageAvailableListener
            source.acquireLatestImage()?.use { image ->
                val target = CaptureService.viewer ?: return@use
                if (image.timestamp - last < 60_000_000) return@use
                last = image.timestamp
                val bitmap = convert(image) ?: return@use
                if (++frames == 10) Log.i("Tetherfinch","Preview ${lens.id} ${size.width}x${size.height}")
                if (!closed) target(bitmap,lens)
            }
        },h)
    }

    private fun convert(image: Image): Bitmap? {
        val w = size.width
        val height = size.height
        for ((i,plane) in image.planes.withIndex()) {
            val stride = if (i == 0) 1 else 2
            val buffer = plane.buffer
            val offset = if (i == 0) 0 else w*height + (2-i)
            for (row in 0 until height/stride) {
                val p = row*plane.rowStride
                if (stride == 1 && plane.pixelStride == 1) {
                    buffer.position(p)
                    buffer.get(data,row*w,w)
                } else {
                    for (col in 0 until w/stride) data[offset+row*w+col*stride] = buffer[p+col*plane.pixelStride]
                }
            }
        }
        jpeg.reset()
        YuvImage(data,ImageFormat.NV21,w,height,null).compressToJpeg(Rect(0,0,w,height),86,jpeg)
        return BitmapFactory.decodeByteArray(jpeg.toByteArray(),0,jpeg.size())
    }

    fun close() {
        closed = true
        h.post { reader.close(); worker.quitSafely() }
    }
}
