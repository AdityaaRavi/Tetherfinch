package dev.lensbridge

import android.app.*
import android.content.Intent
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

class CaptureService : Service() {
    companion object {
        @Volatile var running = false
        @Volatile var live = false
    }
    private var server: LocalServerSocket? = null
    @Volatile private var active: Session? = null
    override fun onBind(intent: Intent?) = null

    private fun show(capturing: Boolean) {
        live = capturing
        val flags = PendingIntent.FLAG_IMMUTABLE
        val control = PendingIntent.getActivity(this,0,Intent(this,Home::class.java),flags)
        val stop = PendingIntent.getService(this,1,Intent(this,CaptureService::class.java).setAction("stop"),flags)
        val notice = Notification.Builder(this,"desk")
            .setSmallIcon(android.R.drawable.ic_menu_camera)
            .setContentTitle(if (capturing) "LensBridge camera active" else "LensBridge ready over USB")
            .setContentText("Tap for desk controls")
            .setContentIntent(control).setOngoing(true)
            .addAction(Notification.Action.Builder(null,"Stop desk mode",stop).build())
            .build()
        startForeground(1,notice)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            stopSelf()
            return START_NOT_STICKY
        }
        if (server != null) return START_NOT_STICKY
        val key = getSharedPreferences("usb",0).getString("key",null)
        if (key == null) { stopSelf(); return START_NOT_STICKY }
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("desk","USB camera",NotificationManager.IMPORTANCE_LOW))
        show(false)
        running = true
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
                            mainExecutor.execute { if (server === listener && active == null) show(false) }
                        }
                    }
                }
            } catch (_: java.io.IOException) { }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        live = false
        server?.let {
            synchronized(it) {
                server = null
                active?.stop()
                it.close()
            }
        }
        super.onDestroy()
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
        var bridge: TextureBridge? = null
        var surface: Surface? = null
        var capture: CameraCaptureSession? = null
        var fps = 30
        var highSpeed = false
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
                            "start" -> open(args.getOrNull(1) == "60")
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
        fun open(fast: Boolean) {
            if (codec != null) return
            val regular = caps[C.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES].orEmpty()
            val fixed60 = android.util.Range(60,60) in regular
            val map = caps[C.SCALER_STREAM_CONFIGURATION_MAP]!!
            val size = android.util.Size(1920,1080)
            highSpeed = fast && !fixed60 && size in map.highSpeedVideoSizes &&
                android.util.Range(120,120) in map.getHighSpeedVideoFpsRangesFor(size)
            fps = if (fast && (fixed60 || highSpeed)) 60 else 30
            Log.i("LensBridge","Target $fps highSpeed=$highSpeed")
            val target = if (highSpeed) size else android.util.Size(1920,1080)
            val format = MediaFormat.createVideoFormat("video/avc",target.width,target.height).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, if (fps == 60) 30000000 else 18000000)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                if (highSpeed) setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER,60f)

                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
            val encoder = MediaCodec.createEncoderByType("video/avc")
            codec = encoder
            Log.i("LensBridge","Encoder ${encoder.name}")
            encoder.configure(format,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = encoder.createInputSurface()
            encoder.start()
            if (highSpeed) bridge = TextureBridge(surface!!,h)
            thread {
                val meta = MediaCodec.BufferInfo()
                var frames = 0
                try {
                    while (!stopped) {
                        val index = encoder.dequeueOutputBuffer(meta, 20000)
                        if (index < 0) continue
                        val data = ByteArray(meta.size)
                        encoder.getOutputBuffer(index)!!.get(data)
                        encoder.releaseOutputBuffer(index,false)
                        if (data.isNotEmpty()) {
                            if (frames++ % 120 == 0) Log.i("LensBridge","Encoded $frames size=${data.size}")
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
                        val callback = object : CameraCaptureSession.StateCallback() {
                            override fun onConfigured(session: CameraCaptureSession) {
                                if (stopped) return session.close()
                                capture = session
                                try { update() } catch (e: Exception) { fail(e) }
                            }
                            override fun onConfigureFailed(session: CameraCaptureSession) = fail(Exception("Configuration failed"))
                        }
                        if (highSpeed) camera.createConstrainedHighSpeedCaptureSession(listOf(bridge!!.camera),callback,h)
                        else camera.createCaptureSession(listOf(surface!!), callback, h)
                    } catch (e: Exception) { fail(e) }
                }
                override fun onDisconnected(camera: CameraDevice) { camera.close(); stop() }
                override fun onError(camera: CameraDevice, error: Int) { camera.close(); fail(Exception("Camera $error")) }
            }, h)
            mainExecutor.execute { if (active === this && !stopped) show(true) }
        }

        fun update() {
            val session = capture ?: return
            val request = device!!.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                addTarget(bridge?.camera ?: surface!!)
                if (highSpeed) {
                    set(R.CONTROL_VIDEO_STABILIZATION_MODE, R.CONTROL_VIDEO_STABILIZATION_MODE_OFF)
                    set(R.LENS_OPTICAL_STABILIZATION_MODE, R.LENS_OPTICAL_STABILIZATION_MODE_OFF)
                }
                set(R.CONTROL_ZOOM_RATIO, ratio)
                set(R.CONTROL_AE_EXPOSURE_COMPENSATION, bias)
                if (caps[C.CONTROL_AE_LOCK_AVAILABLE] == true) set(R.CONTROL_AE_LOCK, lock)
                val rate = if (highSpeed) 120 else fps
                set(R.CONTROL_AE_TARGET_FPS_RANGE,android.util.Range(rate,rate))
            }
            if (session is CameraConstrainedHighSpeedCaptureSession) {
                session.setRepeatingBurst(session.createHighSpeedRequestList(request.build()),null,h)
            } else session.setRepeatingRequest(request.build(),null,h)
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
                bridge?.close()
                codec?.release()
                surface?.release()
                worker.quitSafely()
            }
        }
    }
}
