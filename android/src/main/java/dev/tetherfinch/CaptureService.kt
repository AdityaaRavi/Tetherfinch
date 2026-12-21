package dev.tetherfinch

import android.app.*
import android.content.*
import android.hardware.usb.UsbManager
import java.io.FileInputStream
import java.io.FileOutputStream
import android.hardware.camera2.*
import android.hardware.camera2.CameraCharacteristics as C
import android.hardware.camera2.CaptureRequest as R
import android.media.*
import android.net.LocalServerSocket
import android.net.LocalSocket
import android.os.*
import android.util.Log
import android.view.*
import android.graphics.Bitmap
import java.io.DataOutputStream
import kotlin.concurrent.thread

class CaptureService : Service() {
    companion object {
        @Volatile var viewer: ((Bitmap,Lens)->Unit)? = null
        @Volatile var current: CaptureService? = null
        @Volatile var running = false
        @Volatile var live = false
    }
    val choices by lazy { lenses(getSystemService(CameraManager::class.java)) }
    @Volatile var selected = -1
    @Volatile var magnification = 1f
    @Volatile var unavailable: String? = null
    val localOnly get() = active?.output == null && active != null

    fun select(index: Int) {
        if (index !in choices.indices || index == selected) return
        selected = index
        magnification = 1f
        active?.apply { h.post { switch(index) } }
    }

    fun zoomTo(value: Float) {
        magnification = choices[selected].range.clamp(value)
        active?.apply { h.post {
            if (!stopped) try {
                ratio = zoom.clamp(magnification)
                update()
                report()
            } catch (e:Exception) { fail(e) }
        } }
    }

    fun localPreview(enable: Boolean) {
        synchronized(this) {
            if (!enable && localOnly) {
                active?.stop()
                active = null
                show(false)
            } else if (enable && active == null) {
                val preview = Session(null)
                active = preview
                preview.h.post {
                    try { preview.startCamera() } catch (e:Exception) { preview.fail(e) }
                }
            }
        }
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
            .setSmallIcon(dev.tetherfinch.R.drawable.finch)
            .setContentTitle(if (capturing) "Tetherfinch camera active" else "Tetherfinch ready over USB")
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
        if (running) return START_NOT_STICKY
        direct = intent?.action == "accessory"
        val key = getSharedPreferences("usb",0).getString("key",null)
        if (!direct && key == null) { stopSelf(); return START_NOT_STICKY }
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("desk","USB camera",NotificationManager.IMPORTANCE_LOW))
        show(false)
        if (choices.isEmpty()) {
            android.widget.Toast.makeText(
                this, dev.tetherfinch.R.string.no_compatible_camera, android.widget.Toast.LENGTH_LONG
            ).show()
            stopSelf()
            return START_NOT_STICKY
        }
        selected = choices.indexOfFirst { it.name == "Main" }.coerceAtLeast(0)
        current = this
        running = true
        Log.i("Tetherfinch","Available: " + choices.joinToString { it.name + "=" + it.id })
        if (direct) {
            try { beginUSB() } catch (e:Exception) {
                Log.e("Tetherfinch","Cannot open USB",e)
                stopSelf()
            }
            return START_NOT_STICKY
        }
        val listener = LocalServerSocket("tetherfinch.$key")
        server = listener
        thread {
            try {
                while (true) {
                    val socket = listener.accept()
                    socket.use {
                        if (socket.peerCredentials.uid != 2000) return@use
                        val session = Session(socket)
                        synchronized(this@CaptureService) {
                            if (server !== listener) return@thread
                            active?.stop()
                            active = session
                        }
                        try { session.run() } catch (e: Exception) {
                            Log.i("Tetherfinch", "Disconnected: $e")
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

    var direct = false
        private set
    private var descriptor: ParcelFileDescriptor? = null
    private val detach = object : BroadcastReceiver() {
        override fun onReceive(context: Context,intent:Intent) {
            if (intent.action == UsbManager.ACTION_USB_ACCESSORY_DETACHED) stopSelf()
        }
    }
    private var registered = false
    @Volatile private var lastPing = 0L
    private val timer = Handler(Looper.getMainLooper())
    private val watchdog = object: Runnable {
        override fun run() {
            if (current !== this@CaptureService) return
            synchronized(this@CaptureService) {
                if (!localOnly && SystemClock.elapsedRealtime()-lastPing > 4500) active?.stop()
            }
            timer.postDelayed(this,1000)
        }
    }

    private fun beginUSB() {
        val usb = getSystemService(UsbManager::class.java)
        val accessory = checkNotNull(usb.tetherfinch())
        check(usb.hasPermission(accessory))
        val file = checkNotNull(usb.openAccessory(accessory))
        descriptor = file
        val filter = IntentFilter(UsbManager.ACTION_USB_ACCESSORY_DETACHED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(detach, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(detach, filter)
        }
        registered = true
        timer.post(watchdog)
        thread(name="Accessory") {
            try {
                val input = FileInputStream(file.fileDescriptor)
                val out = FileOutputStream(file.fileDescriptor)
                val buffer = ByteArray(16384)
                var tag = ""
                var peer: Session? = null
                while (current === this@CaptureService) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    if (n !in 18..256) continue
                    val line = String(buffer,0,n,Charsets.US_ASCII).trim()
                    if (line.getOrNull(16) != ' ') continue
                    val token = line.take(16)
                    val command = line.drop(17)
                    if (command == "begin") {
                        if (token == tag && peer?.stopped == false) continue
                        tag = token
                        val next = Session(null,DataOutputStream(AccessoryOutput(out,token)))
                        synchronized(this@CaptureService) {
                            if (current !== this@CaptureService) { next.stop(); return@thread }
                            active?.stop()
                            active = next
                            peer = next
                            lastPing = SystemClock.elapsedRealtime()
                        }
                        next.output!!.writeBytes("${next.info()}\n")
                    } else if (token == tag && peer?.stopped == false) {
                        lastPing = SystemClock.elapsedRealtime()
                        when(command) {
                            "end" -> peer?.stop()
                            "ping" -> Unit
                            else -> peer?.command(command)
                        }
                    }
                }
            } catch (e: Exception) { Log.i("Tetherfinch","USB closed: $e") }
            finally { if (current === this@CaptureService) stopSelf() }
        }
    }

    override fun onDestroy() {
        synchronized(this) {
            current = null
            running = false
            live = false
            active?.stop()
            server?.close()
            server = null
        }
        if (registered) unregisterReceiver(detach)
        timer.removeCallbacks(watchdog)
        descriptor?.close()
        super.onDestroy()
    }
    private inner class Session(val socket: LocalSocket?, val output: DataOutputStream? = socket?.let { DataOutputStream(it.outputStream) }) {
        val worker = HandlerThread("Capture").apply { start() }
        val h = Handler(worker.looper)
        val manager = getSystemService(CameraManager::class.java)
        var lens = choices[selected]
        val id get() = lens.id
        val caps get() = lens.caps
        val zoom get() = lens.range
        private val evStep get() = caps[C.CONTROL_AE_COMPENSATION_STEP]?.toFloat()
            ?.takeIf { it.isFinite() && it > 0f } ?: 0f
        private val ev get() = caps[C.CONTROL_AE_COMPENSATION_RANGE]
            ?.takeIf { evStep > 0f } ?: android.util.Range(0, 0)
        var viewfinder: Viewfinder? = null
        var version = 0
        var syncControls = false
        fun info() = "TF1 ${zoom.lower} ${zoom.upper} ${ev.lower} ${ev.upper} " +
            "$evStep ${caps[C.CONTROL_AE_LOCK_AVAILABLE] == true}"
        fun report() {
            if (syncControls && output != null) synchronized(output) {
                output.writeInt(0)
                output.writeBytes("${info()} $ratio\n")
            }
        }
        var device: CameraDevice? = null
        var codec: MediaCodec? = null
        var bridge: TextureBridge? = null
        var surface: Surface? = null
        var capture: CameraCaptureSession? = null
        var fps = 30
        var highSpeed = false
        var ratio = magnification
        var bias = 0
        var lock = false
        @Volatile var stopped = false

        fun run() {
            output!!.writeBytes("${info()}\n")
            socket!!.inputStream.bufferedReader().forEachLine(::command)
        }

        fun command(line:String) {
            val args = line.split(" ")
            h.post {
                if (!stopped) try {
                    when (args.first()) {
                        "sync" -> {
                            syncControls = true
                            bias = ev.clamp(args.getOrNull(1)?.toIntOrNull() ?: 0)
                            lock = args.getOrNull(2) == "1"
                            report()
                        }
                        "start" -> open(args.getOrNull(1) == "60")
                        "set" -> {
                            ratio = zoom.clamp(args[1].toFloat())
                            magnification = ratio
                            bias = ev.clamp(args[2].toInt())
                            lock = args[3] == "1"
                            update()
                        }
                    }
                } catch (e: Exception) { fail(e) }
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
            Log.i("Tetherfinch","Target $fps highSpeed=$highSpeed")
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
            Log.i("Tetherfinch","Encoder ${encoder.name}")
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
                            if (frames++ % 120 == 0) Log.i("Tetherfinch","Encoded $frames size=${data.size}")
                            synchronized(output!!) {
                                output.writeInt(data.size)
                                output.write(data)
                            }
                        }
                    }
                } catch (e: Exception) { if (!stopped) fail(e) }
            }
            try { startCamera() } catch (e: Exception) { recover(e) }
        }

        fun switch(index: Int) {
            if (stopped || selected != index || lens.id == choices[index].id) return
            version++
            capture?.close()
            capture = null
            device?.close()
            device = null
            viewfinder?.close()
            viewfinder = null
            lens = choices[index]
            ratio = magnification
            bias = ev.clamp(bias)
            try {
                report()
                if (codec != null || output == null) startCamera()
            } catch (e:Exception) { recover(e) }
        }

        fun recover(e:Exception) {
            val main = choices.indexOfFirst { it.name == "Main" }
            if (main < 0 || lens == choices[main]) return fail(e)
            Log.w("Tetherfinch","Lens $id unavailable",e)
            unavailable = id
            selected = main
            magnification = 1f
            switch(main)
        }

        @Suppress("MissingPermission")
        fun startCamera() {
            if (stopped) return
            val ticket = ++version
            if (!highSpeed) viewfinder = Viewfinder(lens)
            Log.i("Tetherfinch","Opening $id")
            manager.openCamera(id, object : CameraDevice.StateCallback() {
                override fun onOpened(camera: CameraDevice) {
                    if (stopped || ticket != version) return camera.close()
                    device = camera
                    try {
                        val callback = object : CameraCaptureSession.StateCallback() {
                            override fun onConfigured(session: CameraCaptureSession) {
                                if (stopped || ticket != version) return session.close()
                                capture = session
                                try { update() } catch (e: Exception) { fail(e) }
                            }
                            override fun onConfigureFailed(session: CameraCaptureSession) {
                                if (!stopped && ticket == version) recover(Exception("Configuration failed"))
                            }
                        }
                        if (highSpeed) camera.createConstrainedHighSpeedCaptureSession(listOf(bridge!!.camera),callback,h)
                        else camera.createCaptureSession(listOfNotNull(surface,viewfinder?.surface), callback, h)
                    } catch (e: Exception) { fail(e) }
                }
                override fun onDisconnected(camera: CameraDevice) { camera.close(); if (ticket == version) stop() }
                override fun onError(camera: CameraDevice, error: Int) { camera.close(); if (!stopped && ticket == version) recover(Exception("Camera $error")) }
            }, h)
            mainExecutor.execute { if (active === this && !stopped) show(true) }
        }

        fun update() {
            val session = capture ?: return
            val request = device!!.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                (bridge?.camera ?: surface)?.let { addTarget(it) }
                viewfinder?.let { addTarget(it.surface) }
                if (highSpeed) {
                    set(R.CONTROL_VIDEO_STABILIZATION_MODE, R.CONTROL_VIDEO_STABILIZATION_MODE_OFF)
                    set(R.LENS_OPTICAL_STABILIZATION_MODE, R.LENS_OPTICAL_STABILIZATION_MODE_OFF)
                }
                set(R.CONTROL_ZOOM_RATIO, ratio)
                set(R.CONTROL_AE_EXPOSURE_COMPENSATION, bias)
                if (caps[C.CONTROL_AE_LOCK_AVAILABLE] == true) set(R.CONTROL_AE_LOCK, lock)
                val rate = if (highSpeed) 120 else fps
                val range = android.util.Range(rate,rate)
                if (highSpeed || range in caps[C.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES].orEmpty())
                    set(R.CONTROL_AE_TARGET_FPS_RANGE,range)
            }
            if (session is CameraConstrainedHighSpeedCaptureSession) {
                session.setRepeatingBurst(session.createHighSpeedRequestList(request.build()),null,h)
            } else session.setRepeatingRequest(request.build(),null,h)
            Log.i("Tetherfinch","Requested zoom=$ratio exposure=$bias lock=$lock")
        }

        fun fail(e: Exception) { Log.e("Tetherfinch","Capture failed",e); stop() }
        @Synchronized fun stop() {
            if (stopped) return
            stopped = true
            if (socket == null) mainExecutor.execute {
                if (active === this && current === this@CaptureService) { active = null; show(false) }
            }
            runCatching { socket?.shutdownInput() }
            runCatching { socket?.shutdownOutput() }
            h.post {
                capture?.close()
                device?.close()
                viewfinder?.close()
                bridge?.close()
                codec?.release()
                surface?.release()
                worker.quitSafely()
            }
        }
    }
}
