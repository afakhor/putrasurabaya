// [PAKET-RAKIT] Hitungan murni paket berisi banyak item.
// Paket = item master biasa + resep tersimpan. Stok paket tidak
// dicatat sendiri; yang bergerak stok item isinya. HPP paket adalah
// hasil hitung resep dari HPP MA (moving average) item isi, metode
// yang sama dengan seluruh aplikasi.

/// Satu item isi resep paket, dengan keadaan stok/HPP terkininya.
class BahanPaket {
  final String productId;
  final String nama;
  final String satuan;
  final double qtyPerPaket;
  final double hppMa;
  final double stok;

  /// Stok minimum bahan; stok <= minStock = stok nipis.
  final double minStock;

  /// Harga jual normal (TB Level 3) bahan per satuan dasar,
  /// untuk total beli satuan dan label hemat paket.
  final double hargaJualSatuan;
  const BahanPaket({
    required this.productId,
    required this.nama,
    this.satuan = 'pcs',
    required this.qtyPerPaket,
    required this.hppMa,
    required this.stok,
    this.minStock = 0,
    this.hargaJualSatuan = 0,
  });

  /// Nilai resep bahan ini per 1 paket.
  double get nilaiResep => qtyPerPaket * hppMa;

  /// Stok nipis: sisa <= stok minimum (termasuk 0 dan minus lama).
  bool get stokNipis => stok <= minStock;
}

/// Bahan resep yang stoknya nipis (sisa <= minimum).
List<BahanPaket> bahanNipisPaket(List<BahanPaket> bahan) =>
    bahan.where((b) => b.stokNipis).toList();

/// Total harga bila isi paket dibeli satuan pada harga normal.
double totalSatuanPaket(List<BahanPaket> bahan) =>
    bahan.fold(0.0, (s, b) => s + b.qtyPerPaket * b.hargaJualSatuan);

/// HPP 1 paket = jumlah (qty resep x HPP MA item isi).
double hppResepPaket(List<BahanPaket> bahan) =>
    bahan.fold(0.0, (s, b) => s + b.nilaiResep);

/// Bisa berapa paket utuh dari stok bahan terkecil menurut resep.
/// Resep kosong = 0. Stok bahan negatif menghasilkan angka negatif.
int bisaBerapaPaket(List<BahanPaket> bahan) {
  if (bahan.isEmpty) return 0;
  var hasil = 1 << 62;
  for (final b in bahan) {
    if (b.qtyPerPaket <= 0) continue;
    final bisa = (b.stok / b.qtyPerPaket).floor();
    if (bisa < hasil) hasil = bisa;
  }
  return hasil == (1 << 62) ? 0 : hasil;
}

/// Bahan pembatas bisa-paket: semua bahan yang hasil bagi stoknya
/// paling kecil. Bisa 1, 2, 3, atau lebih bila seri. Bahan dengan
/// qty per paket <= 0 dilewati; resep kosong menghasilkan kosong.
List<BahanPaket> bahanPembatasPaket(List<BahanPaket> bahan) {
  final valid = bahan.where((b) => b.qtyPerPaket > 0).toList();
  if (valid.isEmpty) return const [];
  final bisa = bisaBerapaPaket(valid);
  final pembatas = valid
      .where((b) => (b.stok / b.qtyPerPaket).floor() == bisa)
      .toList()
    ..sort((a, b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase()));
  return pembatas;
}

/// Angka stok/qty ringkas: bulat tanpa desimal, pecahan memakai koma.
String teksAngkaPaket(double nilai) {
  if (nilai == nilai.roundToDouble()) return nilai.toInt().toString();
  var teks = nilai.toStringAsFixed(2);
  while (teks.endsWith('0')) {
    teks = teks.substring(0, teks.length - 1);
  }
  if (teks.endsWith('.')) teks = teks.substring(0, teks.length - 1);
  return teks.replaceAll('.', ',');
}

/// Teks bahan pembatas, mis. "dibatasi Baut sisa 100 pcs dan
/// Kanal C7570 sisa 24 btg". Kosong bila resep kosong/tidak valid.
String teksBahanPembatasPaket(List<BahanPaket> bahan) {
  final pembatas = bahanPembatasPaket(bahan);
  if (pembatas.isEmpty) return '';
  final bagian = [
    for (final b in pembatas)
      '${b.nama} sisa ${teksAngkaPaket(b.stok)} ${b.satuan}',
  ];
  final gabung = bagian.length == 1
      ? bagian.single
      : bagian.length == 2
          ? '${bagian[0]} dan ${bagian[1]}'
          : '${bagian.sublist(0, bagian.length - 1).join(', ')}, dan ${bagian.last}';
  return 'dibatasi $gabung';
}

/// Bahan yang kurang untuk menjual [qtyPaket] paket. Stok tidak
/// pernah boleh minus, tanpa pengecualian per bahan.
/// [kebutuhanLain] = kebutuhan bahan yang sama dari baris lain di
/// faktur yang sama (barang biasa / paket lain), ikut dihitung supaya
/// penolakan terjadi sebelum mutasi apa pun.
List<BahanPaket> bahanKurangPaket(
  List<BahanPaket> bahan,
  double qtyPaket, {
  Map<String, double> kebutuhanLain = const {},
}) {
  final kurang = <BahanPaket>[];
  for (final b in bahan) {
    final butuh = b.qtyPerPaket * qtyPaket + (kebutuhanLain[b.productId] ?? 0);
    if (b.stok + 1e-9 < butuh) kurang.add(b);
  }
  return kurang;
}

/// Distribusi harga beli kulak 1 paket ke item isi, proporsional
/// menurut porsi nilai resep (qty resep x HPP MA saat itu). Bila total
/// nilai resep 0 (HPP bahan belum ada), dibagi rata menurut qty resep.
/// Hasil: harga beli per satuan dasar tiap bahan, sejajar urutan
/// [bahan], siap masuk jalur HPP MA lama.
List<double> distribusiHargaKulakPaket({
  required double hargaBeliPerPaket,
  required List<BahanPaket> bahan,
}) {
  if (bahan.isEmpty) return const [];
  final totalNilai = hppResepPaket(bahan);
  final totalQty = bahan.fold(0.0, (s, b) => s + b.qtyPerPaket);
  return [
    for (final b in bahan)
      if (b.qtyPerPaket <= 0)
        0.0
      else if (totalNilai > 0)
        hargaBeliPerPaket * (b.nilaiResep / totalNilai) / b.qtyPerPaket
      else if (totalQty > 0)
        hargaBeliPerPaket * (b.qtyPerPaket / totalQty) / b.qtyPerPaket
      else
        0.0,
  ];
}

/// [BEP-PAKET] Saran harga paket dari HPP resep.
/// BEP paket = HPP resep x (110 - x)%, x = [kurangPersen] 0..10.
/// Harga normal disarankan di bawah total beli satuan dan di atas
/// BEP; TB Level 2/1/Top Level turun mendekati BEP, tidak pernah
/// di bawah BEP. Bila total satuan sudah di bawah BEP, saran tetap
/// di atas BEP (BEP yang menang, hemat tidak ada).
class SaranHargaPaket {
  final double bep;
  final double normal;
  final double tier1;
  final double tier2;
  final double tier3;
  final double totalSatuan;
  const SaranHargaPaket({
    required this.bep,
    required this.normal,
    required this.tier1,
    required this.tier2,
    required this.tier3,
    required this.totalSatuan,
  });

  /// Hemat harga normal dibanding beli satuan; 0 bila tidak hemat.
  double get hematNormal =>
      totalSatuan > normal ? totalSatuan - normal : 0;
}

/// BEP paket: HPP resep x (110 - x)%, x dibatasi 0..10.
double bepPaket(double hppResep, double kurangPersen) {
  final x = kurangPersen.clamp(0, 10).toDouble();
  return hppResep * (110 - x) / 100;
}

double _bulat100(double v) => (v / 100).round() * 100.0;

/// Saran harga paket; null bila HPP resep belum ada (0).
SaranHargaPaket? hitungSaranHargaPaket({
  required double hppResep,
  required double kurangPersen,
  required double totalSatuan,
}) {
  if (hppResep <= 0) return null;
  final bep = bepPaket(hppResep, kurangPersen);
  // Normal: 80% jalan dari BEP ke total satuan. Total satuan di
  // bawah BEP (atau belum ada) -> normal 5% di atas BEP.
  var normal = totalSatuan > bep
      ? bep + (totalSatuan - bep) * 0.8
      : bep * 1.05;
  normal = _bulat100(normal);
  if (normal <= bep) normal = _bulat100(bep) + 100;
  if (totalSatuan > bep && normal >= totalSatuan) {
    normal = _bulat100(totalSatuan) - 100;
    if (normal <= bep) normal = _bulat100(bep) + 100;
  }
  double turun(double porsi) {
    var v = _bulat100(bep + (normal - bep) * porsi);
    if (v < bep) v = _bulat100(bep);
    if (v < bep) v += 100;
    return v > normal ? normal : v;
  }

  final t1 = turun(0.55);
  var t2 = turun(0.3);
  if (t2 > t1) t2 = t1;
  var t3 = turun(0);
  if (t3 > t2) t3 = t2;
  return SaranHargaPaket(
    bep: bep,
    normal: normal,
    tier1: t1,
    tier2: t2,
    tier3: t3,
    totalSatuan: totalSatuan,
  );
}
