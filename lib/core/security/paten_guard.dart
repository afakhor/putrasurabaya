import 'package:flutter/services.dart';

// [PatenGate] Saklar masa coba offline ada di main.dart:
//   const bool PATEN_AKTIF = false;
//   const int BATAS_JAM_TRIAL = 48;
// main() menyerahkan kedua nilai itu ke PatenGuard.atur() sebelum runApp,
// jadi satu-satunya tempat mengubah saklar adalah main.dart.
bool _patenAktif = false;
int _batasJamTrial = 48;

bool get patenAktif => _patenAktif;
int get batasJamTrial => _batasJamTrial;

// [PatenGate per build] Workflow menyuntikkan ID unik tiap build ulang
// lewat --dart-define=WCUN_BUILD_ID=r<run>a<attempt>-<sha7>. Customer
// tidak bisa memilihnya dari UI. Build lokal/manual tanpa ID memakai
// identitas legacy tetap, jadi tidak mengulang trial setiap aplikasi
// dibuka dan tetap membaca penanda global lama.
const String idBuildPatenMentah =
    String.fromEnvironment('WCUN_BUILD_ID', defaultValue: 'legacy');
const String idBuildPatenLegacy = 'legacy';

String normalisasiIdBuildPaten(String? mentah) {
  final bersih = (mentah ?? '')
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^[_-]+|[_-]+$'), '');
  if (bersih.isEmpty) return idBuildPatenLegacy;
  return bersih.length <= 64 ? bersih : bersih.substring(0, 64);
}

String get idBuildPaten => normalisasiIdBuildPaten(idBuildPatenMentah);
bool get idBuildPatenAdalahLegacy => idBuildPaten == idBuildPatenLegacy;

String kunciSecurePaten([String? buildId]) {
  final id = normalisasiIdBuildPaten(buildId ?? idBuildPaten);
  return id == idBuildPatenLegacy ? 'sys_core_v4' : 'sys_core_v5_$id';
}

String kunciPrefsPaten([String? buildId]) {
  final id = normalisasiIdBuildPaten(buildId ?? idBuildPaten);
  return id == idBuildPatenLegacy ? 'first_run_v4' : 'first_run_v5_$id';
}

String namaFileDokumenPaten([String? buildId]) {
  final id = normalisasiIdBuildPaten(buildId ?? idBuildPaten);
  return id == idBuildPatenLegacy
      ? '.sys_data_cache_v4'
      : '.sys_data_cache_v5_$id';
}

String payloadPenandaPaten({
  required String buildId,
  required int awalMillis,
  required int terbesarMillis,
}) {
  final id = normalisasiIdBuildPaten(buildId);
  return id == idBuildPatenLegacy
      ? 'v2.$awalMillis.$terbesarMillis'
      : 'v3.$id.$awalMillis.$terbesarMillis';
}

({String buildId, int awalMillis, int terbesarMillis, String payload, String mac})?
    uraiPenandaPatenV3(String token) {
  final bagian = token.trim().split('.');
  // ID build workflow memakai '-' sebagai pemisah sha, bukan '.', jadi
  // format v3 selalu tepat lima bagian.
  if (bagian.length != 5 || bagian[0] != 'v3') return null;
  final buildId = normalisasiIdBuildPaten(bagian[1]);
  final awal = int.tryParse(bagian[2]);
  final terbesar = int.tryParse(bagian[3]);
  if (buildId == idBuildPatenLegacy ||
      bagian[1] != buildId ||
      awal == null ||
      terbesar == null ||
      awal <= 0 ||
      terbesar < awal ||
      bagian[4].isEmpty) {
    return null;
  }
  return (
    buildId: buildId,
    awalMillis: awal,
    terbesarMillis: terbesar,
    payload: 'v3.$buildId.$awal.$terbesar',
    mac: bagian[4],
  );
}

class KeputusanTrialPaten {
  final bool terkunci;
  final bool rusak;
  final Duration sisa;
  final int awalMillis;
  final int terbesarMillis;

  const KeputusanTrialPaten({
    required this.terkunci,
    this.rusak = false,
    this.sisa = Duration.zero,
    this.awalMillis = 0,
    this.terbesarMillis = 0,
  });
}

KeputusanTrialPaten nilaiTrialPaten({
  required bool aktif,
  required int sekarangMillis,
  required int batasJam,
  int? awalMillis,
  int? terbesarMillis,
  bool rusak = false,
}) {
  if (!aktif) {
    return KeputusanTrialPaten(
      terkunci: false,
      sisa: Duration(hours: batasJam),
    );
  }
  if (rusak) {
    return const KeputusanTrialPaten(terkunci: true, rusak: true);
  }
  final awal = awalMillis ?? sekarangMillis;
  if (awal <= 0 ||
      (awal > sekarangMillis + const Duration(hours: 1).inMilliseconds &&
          (terbesarMillis == null || terbesarMillis <= awal))) {
    return KeputusanTrialPaten(
      terkunci: true,
      rusak: true,
      awalMillis: awal,
      terbesarMillis: terbesarMillis ?? awal,
    );
  }
  final terbesar = [
    sekarangMillis,
    awal,
    terbesarMillis ?? awal,
  ].reduce((a, b) => a > b ? a : b);
  final sisaMillis =
      awal + Duration(hours: batasJam).inMilliseconds - terbesar;
  return KeputusanTrialPaten(
    terkunci: sisaMillis <= 0,
    sisa: Duration(milliseconds: sisaMillis < 0 ? 0 : sisaMillis),
    awalMillis: awal,
    terbesarMillis: terbesar,
  );
}

/// Model murni buku penanda per build untuk menguji aturan PatenGate.
/// Penyimpanan nyata tetap secure storage/prefs/Documents/native, tetapi
/// semuanya memakai kunci per build dari helper di atas.
class BukuTrialPerBuild {
  final Map<String, ({int awalMillis, int terbesarMillis})> _penanda = {};
  final Set<String> _rusak = {};

  void tandaiRusak(String buildId) {
    _rusak.add(normalisasiIdBuildPaten(buildId));
  }

  KeputusanTrialPaten cek({
    required bool aktif,
    required String buildId,
    required int sekarangMillis,
    required int batasJam,
  }) {
    final id = normalisasiIdBuildPaten(buildId);
    final lama = _penanda[id];
    final hasil = nilaiTrialPaten(
      aktif: aktif,
      sekarangMillis: sekarangMillis,
      batasJam: batasJam,
      awalMillis: lama?.awalMillis,
      terbesarMillis: lama?.terbesarMillis,
      rusak: _rusak.contains(id),
    );
    if (aktif && !hasil.rusak) {
      _penanda[id] = (
        awalMillis: hasil.awalMillis,
        terbesarMillis: hasil.terbesarMillis,
      );
    }
    return hasil;
  }
}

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
    String? buildId,
  }) async {
    if (!patenAktif) return HasilPaten.bebas;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('cek', {
        'batasJam': batasJamTrial,
        'sekarangMillis':
            (sekarang ?? DateTime.now()).millisecondsSinceEpoch,
        'awalWarisanMillis': awalWarisanMillis ?? 0,
        'buildId': normalisasiIdBuildPaten(buildId ?? idBuildPaten),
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
