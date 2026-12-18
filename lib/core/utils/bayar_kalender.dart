// [BAYAR-KALENDER] Hitungan murni pembayaran dari kalender.

const metodeBayarKalender = ['TUNAI', 'TRANSFER', 'QRIS'];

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
