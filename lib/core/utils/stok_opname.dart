// [STOK-OPNAME-LENGKAP] Hitungan murni sesi opname realtime.
// Simpan tetap lewat StockMutationDao.catatOpname jalur lama.

class BarisOpnameHitung {
  final double stokProgram;
  final double? stokFisik;
  final double hppMa;
  const BarisOpnameHitung({
    required this.stokProgram,
    required this.stokFisik,
    required this.hppMa,
  });

  bool get sudahDihitung => stokFisik != null;
  double get selisih => sudahDihitung ? stokFisik! - stokProgram : 0;
  double get nilaiSelisih => selisih * hppMa;
  bool get cocok => sudahDihitung && selisih == 0;
}

class RingkasanOpname {
  final int dihitung;
  final int cocok;
  final int selisih;
  final double nilaiPlus;
  final double nilaiMinus;
  const RingkasanOpname({
    required this.dihitung,
    required this.cocok,
    required this.selisih,
    required this.nilaiPlus,
    required this.nilaiMinus,
  });

  double get nilaiNet => nilaiPlus + nilaiMinus;
}

RingkasanOpname ringkasanSesiOpname(List<BarisOpnameHitung> baris) {
  var dihitung = 0;
  var cocok = 0;
  var selisih = 0;
  var plus = 0.0;
  var minus = 0.0;
  for (final b in baris) {
    if (!b.sudahDihitung) continue;
    dihitung++;
    if (b.cocok) {
      cocok++;
    } else {
      selisih++;
      if (b.nilaiSelisih > 0) {
        plus += b.nilaiSelisih;
      } else {
        minus += b.nilaiSelisih;
      }
    }
  }
  return RingkasanOpname(
    dihitung: dihitung,
    cocok: cocok,
    selisih: selisih,
    nilaiPlus: plus,
    nilaiMinus: minus,
  );
}

/// Hari sejak opname terakhir; null = belum pernah diopname.
int? hariSejakOpname(DateTime? terakhir, DateTime sekarang) {
  if (terakhir == null) return null;
  final a = DateTime(terakhir.year, terakhir.month, terakhir.day);
  final b = DateTime(sekarang.year, sekarang.month, sekarang.day);
  final hari = b.difference(a).inDays;
  return hari < 0 ? 0 : hari;
}

/// Urut pengingat: belum pernah dulu, lalu opname paling lama.
/// Nilai map null berarti belum pernah diopname.
List<String> urutLamaTidakDiopname(Map<String, DateTime?> terakhirPerBarang) {
  final ids = terakhirPerBarang.keys.toList();
  ids.sort((a, b) {
    final ta = terakhirPerBarang[a];
    final tb = terakhirPerBarang[b];
    if (ta == null && tb == null) return a.compareTo(b);
    if (ta == null) return -1;
    if (tb == null) return 1;
    final c = ta.compareTo(tb);
    return c != 0 ? c : a.compareTo(b);
  });
  return ids;
}

String teksAngkaOpname(double nilai) {
  if (nilai == nilai.roundToDouble()) return nilai.toInt().toString();
  return nilai.toString().replaceAll('.', ',');
}
