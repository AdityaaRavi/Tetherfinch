package dev.tetherfinch

import android.hardware.camera2.CameraCharacteristics as C
import android.hardware.camera2.CameraManager
import android.media.MediaCodec
import android.util.Size

data class Lens(val id: String, val name: String, val caps: C) {
    val front = caps[C.LENS_FACING] == C.LENS_FACING_FRONT
    val orientation = caps[C.SENSOR_ORIENTATION] ?: 90
    val range = caps[C.CONTROL_ZOOM_RATIO_RANGE] ?: android.util.Range(1f,1f)
}

fun lenses(manager: CameraManager): List<Lens> {
    val ids = manager.cameraIdList.toMutableList()
    // Some S20 FE firmware exposes the telephoto as an additional Camera2 ID.
    if (android.os.Build.MODEL == "SM-G781V") {
        for (id in listOf("52","21")) if (id !in ids) ids.add(id)
    }
    val candidates = ids.mapNotNull { id ->
        runCatching {
            val c = manager.getCameraCharacteristics(id)
            val sizes = c[C.SCALER_STREAM_CONFIGURATION_MAP]!!.getOutputSizes(MediaCodec::class.java)
            if (Size(1920,1080) !in sizes) return@mapNotNull null
            val focal = c[C.LENS_INFO_AVAILABLE_FOCAL_LENGTHS]!!.first()
            val width = c[C.SENSOR_INFO_PHYSICAL_SIZE]!!.width
            Triple(id,c,focal / width)
        }.onFailure { android.util.Log.i("Tetherfinch","Camera2 $id unavailable: ${it.message}") }.getOrNull()
    }
    val rear = candidates.filter { it.second[C.LENS_FACING] == C.LENS_FACING_BACK }
    val main = rear.firstOrNull() ?: candidates.firstOrNull() ?: return emptyList()
    return buildList {
        rear.minByOrNull { it.third }?.takeIf { it.third < main.third * .82f }?.let {
            add(Lens(it.first,"Ultra",it.second))
        }
        if (rear.isNotEmpty()) add(Lens(main.first,"Main",main.second))
        rear.maxByOrNull { it.third }?.takeIf { it.third > main.third * 1.4f }?.let {
            add(Lens(it.first,"Tele",it.second))
        }
        candidates.firstOrNull { it.second[C.LENS_FACING] == C.LENS_FACING_FRONT }?.let {
            add(Lens(it.first,"Front",it.second))
        }
    }
}
