// [SLOWFAST] Fast/slow-moving dari mutasi stok asli 30 hari.
// Paket: mutasi penjualan tercatat di item isi, jadi terjual paket
// dibaca dari baris faktur customer (transactionItems), stok kini =
// bisa-berapa-paket dari bahan pembatas.
class SlowFast {
  final double terjual30;
  final double turnover;
  final double? daysOfStock;
  final String kelas;
  const SlowFast(this.terjual30, this.turnover, this.daysOfStock, this.kelas);
}

SlowFast _slowFastDari({
  required double terjual30,
  required double stokKini,
  required double rataStok,
}) {
  final turnover = rataStok > 0 ? terjual30 / rataStok : 0.0;
  final perHari = terjual30 / 30;
  final days = perHari > 0 ? (stokKini > 0 ? stokKini / perHari : 0.0) : null;
  final kelas = terjual30 <= 0
      ? 'Tidur-Mati'
      : (turnover >= 1 || (days != null && days <= 30))
          ? 'Fast Moving'
          : 'Slow Moving';
  return SlowFast(terjual30, turnover, days, kelas);
}

SlowFast hitungSlowFast({
  required double stokKini,
  required List<
          ({String type, double quantity, double stockAfter, DateTime date})>
      mutasi,
  DateTime? kini,
}) {
  final now = kini ?? DateTime.now();
  final mulai = now.subtract(const Duration(days: 30));
  var terjual = 0.0;
  final stokHarian = <double>[];
  for (final m in mutasi) {
    if (m.date.isBefore(mulai)) continue;
    if (m.type == 'penjualan' && m.quantity < 0) terjual += -m.quantity;
    if (m.stockAfter > 0) stokHarian.add(m.stockAfter);
  }
  final rataStok = stokHarian.isEmpty
      ? (stokKini > 0 ? stokKini : 0.0)
      : stokHarian.reduce((a, b) => a + b) / stokHarian.length;
  return _slowFastDari(
      terjual30: terjual, stokKini: stokKini, rataStok: rataStok);
}

/// [SLOWFAST-PAKET] Slowfast satu paket. [bisaPaket] = stok paket
/// kini (bahan pembatas). [penjualan] = baris faktur customer untuk
/// paket ini, qty sudah dalam satuan dasar paket, status faktur
/// disertakan; faktur void/batal tidak dihitung terjual. Riwayat
/// bisa-paket harian tidak dicatat, rata stok memakai bisa-paket
/// kini, kelas/turnover/days-of-stock sama seperti barang biasa.
SlowFast hitungSlowFastPaket({
  required double bisaPaket,
  required List<({double qty, DateTime date, String status})> penjualan,
  DateTime? kini,
}) {
  final now = kini ?? DateTime.now();
  final mulai = now.subtract(const Duration(days: 30));
  const statusVoid = {'void', 'VOID', 'CANCELLED', 'Batal'};
  var terjual = 0.0;
  for (final j in penjualan) {
    if (j.date.isBefore(mulai)) continue;
    if (statusVoid.contains(j.status)) continue;
    if (j.qty > 0) terjual += j.qty;
  }
  return _slowFastDari(
    terjual30: terjual,
    stokKini: bisaPaket,
    rataStok: bisaPaket > 0 ? bisaPaket : 0.0,
  );
}
