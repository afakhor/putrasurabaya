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
  final bool bolehMinus;
  const BahanPaket({
    required this.productId,
    required this.nama,
    this.satuan = 'pcs',
    required this.qtyPerPaket,
    required this.hppMa,
    required this.stok,
    this.bolehMinus = false,
  });

  /// Nilai resep bahan ini per 1 paket.
  double get nilaiResep => qtyPerPaket * hppMa;
}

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

/// Bahan yang kurang untuk menjual [qtyPaket] paket, mengikuti aturan
/// barang biasa per bahan: bahan yang boleh minus tidak pernah kurang.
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
    if (b.bolehMinus) continue;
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
