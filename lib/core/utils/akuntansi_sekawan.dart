/// [GRAFT-SEKAWAN] Akuntansi, peringatan, aturan validasi.
/// Hitungan murni, jurnal selalu seimbang debit = kredit.
class BarisJurnal {
  final DateTime tanggal;
  final String akun, keterangan;
  final double debit, kredit;
  const BarisJurnal(this.tanggal, this.akun, this.debit, this.kredit,
      this.keterangan);
}

List<BarisJurnal> jurnalPenjualan(DateTime t, String ket, double total,
    double dibayar, double hpp) {
  final sisa = total - dibayar;
  return [
    if (dibayar > 0) BarisJurnal(t, 'Kas', dibayar, 0, ket),
    if (sisa > 0) BarisJurnal(t, 'Piutang Dagang', sisa, 0, ket),
    BarisJurnal(t, 'Penjualan', 0, total, ket),
    if (hpp > 0) BarisJurnal(t, 'HPP', hpp, 0, ket),
    if (hpp > 0) BarisJurnal(t, 'Persediaan', 0, hpp, ket),
  ];
}

List<BarisJurnal> jurnalPembelian(
    DateTime t, String ket, double total, double dibayar) {
  final sisa = total - dibayar;
  return [
    BarisJurnal(t, 'Persediaan', total, 0, ket),
    if (dibayar > 0) BarisJurnal(t, 'Kas', 0, dibayar, ket),
    if (sisa > 0) BarisJurnal(t, 'Hutang Dagang', 0, sisa, ket),
  ];
}

List<BarisJurnal> jurnalBiaya(DateTime t, String ket, double nilai) => [
      BarisJurnal(t, 'Biaya Operasional', nilai, 0, ket),
      BarisJurnal(t, 'Kas', 0, nilai, ket),
    ];

Map<String, double> bukuBesar(List<BarisJurnal> jurnal) {
  final m = <String, double>{};
  for (final b in jurnal) {
    m[b.akun] = (m[b.akun] ?? 0) + b.debit - b.kredit;
  }
  return m;
}

Map<String, double> neraca(
    {required double kas,
    required double piutang,
    required double persediaan,
    required double hutang}) {
  final aset = kas + piutang + persediaan;
  return {
    'kas': kas,
    'piutang': piutang,
    'persediaan': persediaan,
    'aset': aset,
    'hutang': hutang,
    'modalLaba': aset - hutang,
  };
}

const aturanValidasiSekawan = <String>[
  'Jual sah ⇔ stok cukup ∧ harga ≥ BEP ∧ limit kredit aman',
  'Nota sah ⇔ semua baris sah ∧ qty gabungan ≤ stok',
  'Transaksi sah ⇔ periode belum ditutup',
];
