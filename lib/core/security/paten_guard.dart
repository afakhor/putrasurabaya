import 'package:flutter/services.dart';

// [PatenGate] Saklar masa coba offline. Tetap false sampai Wingchun siap
// menjual versi trial; main.dart memakai alias PATEN_AKTIF dari nilai ini.
const bool patenAktif = false;
const int batasJamTrial = 48;

class HasilPaten {
  final bool terkunci;
  final String alasan;
  final Duration sisa;
  final int awalMillis;
  final int terbesarMillis;

  const HasilPaten({
    required this.terkunci,
    this.alasan = '',
    this.sisa = Duration.zero,
    this.awalMillis = 0,
    this.terbesarMillis = 0,
  });

  static const bebas = HasilPaten(terkunci: false);
}

/// Jembatan Dart ke pemeriksaan native offline.
///
/// Saat [patenAktif] false, semua fungsi langsung kembali tanpa menyentuh
/// MethodChannel/native, jadi perilaku aplikasi persis seperti sebelumnya.
class PatenGuard {
  static const _channel = MethodChannel('putra_sby/paten');

  static Future<HasilPaten> cek({
    DateTime? sekarang,
    int? awalWarisanMillis,
  }) async {
    if (!patenAktif) return HasilPaten.bebas;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('cek', {
        'batasJam': batasJamTrial,
        'sekarangMillis':
            (sekarang ?? DateTime.now()).millisecondsSinceEpoch,
        'awalWarisanMillis': awalWarisanMillis ?? 0,
      });
      if (raw == null) {
        return const HasilPaten(
          terkunci: true,
          alasan: 'Lisensi rusak.',
        );
      }
      final kode = (raw['kode'] as num?)?.toInt() ?? 5;
      final sisaMillis = (raw['sisaMillis'] as num?)?.toInt() ?? 0;
      return HasilPaten(
        terkunci: kode != 0,
        alasan: switch (kode) {
          0 => '',
          1 => '',
          2 => 'Tanda tangan aplikasi tidak dikenal.',
          3 => 'Deteksi debugging ilegal.',
          4 => 'Lisensi rusak.',
          _ => 'Waktu perangkat tidak valid.',
        },
        sisa: Duration(milliseconds: sisaMillis < 0 ? 0 : sisaMillis),
        awalMillis: (raw['awalMillis'] as num?)?.toInt() ?? 0,
        terbesarMillis: (raw['terbesarMillis'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const HasilPaten(
        terkunci: true,
        alasan: 'Lisensi rusak.',
      );
    }
  }

  /// HMAC native untuk penanda yang disimpan di secure storage/prefs/file.
  /// Kuncinya diturunkan native dari tanda tangan aplikasi, bukan teks di Dart.
  static Future<String?> segel(String payload) async {
    if (!patenAktif) return null;
    try {
      return await _channel.invokeMethod<String>('segel', {
        'payload': payload,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<bool> verifikasi(String payload, String mac) async {
    if (!patenAktif) return false;
    try {
      return await _channel.invokeMethod<bool>('verifikasi', {
            'payload': payload,
            'mac': mac,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
