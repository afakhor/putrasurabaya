package com.example.iposapk

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// [PENGAMAN-OFFLINE] Jembatan ke pemeriksaan native. Nama kelas/metode
// dipertahankan di proguard-rules.pro karena JNI mencarinya berdasarkan nama.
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
                        else -> result.notImplemented()
                    }
                } catch (e: Throwable) {
                    result.error("paten", e.message, null)
                }
            }
    }
}
