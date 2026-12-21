package dev.tetherfinch

import android.app.Activity
import android.app.PendingIntent
import android.hardware.usb.UsbManager
import android.content.Intent
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.content.res.Configuration
import java.util.Locale
import android.os.Bundle
import android.view.*
import android.widget.*

// Only the shell-protected entry point accepts a connection key.
class Desk : Home()

open class Home : Activity() {
    private lateinit var page: FrameLayout
    private lateinit var panel: LinearLayout
    private lateinit var status: TextView
    private lateinit var action: Button
    private lateinit var preview: ImageView
    private lateinit var zoom: SeekBar
    private lateinit var zoomText: TextView
    private lateinit var bar: LinearLayout
    private lateinit var local: Button
    private lateinit var shade: Button
    private val usb by lazy { getSystemService(UsbManager::class.java) }
    private var requested = false
    private var autoArm = false
    private var dragging = false
    private var hidden = false
    private var lastLens = ""
    private val mint = 0xff81eed0.toInt()
    private val muted = 0xff9db0b2.toInt()
    private fun dp(n:Int) = (n*resources.displayMetrics.density).toInt()
    private fun style(button:Button, selected:Boolean) {
        button.background = GradientDrawable().apply {
            cornerRadius = dp(14).toFloat()
            setColor(if (selected) mint else 0xff1a292d.toInt())
        }
        button.setTextColor(if (selected) Color.BLACK else Color.WHITE)
    }

    private fun updateControls() {
        val service = CaptureService.current
        val ready = service != null
        val active = CaptureService.live
        val only = service?.localOnly == true
        val camera = service?.choices?.getOrNull(service.selected)
        if (!active) preview.setImageDrawable(null)
        status.text = when {
            only -> "Positioning preview"
            active -> "●  Live on Mac"
            service?.direct == true -> "USB ready"
            ready -> "Ready for Mac"
            usb.tetherfinch() != null -> "USB connected"
            else -> "Connect from your Mac"
        }
        action.text = if (ready) "Stop desk mode" else if (usb.tetherfinch() != null) "Start USB" else "Start desk mode"
        local.visibility = if (active && !only || !ready) View.GONE else View.VISIBLE
        local.text = if (only) "Close preview" else "Preview"
        shade.isEnabled = ready
        if (service == null || camera == null) {
            bar.removeAllViews()
            lastLens = ""
            return
        }
        val key = camera.id + "/" + service.unavailable
        if (key != lastLens) {
            lastLens = key
            bar.removeAllViews()
            val digital = service.choices.none { it.name == "Tele" && it.id != service.unavailable }
            service.choices.forEachIndexed { index, lens ->
                if (lens.id != service.unavailable) {
                    val b = button(lens.name) {
                        if (index == service.selected) service.zoomTo(1f)
                        service.select(index)
                        if (!CaptureService.live) service.localPreview(true)
                        updateControls()
                    }
                    style(b,index == service.selected)
                    bar.addView(b,cell())
                    if (digital && lens.name == "Main" && lens.range.upper >= 3f) {
                        bar.addView(button("3× digital") {
                            service.select(index)
                            service.zoomTo(3f)
                            if (!CaptureService.live) service.localPreview(true)
                            updateControls()
                        },cell())
                    }
                }
            }
        }
        if (!dragging) {
            zoom.max = ((camera.range.upper-camera.range.lower)*100).toInt()
            zoom.progress = ((service.magnification-camera.range.lower)*100+0.5f).toInt()
            zoomText.text = String.format(Locale.US,"%.2f×",service.magnification)
        }
    }

    private fun cell() = LinearLayout.LayoutParams(0,dp(44),1f).apply { setMargins(dp(2),0,dp(2),0) }
    private fun button(title:String, click:()->Unit) = Button(this).apply {
        text = title
        textSize = 13f
        isAllCaps = false
        setPadding(0,0,0,0)
        style(this,false)
        setOnClickListener { click() }
    }
    private val refresh = object : Runnable {
        override fun run() {
            if (!hidden) updateControls()
            page.postDelayed(this,250)
        }
    }

    private fun displayFrame(bitmap:Bitmap,lens:Lens) {
        if (hidden || preview.width == 0 || preview.height == 0) return
        val rotation = (display?.rotation ?: 0)*90
        val angle = (lens.orientation + (if (lens.front) rotation else -rotation) + 360)%360
        val w = if (angle%180 == 0) bitmap.width else bitmap.height
        val h = if (angle%180 == 0) bitmap.height else bitmap.width
        val k = minOf(preview.width.toFloat()/w,preview.height.toFloat()/h)
        preview.setImageBitmap(bitmap)
        preview.imageMatrix = Matrix().apply {
            postTranslate(-bitmap.width/2f,-bitmap.height/2f)
            postRotate(angle.toFloat())
            postScale(if (lens.front) -k else k,k)
            postTranslate(preview.width/2f,preview.height/2f)
        }
    }
    private val showFrame: (Bitmap,Lens)->Unit = { bitmap,lens ->
        page.post { if (resumed && !hidden) displayFrame(bitmap,lens) }
    }
    private var resumed = false
    private fun layoutPanel() {
        val landscape = resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        panel.orientation = if (landscape) LinearLayout.HORIZONTAL else LinearLayout.VERTICAL
        preview.layoutParams = if (landscape) LinearLayout.LayoutParams(0,-1,1f) else LinearLayout.LayoutParams(-1,0,1f)
        panel.getChildAt(1).layoutParams = if (landscape) LinearLayout.LayoutParams(dp(324),-1) else LinearLayout.LayoutParams(-1,-2)
        panel.setPadding(dp(if (landscape) 32 else 12),dp(if (landscape) 6 else 28),dp(12),dp(12))
    }
    override fun onConfigurationChanged(config: Configuration) {
        super.onConfigurationChanged(config)
        layoutPanel()
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.setDecorFitsSystemWindows(false)
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        }
        window.navigationBarColor = Color.BLACK
        window.statusBarColor = Color.BLACK
        window.isNavigationBarContrastEnforced = false
        page = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            setOnClickListener { reveal() }
        }
        panel = LinearLayout(this)
        preview = ImageView(this).apply {
            scaleType = ImageView.ScaleType.MATRIX
            contentDescription = "Camera viewfinder"
        }
        panel.addView(preview)
        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(6),0,dp(6),0)
        }
        fun row() = LinearLayout(this).apply {
            gravity = Gravity.CENTER_VERTICAL
            controls.addView(this,LinearLayout.LayoutParams(-1,dp(55)))
        }
        val header = row()
        fun label(title:String,size:Float,color:Int) = TextView(this).apply {
            text = title
            textSize = size
            setTextColor(color)
        }
        header.addView(ImageView(this).apply {
            setImageResource(R.drawable.finch)
            setPadding(0, 0, dp(5), 0)
        }, LinearLayout.LayoutParams(dp(33), dp(28)))
        header.addView(label("Tetherfinch",19f,Color.WHITE),LinearLayout.LayoutParams(0,-2,1f))
        status = label("",13f,mint)
        header.addView(status)
        bar = row()
        val magnify = row()
        zoomText = label("1.00×",15f,mint)
        magnify.addView(zoomText,dp(60),-2)
        zoom = SeekBar(this).apply {
            contentDescription = "Zoom"
            progressTintList = android.content.res.ColorStateList.valueOf(mint)
            thumbTintList = progressTintList
            setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener {
                override fun onStartTrackingTouch(v:SeekBar) { dragging = true }
                override fun onStopTrackingTouch(v:SeekBar) { dragging = false }
                override fun onProgressChanged(v:SeekBar,n:Int,user:Boolean) {
                    if (!user) return
                    val service = CaptureService.current ?: return
                    val ratio = service.choices[service.selected].range.lower + n/100f
                    service.zoomTo(ratio)
                    zoomText.text = String.format(Locale.US,"%.2f×",ratio)
                }
            })
        }
        magnify.addView(zoom,LinearLayout.LayoutParams(0,-1,1f))
        magnify.addView(button("1×") { CaptureService.current?.zoomTo(1f) },dp(44),dp(40))
        val actions = row()
        local = button("Preview") {
            CaptureService.current?.let { it.localPreview(!it.localOnly) }
        }
        actions.addView(local,cell())
        shade = button("Blackout") {
            hidden = true
            panel.visibility = View.GONE
            preview.setImageDrawable(null)
            CaptureService.viewer = null
        }
        actions.addView(shade,cell())
        action = button("Stop desk mode") {
            if (CaptureService.running) {
                stopService(Intent(this, CaptureService::class.java))
                finishAndRemoveTask()
            } else if (usb.tetherfinch() != null || getSharedPreferences("usb",0).contains("key")) arm()
            else Toast.makeText(this,"Open Tetherfinch on the Mac first",Toast.LENGTH_LONG).show()
        }
        actions.addView(action,cell().apply { weight = 1.45f })
        controls.addView(label("Tap to wake after blackout",12f,muted).apply { gravity = Gravity.CENTER })
        panel.addView(controls)
        layoutPanel()
        page.addView(panel)
        setContentView(page)
        if (intent.action == "permission" && usb.tetherfinch()?.let { usb.hasPermission(it) } == true)
            autoArm = true
        if (this is Desk && state == null) {
            intent.getStringExtra("key")?.let {
                getSharedPreferences("usb",0).edit().putString("key",it).apply()
                autoArm = true
            }
        }
    }

    private fun arm() {
        if (checkSelfPermission(android.Manifest.permission.CAMERA) == android.content.pm.PackageManager.PERMISSION_GRANTED) {
            autoArm = false
            val accessory = usb.tetherfinch()
            val start = Intent(this,CaptureService::class.java)
            if (this !is Desk && accessory != null) {
                if (!usb.hasPermission(accessory)) {
                    usb.requestPermission(accessory,PendingIntent.getActivity(this,2,
                        Intent(this,Home::class.java).setAction("permission"),PendingIntent.FLAG_IMMUTABLE))
                    return
                }
                start.action = "accessory"
            }
            startForegroundService(start)
            reveal()
        } else if (!requested) {
            requested = true
            autoArm = true
            requestPermissions(arrayOf(android.Manifest.permission.CAMERA),1)
        } else status.setText(R.string.camera_permission_required)
    }

    private fun immersive() {
        window.insetsController?.apply {
            systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsets.Type.systemBars())
        }
    }
    private fun reveal() {
        panel.visibility = View.VISIBLE
        hidden = false
        CaptureService.viewer = showFrame
        immersive()
    }
    override fun onWindowFocusChanged(focus: Boolean) {
        super.onWindowFocusChanged(focus)
        if (focus) immersive()
    }
    override fun onResume() {
        super.onResume()
        resumed = true
        if (autoArm) arm()
        reveal()
        page.post(refresh)
    }
    override fun onPause() {
        page.removeCallbacks(refresh)
        resumed = false
        if (CaptureService.viewer === showFrame) CaptureService.viewer = null
        CaptureService.current?.localPreview(false)
        preview.setImageDrawable(null)
        super.onPause()
    }
}
