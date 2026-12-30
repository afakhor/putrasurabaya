// [SLOWFAST] Fast/slow-moving dari mutasi stok asli 30 hari.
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
