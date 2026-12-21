package dev.lensbridge

import android.app.Activity
import android.hardware.camera2.*
import android.hardware.camera2.CameraCharacteristics as C
import android.hardware.camera2.CaptureRequest as R
import android.media.*
import android.net.LocalServerSocket
import android.net.LocalSocket
import android.os.*
import android.util.Log
import android.view.*
import android.widget.TextView
import java.io.DataOutputStream
import kotlin.concurrent.thread

class Desk : Activity() {
    private lateinit var status: TextView
    private var server: LocalServerSocket? = null
    @Volatile private var active: Session? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.attributes = window.attributes.apply { screenBrightness = 0.06f }
        status = TextView(this).apply {
            gravity = Gravity.CENTER
            textSize = 21f
            setTextColor(0xff70e2bf.toInt())
            setOnClickListener { finish() }
        }
        setContentView(status)
    }

    override fun onResume() {
        super.onResume()
        if (checkSelfPermission(android.Manifest.permission.CAMERA) != 0) {
            status.text = "Camera permission required"
            if (!requested) {
                requested = true
                requestPermissions(arrayOf(android.Manifest.permission.CAMERA), 1)
            }
            return
        }
        val key = intent.getStringExtra("key") ?: return finish()
        status.text = "LensBridge  •  Ready\n\nTap to exit"
        val listener = LocalServerSocket("lensbridge.$key")
        server = listener
        thread {
            try {
                while (true) {
                    val socket = listener.accept()
                    socket.use {
                        if (socket.peerCredentials.uid != 2000) return@use
                        val session = Session(socket)
                        synchronized(listener) {
                            if (server !== listener) return@thread
                            active = session
                        }
                        try { session.run() } catch (e: Exception) {
                            Log.i("LensBridge", "Disconnected: $e")
                        } finally {
                            session.stop()
                            active = null
                            runOnUiThread { status.text = "LensBridge  •  Ready\n\nTap to exit" }
                        }
                    }
                }
            } catch (_: java.io.IOException) { }
        }
    }

    private var requested = false
    override fun onPause() {
        server?.let {
            synchronized(it) {
                server = null
                active?.stop()
                it.close()
            }
        }
        super.onPause()
    }

    private inner class Session(val socket: LocalSocket) {
        val worker = HandlerThread("Capture").apply { start() }
        val h = Handler(worker.looper)
        val manager = getSystemService(CameraManager::class.java)
        val id = manager.cameraIdList.first { manager.getCameraCharacteristics(it)[C.LENS_FACING] == C.LENS_FACING_BACK }
        val caps = manager.getCameraCharacteristics(id)
        val zoom = caps[C.CONTROL_ZOOM_RATIO_RANGE]!!
        val ev = caps[C.CONTROL_AE_COMPENSATION_RANGE]!!
        val output = DataOutputStream(socket.outputStream)
        var device: CameraDevice? = null
        var codec: MediaCodec? = null
        var surface: Surface? = null
        var capture: CameraCaptureSession? = null
        var ratio = 1f
        var bias = 0
        var lock = false
        @Volatile var stopped = false

        fun run() {
            val info = "LB1 ${zoom.lower} ${zoom.upper} ${ev.lower} ${ev.upper} ${caps[C.CONTROL_AE_COMPENSATION_STEP]?.toFloat()} ${caps[C.CONTROL_AE_LOCK_AVAILABLE]}"
            Log.i("LensBridge", "Camera $id $info")
            output.writeBytes("$info\n")
            socket.inputStream.bufferedReader().forEachLine { line ->
                val args = line.split(" ")
                h.post {
                    if (!stopped) try {
                        when (args.first()) {
                            "start" -> open()
                            "set" -> {
                                ratio = zoom.clamp(args[1].toFloat())
                                bias = ev.clamp(args[2].toInt())
                                lock = args[3] == "1"
                                update()
                            }
                        }
                    } catch (e: Exception) { fail(e) }
                }
            }
        }

        @Suppress("MissingPermission")
        fun open() {
            if (codec != null) return
            val format = MediaFormat.createVideoFormat("video/avc",1920,1080).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, 18000000)
                setInteger(MediaFormat.KEY_FRAME_RATE, 30)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
            val encoder = MediaCodec.createEncoderByType("video/avc")
            codec = encoder
            encoder.configure(format,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = encoder.createInputSurface()
            encoder.start()
            thread {
                val meta = MediaCodec.BufferInfo()
                try {
                    while (!stopped) {
                        val index = encoder.dequeueOutputBuffer(meta, 20000)
                        if (index < 0) continue
                        val data = ByteArray(meta.size)
                        encoder.getOutputBuffer(index)!!.get(data)
                        encoder.releaseOutputBuffer(index,false)
                        if (data.isNotEmpty()) {
                            output.writeInt(data.size)
                            output.write(data)
                        }
                    }
                } catch (e: Exception) { if (!stopped) fail(e) }
            }
            manager.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (stopped) return camera.close()
                    device = camera
                    try {
                        camera.createCaptureSession(listOf(surface!!), object : CameraCaptureSession.StateCallback() {
                            override fun onConfigured(session: CameraCaptureSession) {
                                if (stopped) return session.close()
                                capture = session
                                try { update() } catch (e: Exception) { fail(e) }
                            }
                            override fun onConfigureFailed(session: CameraCaptureSession) = fail(Exception("Configuration failed"))
                        }, h)
                    } catch (e: Exception) { fail(e) }
                }
                override fun onDisconnected(camera: CameraDevice) { camera.close(); stop() }
                override fun onError(camera: CameraDevice, error: Int) { camera.close(); fail(Exception("Camera $error")) }
            }, h)
            runOnUiThread { status.text = "●  LensBridge LIVE\n1080p   /   USB\n\nTap to stop" }
        }

        fun update() {
            val session = capture ?: return
            val request = device!!.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                addTarget(surface!!)
                set(R.CONTROL_ZOOM_RATIO, ratio)
                set(R.CONTROL_AE_EXPOSURE_COMPENSATION, bias)
                if (caps[C.CONTROL_AE_LOCK_AVAILABLE] == true) set(R.CONTROL_AE_LOCK, lock)
                caps[C.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES]?.firstOrNull {
                    it.lower == 30 && it.upper == 30
                }?.let { set(R.CONTROL_AE_TARGET_FPS_RANGE,it) }
            }
            session.setRepeatingRequest(request.build(),null,h)
            Log.i("LensBridge","Requested zoom=$ratio exposure=$bias lock=$lock")
        }

        fun fail(e: Exception) { Log.e("LensBridge","Capture failed",e); stop() }
        @Synchronized fun stop() {
            if (stopped) return
            stopped = true
            runCatching { socket.shutdownInput() }
            runCatching { socket.shutdownOutput() }
            h.post {
                capture?.close()
                device?.close()
                codec?.release()
                surface?.release()
                worker.quitSafely()
            }
        }
    }
}
