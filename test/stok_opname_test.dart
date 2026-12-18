import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/stok_opname.dart';

void main() {
  group('Stok Opname lengkap', () {
    test('selisih qty dan nilai rupiah dari HPP MA', () {
      const b = BarisOpnameHitung(stokProgram: 50, stokFisik: 47, hppMa: 12000);
      expect(b.selisih, -3);
      expect(b.nilaiSelisih, -36000);
      const belum =
          BarisOpnameHitung(stokProgram: 50, stokFisik: null, hppMa: 12000);
      expect(belum.sudahDihitung, isFalse);
      expect(belum.selisih, 0);
    });

    test('ringkasan sesi memisah nilai plus dan minus', () {
      final r = ringkasanSesiOpname(const [
        BarisOpnameHitung(stokProgram: 10, stokFisik: 10, hppMa: 1000),
        BarisOpnameHitung(stokProgram: 10, stokFisik: 12, hppMa: 1000),
        BarisOpnameHitung(stokProgram: 10, stokFisik: 7, hppMa: 2000),
        BarisOpnameHitung(stokProgram: 10, stokFisik: null, hppMa: 1000),
      ]);
      expect(r.dihitung, 3);
      expect(r.cocok, 1);
      expect(r.selisih, 2);
      expect(r.nilaiPlus, 2000);
      expect(r.nilaiMinus, -6000);
      expect(r.nilaiNet, -4000);
    });

    test('lama tidak diopname: belum pernah dulu lalu terlama', () {
      final sekarang = DateTime(2026, 12, 18);
      expect(hariSejakOpname(null, sekarang), isNull);
      expect(hariSejakOpname(DateTime(2026, 12, 1), sekarang), 17);
      expect(
        urutLamaTidakDiopname({
          'baru': DateTime(2026, 12, 17),
          'belum': null,
          'lama': DateTime(2026, 11, 1),
        }),
        ['belum', 'lama', 'baru'],
      );
    });
  });
}
