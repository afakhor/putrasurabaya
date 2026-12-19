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

/// [OMSET-KALENDER] Level pilihan kalender Omset Salesman.
enum LevelOmset { hari, bulan, tahun }

/// Rentang [mulai, sebelum) untuk level + tanggal terpilih.
({DateTime mulai, DateTime sebelum}) rentangLevelOmset(
    LevelOmset level, DateTime pilih) {
  switch (level) {
    case LevelOmset.hari:
      return (
        mulai: DateTime(pilih.year, pilih.month, pilih.day),
        sebelum: DateTime(pilih.year, pilih.month, pilih.day + 1),
      );
    case LevelOmset.bulan:
      return (
        mulai: DateTime(pilih.year, pilih.month),
        sebelum: DateTime(pilih.year, pilih.month + 1),
      );
    case LevelOmset.tahun:
      return (
        mulai: DateTime(pilih.year),
        sebelum: DateTime(pilih.year + 1),
      );
  }
}

/// Satu faktur untuk Top Ten toko penyumbang omset.
typedef FakturOmset = ({
  String customerId,
  String nama,
  DateTime tanggal,
  double total,
});

typedef BarisTopToko = ({
  String customerId,
  String nama,
  double omsetTap,
  double omsetIni,
  double omsetKunjungan,
  int jumlahFaktur,
  double sisaTagihan,
});

/// [OMSET-KALENDER] Top Ten toko penyumbang omset, peringkat 1-10
/// menurut omset saat tap. Tiap toko: omset saat tap, omset saat
/// ini (level sama, periode berjalan), omset kunjungan (toko RKS
/// hari ini, rentang hari ini), jumlah faktur saat tap, sisa
/// tagihan toko itu.
List<BarisTopToko> topTenTokoOmset({
  required List<FakturOmset> faktur,
  required LevelOmset level,
  required DateTime pilih,
  required DateTime sekarang,
  required Set<String> customerKunjungan,
  required Map<String, double> sisaTagihanPerCustomer,
  int batas = 10,
}) {
  final rTap = rentangLevelOmset(level, pilih);
  final rIni = rentangLevelOmset(level, sekarang);
  final rKunjungan = rentangLevelOmset(LevelOmset.hari, sekarang);
  bool dalam(DateTime t, ({DateTime mulai, DateTime sebelum}) r) =>
      !t.isBefore(r.mulai) && t.isBefore(r.sebelum);

  final nama = <String, String>{};
  final tap = <String, double>{};
  final ini = <String, double>{};
  final kunjungan = <String, double>{};
  final jumlah = <String, int>{};
  for (final f in faktur) {
    nama[f.customerId] = f.nama;
    if (dalam(f.tanggal, rTap)) {
      tap[f.customerId] = (tap[f.customerId] ?? 0) + f.total;
      jumlah[f.customerId] = (jumlah[f.customerId] ?? 0) + 1;
    }
    if (dalam(f.tanggal, rIni)) {
      ini[f.customerId] = (ini[f.customerId] ?? 0) + f.total;
    }
    if (customerKunjungan.contains(f.customerId) &&
        dalam(f.tanggal, rKunjungan)) {
      kunjungan[f.customerId] = (kunjungan[f.customerId] ?? 0) + f.total;
    }
  }
  final ids = tap.keys.toList()
    ..sort((a, b) {
      final c = (tap[b] ?? 0).compareTo(tap[a] ?? 0);
      return c != 0
          ? c
          : (nama[a] ?? '').toLowerCase().compareTo((nama[b] ?? '').toLowerCase());
    });
  return [
    for (final id in ids.take(batas))
      (
        customerId: id,
        nama: nama[id] ?? id,
        omsetTap: tap[id] ?? 0,
        omsetIni: ini[id] ?? 0,
        omsetKunjungan: kunjungan[id] ?? 0,
        jumlahFaktur: jumlah[id] ?? 0,
        sisaTagihan: sisaTagihanPerCustomer[id] ?? 0,
      ),
  ];
}

/// [SURAT-PESANAN] ✓ terkirim = sudah jadi faktur.
bool suratPesananJadiFaktur(String status, String? transactionId) =>
    status.trim().toLowerCase() == 'terkirim' &&
    transactionId != null &&
    transactionId.isNotEmpty;
