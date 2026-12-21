package dev.tetherfinch

import android.graphics.SurfaceTexture
import android.opengl.EGL14.*
import android.opengl.EGLExt
import android.opengl.GLES20.*
import android.opengl.GLES11Ext.GL_TEXTURE_EXTERNAL_OES
import android.os.Handler
import android.view.Surface
import java.nio.ByteBuffer
import java.nio.ByteOrder

// Camera and encoder are decoupled by an external GL texture. All EGL calls run on Capture.
class TextureBridge(output: Surface, handler: Handler) {
    private val display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
    private val context: android.opengl.EGLContext
    private val window: android.opengl.EGLSurface
    private val input: SurfaceTexture
    val camera: Surface
    private val matrix = FloatArray(16)
    private val uniform: Int
    private var previous = 0L
    private var closed = false

    private fun shader(kind: Int, source: String): Int {
        val s = glCreateShader(kind)
        glShaderSource(s,source)
        glCompileShader(s)
        return s
    }

    init {
        check(eglInitialize(display,null,0,null,0))
        val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
        val options = intArrayOf(EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,EGL_RED_SIZE,8,
            EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,0x3142,1,EGL_NONE)
        check(eglChooseConfig(display,options,0,configs,0,1,IntArray(1),0))
        context = eglCreateContext(display,configs[0],EGL_NO_CONTEXT,intArrayOf(EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE),0)
        window = eglCreateWindowSurface(display,configs[0],output,intArrayOf(EGL_NONE),0)
        check(eglMakeCurrent(display,window,window,context))
        val program = glCreateProgram()
        glAttachShader(program,shader(GL_VERTEX_SHADER,"""
            attribute vec2 p;
            varying vec2 uv;
            uniform mat4 transform;
            void main(){
                gl_Position = vec4(p,0.,1.);
                uv = (transform * vec4(0.5*p+0.5,0.,1.)).xy;
            }
        """))
        glAttachShader(program,shader(GL_FRAGMENT_SHADER,"""#extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 uv;
            uniform samplerExternalOES frame;
            void main(){ gl_FragColor = texture2D(frame,uv); }
        """))
        glLinkProgram(program)
        glUseProgram(program)
        uniform = glGetUniformLocation(program,"transform")
        check(uniform >= 0) { glGetProgramInfoLog(program) }
        val pos = glGetAttribLocation(program,"p")
        val quad = ByteBuffer.allocateDirect(32).order(ByteOrder.nativeOrder()).asFloatBuffer()
        quad.put(floatArrayOf(-1f,-1f,1f,-1f,-1f,1f,1f,1f)).position(0)
        glEnableVertexAttribArray(pos)
        glVertexAttribPointer(pos,2,GL_FLOAT,false,0,quad)
        glViewport(0,0,1920,1080)
        val names = IntArray(1)
        glGenTextures(1,names,0)
        glBindTexture(GL_TEXTURE_EXTERNAL_OES,names[0])
        glTexParameteri(GL_TEXTURE_EXTERNAL_OES,GL_TEXTURE_MIN_FILTER,GL_LINEAR)
        input = SurfaceTexture(names[0])
        input.setDefaultBufferSize(1920,1080)
        camera = Surface(input)
        input.setOnFrameAvailableListener({ draw() },handler)
    }
    private fun draw() {
        if (closed) return
        input.updateTexImage()
        val t = input.timestamp
        if (t - previous < 14000000L) return
        previous = t
        input.getTransformMatrix(matrix)
        glUniformMatrix4fv(uniform,1,false,matrix,0)
        glDrawArrays(GL_TRIANGLE_STRIP,0,4)
        EGLExt.eglPresentationTimeANDROID(display,window,t)
        eglSwapBuffers(display,window)
    }
    fun close() {
        closed = true
        camera.release()
        input.release()
        eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT)
        eglDestroySurface(display,window)
        eglDestroyContext(display,context)
        eglTerminate(display)
    }
}
