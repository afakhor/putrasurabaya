import 'package:flutter/services.dart';

// [PatenGate] Kata kunci pengaman trial offline untuk dicangkok:
// - Saklar di main.dart persis:
//     const bool PATEN_AKTIF = false;
//     const int BATAS_JAM_TRIAL = 48;
// - main() menyerahkan kedua nilai itu ke PatenGuard.atur() sebelum runApp,
//   jadi satu-satunya tempat mengubah saklar adalah main.dart.
// - Header trial persisten membungkus seluruh aplikasi dari
//   MaterialApp.builder: tampil sebelum login, sesudah login, semua role
//   dan route, dengan countdown hidup berkala + saat resumed.
// - Bila trial habis/terkunci saat aplikasi terbuka, header mengganti
//   isi aplikasi dengan halaman terkunci yang sama.
// - Saat saklar false tidak ada banner, timer, atau panggilan native.
bool _patenAktif = false;
int _batasJamTrial = 48;

bool get patenAktif => _patenAktif;
int get batasJamTrial => _batasJamTrial;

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

  /// Dipanggil sekali dari main() dengan PATEN_AKTIF dan BATAS_JAM_TRIAL.
  static void atur({required bool aktif, required int batasJam}) {
    _patenAktif = aktif;
    _batasJamTrial = batasJam;
  }

  static Future<HasilPaten> cek({
    DateTime? sekarang,
    int? awalWarisanMillis,
  }) async {
    if (!patenAktif) return HasilPaten.bebas;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('cek', {
        'batasJam': batasJamTrial,
        'sekarangMillis': (sekarang ?? DateTime.now()).millisecondsSinceEpoch,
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

/// [PatenGate] Format countdown header trial.
///
/// >=24 jam: hari+jam; <24 jam: jam+menit; <1 jam: menit.
/// Menit dibulatkan ke atas supaya sisa di bawah semenit tidak
/// tampil 0 menit sebelum benar-benar habis.
String formatSisaTrialPaten(Duration sisa) {
  if (sisa <= Duration.zero) return '0 menit';
  final totalMenit = (sisa.inSeconds + 59) ~/ 60;
  if (totalMenit >= 24 * 60) {
    final hari = totalMenit ~/ (24 * 60);
    final jam = (totalMenit % (24 * 60)) ~/ 60;
    return jam == 0 ? '$hari hari' : '$hari hari $jam jam';
  }
  if (totalMenit >= 60) {
    final jam = totalMenit ~/ 60;
    final menit = totalMenit % 60;
    return menit == 0 ? '$jam jam' : '$jam jam $menit menit';
  }
  return '$totalMenit menit';
}

enum TampilanPaten { sembunyi, banner, terkunci }

/// [PatenGate] Keputusan tampil header global.
///
/// Saklar mati selalu sembunyi. Hasil belum ada (cek awal berjalan)
/// tetap banner TRIAL. Hasil terkunci mengganti aplikasi dengan
/// halaman terkunci.
TampilanPaten keputusanTampilanPaten({
  required bool aktif,
  required HasilPaten? hasil,
}) {
  if (!aktif) return TampilanPaten.sembunyi;
  if (hasil?.terkunci == true) return TampilanPaten.terkunci;
  return TampilanPaten.banner;
}
