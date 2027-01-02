import 'dart:convert';
import '../database/local_database.dart';

const String bskrMarker = 'BSKR';
const int bskrFormatVersion = 1;

class BskrInfo {
  final String app;
  final int format;
  final String dibuat;
  final Map<String, int> jumlahPerTabel;
  const BskrInfo(this.app, this.format, this.dibuat, this.jumlahPerTabel);
  int get totalBaris =>
      jumlahPerTabel.values.fold(0, (a, b) => a + b);
}

Map<String, dynamic> bskrBungkus({
  required String app,
  required Map<String, List<Map<String, Object?>>> tabel,
  DateTime? dibuat,
}) {
  return {
    'marker': bskrMarker,
    'app': app,
    'format': bskrFormatVersion,
    'dibuat': (dibuat ?? DateTime.now()).toIso8601String(),
    'tabel': tabel,
  };
}

BskrInfo bskrPeriksa(String isi, {required String appHarapan}) {
  final Object? mentah;
  try {
    mentah = jsonDecode(isi);
  } catch (_) {
    throw const FormatException('File rusak / bukan .bskr');
  }
  if (mentah is! Map<String, dynamic>) {
    throw const FormatException('File rusak / bukan .bskr');
  }
  if (mentah['marker'] != bskrMarker) {
    throw const FormatException('Bukan file .bskr');
  }
  if (mentah['app'] != appHarapan) {
    throw FormatException('File milik aplikasi lain: ${mentah['app']}');
  }
  final format = mentah['format'];
  if (format is! int || format > bskrFormatVersion) {
    throw const FormatException('Format .bskr tidak dikenal');
  }
  final tabel = mentah['tabel'];
  if (tabel is! Map<String, dynamic>) {
    throw const FormatException('Isi .bskr rusak');
  }
  final jumlah = <String, int>{};
  for (final e in tabel.entries) {
    if (e.value is! List) {
      throw FormatException('Tabel ${e.key} rusak');
    }
    jumlah[e.key] = (e.value as List).length;
  }
  return BskrInfo(
      appHarapan, format, '${mentah['dibuat'] ?? '-'}', jumlah);
}

class BskrService {
  final LocalDatabase db;
  final String app;
  const BskrService(this.db, {required this.app});

  Future<List<String>> _namaTabel() async {
    final rows = await db.customSelect(
      "SELECT name FROM sqlite_master WHERE type='table' "
      "AND name NOT LIKE 'sqlite_%' AND name != 'drift_schema'",
    ).get();
    // [GPS-CAMERA] foto absen tidak ikut .bskr: tabelnya dikecualikan
    // dari ekspor dan tidak ditimpa saat impor.
    return rows.map((r) => r.read<String>('name')).where((n) => n != 'kunjungan_absens').toList()..sort();
  }

  Future<String> ekspor() async {
    final tabel = <String, List<Map<String, Object?>>>{};
    for (final nama in await _namaTabel()) {
      final rows =
          await db.customSelect('SELECT * FROM "$nama"').get();
      tabel[nama] = rows.map((r) => r.data).toList();
    }
    await db.auditLogDao.catat(userId: 'owner-01', aksi: 'BSKR_EKSPOR', judul: 'Ekspor .bskr', deskripsi: '${tabel.length} tabel');
    return jsonEncode(bskrBungkus(app: app, tabel: tabel));
  }

  Future<BskrInfo> periksa(String isi) async =>
      bskrPeriksa(isi, appHarapan: app);

  Future<void> impor(String isi) async {
    bskrPeriksa(isi, appHarapan: app);
    final data = jsonDecode(isi) as Map<String, dynamic>;
    final tabel = data['tabel'] as Map<String, dynamic>;
    final dikenal = (await _namaTabel()).toSet();
    await db.transaction(() async {
      await db.customStatement('PRAGMA defer_foreign_keys = ON');
      for (final nama in dikenal) {
        if (tabel.containsKey(nama)) {
          await db.customStatement('DELETE FROM "$nama"');
        }
      }
      for (final e in tabel.entries) {
        if (!dikenal.contains(e.key)) continue;
        // File .bskr lama boleh membawa kolom yang sudah dihapus
        // dari skema (mis. rak/SKU barang): saring ke kolom yang
        // ada sekarang supaya restore lama tetap jalan.
        final info = await db
            .customSelect('PRAGMA table_info("${e.key}")')
            .get();
        final kolomAda = info.map((r) => r.read<String>('name')).toSet();
        for (final baris in e.value as List) {
          final kolom = (baris as Map<String, dynamic>)
              .keys
              .where(kolomAda.contains)
              .toList();
          if (kolom.isEmpty) continue;
          final tanda = List.filled(kolom.length, '?').join(',');
          await db.customStatement(
            'INSERT INTO "${e.key}" '
            '(${kolom.map((k) => '"$k"').join(',')}) VALUES ($tanda)',
            kolom.map((k) => baris[k]).toList(),
          );
        }
      }
    });
    await db.auditLogDao.catat(userId: 'owner-01', aksi: 'BSKR_IMPOR', judul: 'Impor .bskr menimpa data', deskripsi: '${tabel.length} tabel', fraud: true);
  }
}
