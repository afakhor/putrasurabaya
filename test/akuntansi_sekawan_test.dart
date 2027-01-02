import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/akuntansi_sekawan.dart';

void main() {
  test('jurnal seimbang dan neraca', () {
    final j = [
      ...jurnalPenjualan(DateTime(2027), 'Jual INV-1', 600000, 0, 500000),
      ...jurnalPembelian(DateTime(2027), 'Beli PUR-1', 5000000, 0),
      ...jurnalBiaya(DateTime(2027), 'Listrik', 100000),
    ];
    final debit = j.fold<double>(0, (a, e) => a + e.debit);
    final kredit = j.fold<double>(0, (a, e) => a + e.kredit);
    expect(debit, kredit);
    final n = neraca(kas: 1000000, piutang: 600000, persediaan: 4500000, hutang: 5000000);
    expect(n['aset'], n['hutang']! + n['modalLaba']!);
    expect(aturanValidasiSekawan.length, greaterThan(2));
  });
}
