// [DASHBOARD-SALESMAN] Hitungan murni Dashboard Salesman.

typedef OmsetTx = ({DateTime tanggal, double total});

bool statusOmsetValid(String status) {
  final s = status.trim().toLowerCase();
  return s != 'void' &&
      s != 'voided' &&
      s != 'cancelled' &&
      s != 'canceled' &&
      s != 'batal' &&
      s != 'dibatalkan';
}

/// Omset [mulai, sebelum) — batas akhir eksklusif.
double omsetRentang(List<OmsetTx> tx, DateTime mulai, DateTime sebelum) => tx
    .where((t) => !t.tanggal.isBefore(mulai) && t.tanggal.isBefore(sebelum))
    .fold(0.0, (s, t) => s + t.total);

/// Kumulatif omset per hari, tanggal 1 s/d [sampaiHari] bulan itu.
List<double> omsetKumulatifHarian(
    List<OmsetTx> tx, int tahun, int bulan, int sampaiHari) {
  final hasil = <double>[];
  var jalan = 0.0;
  for (var hari = 1; hari <= sampaiHari; hari++) {
    jalan += omsetRentang(
        tx, DateTime(tahun, bulan, hari), DateTime(tahun, bulan, hari + 1));
    hasil.add(jalan);
  }
  return hasil;
}

/// Kumulatif omset per bulan, Januari s/d [sampaiBulan] tahun itu.
List<double> omsetKumulatifBulanan(
    List<OmsetTx> tx, int tahun, int sampaiBulan) {
  final hasil = <double>[];
  var jalan = 0.0;
  for (var bulan = 1; bulan <= sampaiBulan; bulan++) {
    jalan +=
        omsetRentang(tx, DateTime(tahun, bulan), DateTime(tahun, bulan + 1));
    hasil.add(jalan);
  }
  return hasil;
}

double persenTarget(double akumulasi, double target) =>
    target <= 0 ? 0 : (akumulasi / target * 100);

/// Fast moving = ada qty terjual dalam 30 hari terakhir.
/// Slow moving = tidak ada penjualan dalam 30 hari terakhir.
bool isFastMoving(double qtyTerjual30Hari) => qtyTerjual30Hari > 0;

/// Sisa tagihan: kolom remainingAmount utama, remaining cadangan lama.
double sisaTagihan(double remainingAmount, double remaining) =>
    remainingAmount > 0 ? remainingAmount : (remaining > 0 ? remaining : 0);

bool tagihanLunas(String status, double sisa) {
  final s = status.trim().toLowerCase();
  return sisa <= 0 || s == 'lunas' || s == 'paid' || s == 'selesai';
}
