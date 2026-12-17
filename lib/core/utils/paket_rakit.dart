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
