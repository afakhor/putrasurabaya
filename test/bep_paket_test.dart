import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/paket_rakit.dart';

void main() {
  group('BEP paket', () {
    test('BEP = HPP resep x (110 - x)%', () {
      expect(bepPaket(100000, 5), 105000);
      expect(bepPaket(100000, 0), 110000);
      expect(bepPaket(100000, 10), 100000);
      // x di luar 0..10 dibatasi.
      expect(bepPaket(100000, 99), 100000);
      expect(bepPaket(100000, -3), 110000);
    });

    test('saran normal di bawah total satuan, tier turun ke BEP', () {
      final s = hitungSaranHargaPaket(
          hppResep: 100000, kurangPersen: 5, totalSatuan: 150000)!;
      expect(s.bep, 105000);
      expect(s.normal, lessThan(150000));
      expect(s.normal, greaterThan(s.bep));
      expect(s.tier1, lessThanOrEqualTo(s.normal));
      expect(s.tier2, lessThanOrEqualTo(s.tier1));
      expect(s.tier3, lessThanOrEqualTo(s.tier2));
      expect(s.tier3, greaterThanOrEqualTo(s.bep));
      expect(s.hematNormal, 150000 - s.normal);
    });

    test('total satuan di bawah BEP: saran tetap di atas BEP', () {
      final s = hitungSaranHargaPaket(
          hppResep: 100000, kurangPersen: 5, totalSatuan: 90000)!;
      expect(s.normal, greaterThan(s.bep));
      expect(s.tier3, greaterThanOrEqualTo(s.bep));
      expect(s.hematNormal, 0);
    });

    test('HPP resep 0 belum ada saran', () {
      expect(
          hitungSaranHargaPaket(
              hppResep: 0, kurangPersen: 5, totalSatuan: 1000),
          isNull);
    });

    test('bahan nipis dan total satuan dari resep', () {
      const bahan = [
        BahanPaket(
            productId: 'a',
            nama: 'A',
            qtyPerPaket: 2,
            hppMa: 1000,
            stok: 5,
            minStock: 5,
            hargaJualSatuan: 2000),
        BahanPaket(
            productId: 'b',
            nama: 'B',
            qtyPerPaket: 1,
            hppMa: 3000,
            stok: 50,
            minStock: 5,
            hargaJualSatuan: 5000),
      ];
      expect(bahanNipisPaket(bahan).map((b) => b.nama), ['A']);
      expect(totalSatuanPaket(bahan), 9000);
    });
  });
}
