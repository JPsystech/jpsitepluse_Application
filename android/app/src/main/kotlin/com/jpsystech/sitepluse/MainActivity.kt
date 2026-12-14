package com.jpsystech.sitepluse

import android.content.Context
import android.content.ContentValues
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val deviceHealthChannel = "com.jpsystech.sitepluse/device_health"
    private val downloadsChannel = "com.jpsystech.sitepluse/downloads"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceHealthChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isIgnoringBatteryOptimizations" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(powerManager.isIgnoringBatteryOptimizations(packageName))
                    }
                    "getBatteryStatus" -> {
                        val batteryManager = getSystemService(Context.BATTERY_SERVICE) as BatteryManager
                        val level = batteryManager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)
                        val batteryIntent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                        val status = batteryIntent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                        val isCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                            status == BatteryManager.BATTERY_STATUS_FULL
                        result.success(
                            mapOf(
                                "percent" to level.takeIf { it in 0..100 },
                                "isCharging" to isCharging,
                            ),
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadsChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "saveFileToDownloads" && call.method != "savePdfToDownloads") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val rawFileName = call.argument<String>("fileName")
                val rawMimeType = call.argument<String>("mimeType") ?: ""
                val bytes = call.argument<ByteArray>("bytes")
                if (rawFileName.isNullOrBlank() || bytes == null) {
                    result.error("invalid_arguments", "A file name and file bytes are required.", null)
                    return@setMethodCallHandler
                }
                val fileName = rawFileName.trim()
                val mimeType = resolveDownloadMimeType(fileName, rawMimeType)
                try {
                    val savedName: String
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        savedName = uniqueMediaStoreDownloadName(fileName)
                        val values = ContentValues().apply {
                            put(MediaStore.Downloads.DISPLAY_NAME, savedName)
                            put(MediaStore.Downloads.MIME_TYPE, mimeType)
                            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                            put(MediaStore.Downloads.IS_PENDING, 1)
                        }
                        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                            ?: throw IllegalStateException("Unable to create the download file")
                        try {
                            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                                ?: throw IllegalStateException("Unable to open the download file")
                            values.clear()
                            values.put(MediaStore.Downloads.IS_PENDING, 0)
                            contentResolver.update(uri, values, null, null)
                        } catch (error: Exception) {
                            contentResolver.delete(uri, null, null)
                            throw error
                        }
                    } else {
                        val downloads = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                        if (!downloads.exists() && !downloads.mkdirs()) {
                            throw IllegalStateException("Unable to access the Downloads folder")
                        }
                        savedName = uniqueLegacyDownloadName(downloads, fileName)
                        downloads.resolve(savedName).outputStream().use { it.write(bytes) }
                    }
                    result.success(savedName)
                } catch (error: Exception) {
                    result.error("save_failed", error.message ?: "Unable to save the file", null)
                }
            }
    }

    private fun resolveDownloadMimeType(fileName: String, rawMimeType: String): String {
        val ext = fileName.substringAfterLast('.', "").lowercase()
        val fromExt = when (ext) {
            "pdf" -> "application/pdf"
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "bmp" -> "image/bmp"
            "doc" -> "application/msword"
            "docx" -> "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            else -> if (ext.isNotEmpty()) MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) else null
        }
        if (!fromExt.isNullOrBlank()) return fromExt
        val cleaned = rawMimeType.trim().lowercase().substringBefore(';').trim()
        return if (cleaned.isNotBlank()) cleaned else "application/octet-stream"
    }

    private fun splitStemAndExt(fileName: String): Pair<String, String> {
        val dot = fileName.lastIndexOf('.')
        return if (dot > 0 && dot < fileName.length - 1) {
            fileName.substring(0, dot) to fileName.substring(dot)
        } else {
            fileName to ""
        }
    }

    private fun uniqueMediaStoreDownloadName(fileName: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return fileName
        val (stem, ext) = splitStemAndExt(fileName)
        val existing = HashSet<String>()
        val projection = arrayOf(MediaStore.Downloads.DISPLAY_NAME)
        val selection = "${MediaStore.Downloads.DISPLAY_NAME} LIKE ?"
        val selectionArgs = arrayOf("$stem%$ext")
        try {
            contentResolver.query(
                MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                projection,
                selection,
                selectionArgs,
                null,
            )?.use { cursor ->
                val nameCol = cursor.getColumnIndex(MediaStore.Downloads.DISPLAY_NAME)
                while (cursor.moveToNext()) {
                    if (nameCol >= 0) {
                        cursor.getString(nameCol)?.let { existing.add(it.lowercase()) }
                    }
                }
            }
        } catch (_: Exception) {
            // Fall through and let MediaStore handle naming if query is restricted
        }
        if (!existing.contains(fileName.lowercase())) return fileName
        var counter = 1
        while (counter < 1000) {
            val candidate = "$stem ($counter)$ext"
            if (!existing.contains(candidate.lowercase())) return candidate
            counter++
        }
        return "${stem}_${System.currentTimeMillis()}$ext"
    }

    private fun uniqueLegacyDownloadName(dir: java.io.File, fileName: String): String {
        if (!dir.resolve(fileName).exists()) return fileName
        val (stem, ext) = splitStemAndExt(fileName)
        var counter = 1
        while (counter < 1000) {
            val candidate = "$stem ($counter)$ext"
            if (!dir.resolve(candidate).exists()) return candidate
            counter++
        }
        return "${stem}_${System.currentTimeMillis()}$ext"
    }
}
