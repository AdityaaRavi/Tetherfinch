package dev.tetherfinch

import android.hardware.usb.UsbManager
import java.io.OutputStream
import java.nio.ByteBuffer

fun UsbManager.tetherfinch() = accessoryList?.firstOrNull {
    it.manufacturer == "Tetherfinch" && it.model == "Tetherfinch USB"
}

// USB reads consume whole transfers. Session tags discard late frames from an
// earlier run. Short packets end each transfer, including a 512-byte multiple.
class AccessoryOutput(private val target: OutputStream, tag: String) : OutputStream() {
    private val packet = ByteBuffer.allocate(16384).apply { put(tag.toByteArray(Charsets.US_ASCII)) }
    override fun write(value: Int) = write(byteArrayOf(value.toByte()),0,1)
    override fun write(bytes: ByteArray, offset: Int, length: Int) {
        var pos = offset
        val end = offset + length
        while (pos < end) {
            val n = minOf(end-pos,16384-18)
            packet.position(16)
            packet.putShort(n.toShort())
            packet.put(bytes,pos,n)
            if (packet.position() < packet.capacity() && packet.position() % 64 == 0) packet.put(0)
            synchronized(target) { target.write(packet.array(),0,packet.position()) }
            pos += n
        }
    }
}
