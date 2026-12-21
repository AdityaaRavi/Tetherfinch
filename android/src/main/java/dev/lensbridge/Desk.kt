package dev.lensbridge

import android.app.Activity
import android.content.Intent
import android.graphics.Color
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
    private var requested = false
    private var autoArm = false
    private val blank = Runnable {
        if (CaptureService.running) {
            panel.visibility = View.GONE
            immersive()
        }
    }
    private val refresh = object : Runnable {
        override fun run() {
            val ready = CaptureService.running
            status.text = when {
                CaptureService.live -> "Camera live  •  USB"
                ready -> "Ready for your Mac"
                else -> "Open LensBridge on your Mac to connect."
            }
            action.text = if (ready) "Stop desk mode" else "Start desk mode"
            if (!ready) panel.visibility = View.VISIBLE
            page.postDelayed(this,500)
        }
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
        panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        fun label(value: String, size: Float) = TextView(this).apply {
            text = value
            textSize = size
            setTextColor(0xff82e6ca.toInt())
            gravity = Gravity.CENTER
            setPadding(32,20,32,20)
            panel.addView(this)
        }
        label("LensBridge",30f)
        status = label("",18f)
        label("Screen goes black in 6 seconds. Tap to show controls.",14f)
        action = Button(this).apply {
            setOnClickListener {
                if (CaptureService.running) {
                    stopService(Intent(this@Home,CaptureService::class.java))
                    finishAndRemoveTask()
                } else {
                    if (getSharedPreferences("usb",0).contains("key")) arm()
                    else Toast.makeText(this@Home,"Connect using LensBridge.command on your Mac first",Toast.LENGTH_LONG).show()
                }
            }
        }
        panel.addView(action)
        page.addView(panel,FrameLayout.LayoutParams(-1,-2,Gravity.CENTER))
        setContentView(page)
        if (this is Desk && state == null) {
            intent.getStringExtra("key")?.let {
                getSharedPreferences("usb",0).edit().putString("key",it).apply()
                autoArm = true
            }
        }
    }

    private fun arm() {
        if (checkSelfPermission(android.Manifest.permission.CAMERA) == 0) {
            autoArm = false
            startForegroundService(Intent(this,CaptureService::class.java))
            reveal()
        } else if (!requested) {
            requested = true
            autoArm = true
            requestPermissions(arrayOf(android.Manifest.permission.CAMERA),1)
        } else status.text = "Grant camera permission in Settings"
    }

    private fun immersive() {
        window.insetsController?.apply {
            systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsets.Type.systemBars())
        }
    }
    private fun reveal() {
        panel.visibility = View.VISIBLE
        page.removeCallbacks(blank)
        page.postDelayed(blank,6000)
        immersive()
    }
    override fun onWindowFocusChanged(focus: Boolean) {
        super.onWindowFocusChanged(focus)
        if (focus) immersive()
    }
    override fun onResume() {
        super.onResume()
        if (autoArm) arm()
        reveal()
        page.post(refresh)
    }
    override fun onPause() {
        page.removeCallbacks(refresh)
        page.removeCallbacks(blank)
        super.onPause()
    }
}
