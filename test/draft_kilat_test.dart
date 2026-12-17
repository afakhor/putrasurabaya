import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/auto_persen.dart';
import 'package:ud_putra_kasir/features/auth/superuser/product/draft_kilat.dart';

void main() {
  test('draft lengkap: @ Jual Umum, # HPP, tier, satuan', () {
    final d = parseDraftKilat('''
Kanal C7570
@Putih 12166 btg
#10000
+12000
++11800
+++11500
+ikat x10 btg
+dus x50 btg = 580000
@Hitam 12.500 btg
#10300
+ikat x10 btg
''');
    expect(d.nama, 'Kanal C7570');
    expect(d.varian.length, 2);
    final putih = d.varian[0];
    expect(putih.nama, 'Putih');
    expect(putih.harga, 12166);
    expect(putih.satuanDasar, 'btg');
    expect(putih.hpp, 10000);
    expect(putih.tier1, 12000);
    expect(putih.tier2, 11800);
    expect(putih.tier3, 11500);
    expect(putih.satuan.length, 2);
    expect(putih.satuan[0].nama, 'ikat');
    expect(putih.satuan[0].faktor, 10);
    expect(putih.satuan[0].nominalManual, isNull);
    expect(putih.satuan[1].nama, 'dus');
    expect(putih.satuan[1].faktor, 50);
    expect(putih.satuan[1].nominalManual, 580000);
    final hitam = d.varian[1];
    expect(hitam.harga, 12500);
    expect(hitam.hpp, 10300);
    expect(hitam.tier1, isNull);
    expect(hitam.satuan.single.nama, 'ikat');
  });

  test('+angka tier tidak tertukar dengan +nama satuan', () {
    final d = parseDraftKilat('Paku\n@Besi 20000 kg\n+ 19.000\n+ons ÷10 kg = 2.500');
    final v = d.varian.single;
    expect(v.tier1, 19000);
    expect(v.satuan.single.nama, 'ons');
    expect(v.satuan.single.op, '÷');
    expect(v.satuan.single.faktor, 0.1);
    expect(v.satuan.single.nominalManual, 2500);
  });

  test('tulis balik lalu urai lagi hasilnya sama', () {
    const teks = 'Kanal C7570\n'
        '@Putih 12166 btg\n'
        '#10000\n'
        '+12000\n'
        '++11800\n'
        '+++11500\n'
        '+ikat x10 btg\n'
        '+dus x50 btg = 580000\n'
        '@Hitam 12500 btg\n'
        '#10300';
    final d = parseDraftKilat(draftKilatKeTeks(parseDraftKilat(teks)));
    expect(d.nama, 'Kanal C7570');
    expect(d.varian[0].hpp, 10000);
    expect(d.varian[0].tier3, 11500);
    expect(d.varian[0].satuan[1].nominalManual, 580000);
    expect(d.varian[1].hpp, 10300);
  });

  test('draft kosong aman', () {
    final d = parseDraftKilat('');
    expect(d.nama, '');
    expect(d.varian, isEmpty);
  });

  test('auto%: margin dari harga jual, BEP HPP x 110%', () {
    expect(marginPersen(12166, 10000), closeTo(17.8, 0.05));
    expect(bepDariHpp(10000), 11000);
    expect(diBawahBep(10500, 10000), isTrue);
    expect(diBawahBep(12166, 10000), isFalse);
    expect(diBawahBep(12166, 0), isFalse);
    expect(teksPersen(17.8), '17,8%');
  });
}
