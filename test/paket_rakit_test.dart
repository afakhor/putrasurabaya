import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/paket_rakit.dart';

// [PAKET-RAKIT] Paket Kanal: Kanal x2, Baut x8, Sekrup x16.
List<BahanPaket> resepKanal({
  double stokKanal = 50,
  double stokBaut = 100,
  double stokSekrup = 320,
  bool bautBolehMinus = false,
}) =>
    [
      BahanPaket(
          productId: 'kanal',
          nama: 'Kanal C7570',
          satuan: 'btg',
          qtyPerPaket: 2,
          hppMa: 12000,
          stok: stokKanal),
      BahanPaket(
          productId: 'baut',
          nama: 'Baut',
          satuan: 'pcs',
          qtyPerPaket: 8,
          hppMa: 500,
          stok: stokBaut,
          minStock: bautBolehMinus ? 5 : 0),
      BahanPaket(
          productId: 'sekrup',
          nama: 'Sekrup',
          satuan: 'pcs',
          qtyPerPaket: 16,
          hppMa: 125,
          stok: stokSekrup),
    ];

void main() {
  group('Paket Rakit', () {
    test('HPP resep = jumlah qty resep x HPP MA bahan', () {
      // 2x12000 + 8x500 + 16x125 = 24000 + 4000 + 2000
      expect(hppResepPaket(resepKanal()), 30000);
      expect(hppResepPaket(const []), 0);
    });

    test('bisa berapa paket dari bahan terkecil', () {
      // Kanal 50/2=25, Baut 100/8=12, Sekrup 320/16=20 -> 12
      expect(bisaBerapaPaket(resepKanal()), 12);
      expect(bisaBerapaPaket(resepKanal(stokBaut: 7)), 0);
      expect(bisaBerapaPaket(const []), 0);
    });

    test('bahan pembatas satu, dua seri, tiga seri, resep kosong', () {
      // Baut 100/8=12 paling kecil sendirian.
      expect(bahanPembatasPaket(resepKanal()).map((b) => b.nama), ['Baut']);
      expect(teksBahanPembatasPaket(resepKanal()),
          'dibatasi Baut sisa 100 pcs');

      // Kanal 24/2=12 dan Baut 100/8=12 seri; Sekrup 320/16=20.
      final dua = resepKanal(stokKanal: 24);
      expect(bisaBerapaPaket(dua), 12);
      expect(bahanPembatasPaket(dua).map((b) => b.nama),
          ['Baut', 'Kanal C7570']);
      expect(teksBahanPembatasPaket(dua),
          'dibatasi Baut sisa 100 pcs dan Kanal C7570 sisa 24 btg');

      // Kanal 24/2=12, Baut 96/8=12, Sekrup 192/16=12 seri semua.
      final tiga = resepKanal(stokKanal: 24, stokBaut: 96, stokSekrup: 192);
      expect(bahanPembatasPaket(tiga).map((b) => b.nama),
          ['Baut', 'Kanal C7570', 'Sekrup']);
      expect(
          teksBahanPembatasPaket(tiga),
          'dibatasi Baut sisa 96 pcs, Kanal C7570 sisa 24 btg, '
          'dan Sekrup sisa 192 pcs');

      expect(bahanPembatasPaket(const []), isEmpty);
      expect(teksBahanPembatasPaket(const []), '');
    });

    test('distribusi kulak proporsional menurut nilai resep', () {
      // Kulak 1 paket Rp27.000, nilai resep 24000/4000/2000 dari 30000.
      final d = distribusiHargaKulakPaket(
          hargaBeliPerPaket: 27000, bahan: resepKanal());
      // Kanal: 27000*0,8/2 = 10800 per btg
      expect(d[0], closeTo(10800, 0.001));
      // Baut: 27000*(4000/30000)/8 = 450 per pcs
      expect(d[1], closeTo(450, 0.001));
      // Sekrup: 27000*(2000/30000)/16 = 112,5 per pcs
      expect(d[2], closeTo(112.5, 0.001));
      // Total yang masuk = harga beli paket persis.
      final bahan = resepKanal();
      var total = 0.0;
      for (var i = 0; i < bahan.length; i++) {
        total += d[i] * bahan[i].qtyPerPaket;
      }
      expect(total, closeTo(27000, 0.001));
    });

    test('distribusi kulak nilai resep 0 dibagi rata menurut qty', () {
      final bahan = [
        const BahanPaket(
            productId: 'a', nama: 'A', qtyPerPaket: 2, hppMa: 0, stok: 0),
        const BahanPaket(
            productId: 'b', nama: 'B', qtyPerPaket: 8, hppMa: 0, stok: 0),
      ];
      final d =
          distribusiHargaKulakPaket(hargaBeliPerPaket: 10000, bahan: bahan);
      // Total qty 10: A dapat 2000/2=1000, B dapat 8000/8=1000.
      expect(d[0], closeTo(1000, 0.001));
      expect(d[1], closeTo(1000, 0.001));
    });

    test('bahan kurang ditolak menyebut bahan, stok tidak boleh minus', () {
      // Jual 13 paket: Baut butuh 104, stok 100 -> kurang.
      final kurang = bahanKurangPaket(resepKanal(), 13);
      expect(kurang.map((b) => b.nama), ['Baut']);
      // Jual 12 paket cukup semua.
      expect(bahanKurangPaket(resepKanal(), 12), isEmpty);
      // Tidak ada pengecualian boleh-minus lagi.
      expect(bahanKurangPaket(resepKanal(bautBolehMinus: true), 13)
          .map((b) => b.nama), ['Baut']);
      // Kebutuhan baris lain ikut dihitung: jual 12 paket + 5 Baut biasa.
      final kurangLain =
          bahanKurangPaket(resepKanal(), 12, kebutuhanLain: {'baut': 5});
      expect(kurangLain.map((b) => b.nama), ['Baut']);
    });
  });
}
