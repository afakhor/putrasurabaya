package com.example.iposapk

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import java.io.File

object PatenNative {
    init {
        System.loadLibrary("paten")
    }

    external fun nativeCek(
        context: android.content.Context,
        expected: String,
        batasJam: Long,
        sekarangMillis: Long,
        awalWarisanMillis: Long,
        buildId: String
    ): LongArray

    external fun nativeSegel(
        context: android.content.Context,
        payload: String
    ): String?

    external fun nativeVerifikasi(
        context: android.content.Context,
        payload: String,
        mac: String
    ): Boolean
}

class MainActivity : FlutterActivity() {
    private var hasilIzinMedia: MethodChannel.Result? = null

    private fun izinMediaNama(): String =
        if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES
        else Manifest.permission.READ_EXTERNAL_STORAGE

    private fun izinMediaDiberikan(): Boolean =
        Build.VERSION.SDK_INT < 23 ||
            ContextCompat.checkSelfPermission(this, izinMediaNama()) ==
                PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 4711) {
            hasilIzinMedia?.success(izinMediaDiberikan())
            hasilIzinMedia = null
        }
    }

    private fun penandaLuarBaca(nama: String): String? {
        if (Build.VERSION.SDK_INT >= 29) {
            val koleksi = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL)
            contentResolver.query(
                koleksi,
                arrayOf(MediaStore.Downloads._ID),
                "${MediaStore.Downloads.DISPLAY_NAME} = ?",
                arrayOf(nama),
                null
            )?.use { kursor ->
                while (kursor.moveToNext()) {
                    val uri = Uri.withAppendedPath(koleksi, kursor.getLong(0).toString())
                    try {
                        val isi = contentResolver.openInputStream(uri)
                            ?.bufferedReader()?.readText()?.trim()
                        if (!isi.isNullOrEmpty()) return isi
                    } catch (_: Exception) {}
                }
            }
            return null
        }
        val berkas = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            nama
        )
        return if (berkas.exists()) berkas.readText().trim().ifEmpty { null } else null
    }

    private fun penandaLuarTulis(nama: String, isi: String): Boolean {
        if (penandaLuarBaca(nama) != null) return true
        if (Build.VERSION.SDK_INT >= 29) {
            val nilai = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, nama)
                put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = contentResolver.insert(
                MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL), nilai
            ) ?: return false
            contentResolver.openOutputStream(uri)?.use { it.write(isi.toByteArray()) }
                ?: return false
            return true
        }
        val berkas = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            nama
        )
        berkas.writeText(isi)
        return true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "putra_sby/paten")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "cek" -> {
                            val hasil = PatenNative.nativeCek(
                                applicationContext,
                                BuildConfig.WCUN_CERT_SHA256,
                                (call.argument<Number>("batasJam")?.toLong() ?: 48L),
                                (call.argument<Number>("sekarangMillis")?.toLong()
                                    ?: System.currentTimeMillis()),
                                (call.argument<Number>("awalWarisanMillis")?.toLong() ?: 0L),
                                call.argument<String>("buildId") ?: "legacy"
                            )
                            result.success(
                                mapOf(
                                    "kode" to hasil[0],
                                    "awalMillis" to hasil[1],
                                    "terbesarMillis" to hasil[2],
                                    "sisaMillis" to hasil[3]
                                )
                            )
                        }
                        "segel" -> result.success(
                            PatenNative.nativeSegel(
                                applicationContext,
                                call.argument<String>("payload") ?: ""
                            )
                        )
                        "verifikasi" -> result.success(
                            PatenNative.nativeVerifikasi(
                                applicationContext,
                                call.argument<String>("payload") ?: "",
                                call.argument<String>("mac") ?: ""
                            )
                        )
                        "izinMedia" -> result.success(izinMediaDiberikan())
                        "mintaIzinMedia" -> {
                            if (izinMediaDiberikan()) {
                                result.success(true)
                            } else {
                                getSharedPreferences("paten_izin", MODE_PRIVATE)
                                    .edit().putBoolean("pernah_minta", true).apply()
                                hasilIzinMedia = result
                                ActivityCompat.requestPermissions(
                                    this, arrayOf(izinMediaNama()), 4711
                                )
                            }
                        }
                        "izinMediaPermanen" -> {
                            val pernah = getSharedPreferences("paten_izin", MODE_PRIVATE)
                                .getBoolean("pernah_minta", false)
                            result.success(
                                pernah && !izinMediaDiberikan() &&
                                    !ActivityCompat.shouldShowRequestPermissionRationale(
                                        this, izinMediaNama()
                                    )
                            )
                        }
                        "bukaPengaturanIzin" -> {
                            startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(null)
                        }
                        "penandaLuarBaca" -> result.success(
                            penandaLuarBaca(call.argument<String>("nama") ?: "")
                        )
                        "penandaLuarTulis" -> result.success(
                            penandaLuarTulis(
                                call.argument<String>("nama") ?: "",
                                call.argument<String>("isi") ?: ""
                            )
                        )
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("paten", e.message, null)
                }
            }
    }
}
