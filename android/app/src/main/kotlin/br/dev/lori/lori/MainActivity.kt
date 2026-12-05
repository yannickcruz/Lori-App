package br.dev.lori.lori

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.PowerManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    companion object {
        private const val TELEMETRY_CHANNEL = "br.dev.lori.lori/telemetry"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            TELEMETRY_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getTelemetrySnapshot" -> result.success(readTelemetrySnapshot())
                else -> result.notImplemented()
            }
        }
    }

    private fun readTelemetrySnapshot(): Map<String, Any?> {
        val memInfo = Debug.MemoryInfo()
        Debug.getMemoryInfo(memInfo)
        val processPssKb = memInfo.totalPss

        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val sysMem = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(sysMem)
        val systemAvailRamMb = if (am != null) (sysMem.availMem / (1024L * 1024L)).toInt() else null
        val systemTotalRamMb = if (am != null) (sysMem.totalMem / (1024L * 1024L)).toInt() else null

        val batteryIntent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val rawTemp = batteryIntent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
            ?: Int.MIN_VALUE
        val batteryTempCelsius =
            if (rawTemp != Int.MIN_VALUE && rawTemp > -1000) rawTemp / 10.0 else null

        var thermalStatusCode: Int? = null
        var thermalStatusLabel: String? = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (pm != null) {
                val code = pm.currentThermalStatus
                thermalStatusCode = code
                thermalStatusLabel = mapThermalStatusLabel(code)
            }
        }

        val hasVulkanHardware =
            packageManager.hasSystemFeature(PackageManager.FEATURE_VULKAN_HARDWARE_LEVEL)
        val vulkanVersion = readVulkanFeatureVersion()
        val socModel = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val model = Build.SOC_MODEL
            if (model.isNullOrBlank() || model == Build.UNKNOWN) {
                "${Build.MANUFACTURER} ${Build.HARDWARE}".trim()
            } else {
                model.trim()
            }
        } else {
            "${Build.MANUFACTURER} ${Build.HARDWARE}".trim()
        }

        val cpuTempCelsius = readCpuTempCelsius()

        return mapOf(
            "processPssKb" to processPssKb,
            "systemAvailRamMb" to systemAvailRamMb,
            "systemTotalRamMb" to systemTotalRamMb,
            "batteryTempCelsius" to batteryTempCelsius,
            "cpuTempCelsius" to cpuTempCelsius,
            "thermalStatusCode" to thermalStatusCode,
            "thermalStatusLabel" to thermalStatusLabel,
            "hasVulkanHardware" to hasVulkanHardware,
            "vulkanVersion" to vulkanVersion,
            "socModel" to socModel,
            "deviceFingerprint" to "${Build.MANUFACTURER}:${Build.MODEL}:${Build.VERSION.SDK_INT}",
        )
    }

    private fun readCpuTempCelsius(): Double? {
        val keywords = listOf("cpu", "tsens", "soc", "ap", "cluster", "big", "little")
        var fallbackTemp: Double? = null
        for (i in 0 until 50) {
            try {
                val base = "/sys/class/thermal/thermal_zone$i"
                val tempFile = File("$base/temp")
                if (!tempFile.exists()) continue
                val raw = tempFile.readText().trim().toDoubleOrNull() ?: continue
                val celsius = if (abs(raw) > 200.0) raw / 1000.0 else raw
                if (celsius !in 5.0..120.0) continue

                val typeFile = File("$base/type")
                val zoneType = if (typeFile.exists()) {
                    typeFile.readText().trim().lowercase()
                } else {
                    ""
                }
                if (keywords.any { zoneType.contains(it) }) {
                    return celsius
                }
                if (fallbackTemp == null) {
                    fallbackTemp = celsius
                }
            } catch (_: Exception) {
                // SELinux or sysfs permissions may restrict thermal_zone access on some Android versions.
            }
        }
        return fallbackTemp
    }

    private fun readVulkanFeatureVersion(): String? {
        val features = packageManager.systemAvailableFeatures ?: return null
        for (info in features) {
            if (info.name == PackageManager.FEATURE_VULKAN_HARDWARE_VERSION) {
                val v = info.version
                if (v > 0) {
                    val major = (v shr 22) and 0x3FF
                    val minor = (v shr 12) and 0x3FF
                    val patch = v and 0xFFF
                    return "$major.$minor.$patch"
                }
            }
        }
        return null
    }

    private fun mapThermalStatusLabel(code: Int): String {
        return when (code) {
            PowerManager.THERMAL_STATUS_NONE -> "Normal"
            PowerManager.THERMAL_STATUS_LIGHT -> "Leve"
            PowerManager.THERMAL_STATUS_MODERATE -> "Moderada"
            PowerManager.THERMAL_STATUS_SEVERE -> "Severa"
            PowerManager.THERMAL_STATUS_CRITICAL -> "Crítica"
            PowerManager.THERMAL_STATUS_EMERGENCY -> "Emergência"
            PowerManager.THERMAL_STATUS_SHUTDOWN -> "Limite crítico"
            else -> "Desconhecida ($code)"
        }
    }
}
