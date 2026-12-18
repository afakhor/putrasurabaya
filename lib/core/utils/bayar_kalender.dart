// [BAYAR-KALENDER] Hitungan murni pembayaran dari kalender.

/// Pilihan utama TUNAI/TF sesuai kata Wingchun, QRIS tetap ada.
const metodeBayarKalender = ['TUNAI', 'TF', 'QRIS'];

/// Keterangan metode persis: tunai = TUNAI, transfer = TF.
/// Nilai lama cash/CASH tampil TUNAI, transfer tampil TF,
/// credit/tempo tanpa pembayaran tidak mengarang keterangan.
String labelMetodeBayar(String? raw) {
  final s = (raw ?? '').trim().toLowerCase();
  if (s.contains('transfer') || s == 'tf' || s.endsWith(' tf')) return 'TF';
  if (s.contains('qris')) return 'QRIS';
  if (s.contains('tunai') || s.contains('cash')) return 'TUNAI';
  return '';
}

/// Nominal efektif tidak boleh melewati sisa.
double nominalEfektifBayar(double nominal, double sisa) {
  if (nominal <= 0 || sisa <= 0) return 0;
  return nominal > sisa ? sisa : nominal;
}

double sisaSesudahBayar(double sisa, double nominal) {
  final hasil = sisa - nominalEfektifBayar(nominal, sisa);
  return hasil < 0 ? 0 : hasil;
}

bool lunasSesudahBayar(double sisa, double nominal) =>
    sisa > 0 && sisaSesudahBayar(sisa, nominal) <= 0;

/// COD = lunas saat faktur dibuat. TITIP = tempo/DP/angsuran.
String sistemBayar(double total, double dibayarAwal) =>
    total > 0 && dibayarAwal >= total - 0.01 ? 'COD' : 'TITIP';

class BarisLogBayar {
  final DateTime tanggal;
  final double nominal;
  final String keterangan; // TUNAI / TF / QRIS
  final String jenis; // COD / DP / Angsuran / Pelunasan
  const BarisLogBayar(this.tanggal, this.nominal, this.keterangan, this.jenis);
}

typedef PembayaranTercatat = ({
  DateTime tanggal,
  double nominal,
  String? metode,
  String? notes,
});

/// Susun LOG PEMBAYARAN kronologis. Pembayaran awal/DP yang hanya ada
/// di header faktur diturunkan jadi baris log (tanpa menulis
/// debtPayments baru, jadi Cermin Laba tidak dobel hitung). Baris DP
/// yang sudah tercatat tidak diduplikasi.
List<BarisLogBayar> susunLogPembayaran({
  required String sistem,
  required double total,
  required double dibayarAwal,
  required DateTime tanggalAwal,
  required String? metodeAwal,
  required List<PembayaranTercatat> tercatat,
}) {
  final rows = <BarisLogBayar>[];
  var dpTercatat = 0.0;
  final urut = [...tercatat]..sort((a, b) => a.tanggal.compareTo(b.tanggal));
  for (final p in urut) {
    final notes = (p.notes ?? '').toLowerCase();
    if (p.nominal > 0 &&
        (notes.contains('dp') || notes.contains('uang muka'))) {
      dpTercatat += p.nominal;
    }
  }
  var jalan = dibayarAwal > dpTercatat ? dibayarAwal : dpTercatat;
  for (final p in urut) {
    if (p.nominal <= 0) continue;
    final notes = (p.notes ?? '').toLowerCase();
    final isDp = notes.contains('dp') || notes.contains('uang muka');
    if (!isDp) jalan += p.nominal;
    final jenis = isDp
        ? (sistem == 'COD' ? 'COD' : 'DP')
        : (jalan >= total - 0.01 && total > 0 ? 'Pelunasan' : 'Angsuran');
    rows.add(
        BarisLogBayar(p.tanggal, p.nominal, labelMetodeBayar(p.metode), jenis));
  }
  final awalBelumTercatat = dibayarAwal - dpTercatat;
  if (awalBelumTercatat > 0.01) {
    rows.add(BarisLogBayar(
      tanggalAwal,
      awalBelumTercatat,
      labelMetodeBayar(metodeAwal),
      sistem == 'COD' ? 'COD' : 'DP',
    ));
  }
  rows.sort((a, b) => a.tanggal.compareTo(b.tanggal));
  return rows;
}
