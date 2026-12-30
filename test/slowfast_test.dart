import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/slowfast.dart';

void main() {
  test('slowfast fast slow tidur', () {
    final now = DateTime(2026, 12, 29);
    final fast = hitungSlowFast(stokKini: 10, kini: now, mutasi: [
      (type: 'penjualan', quantity: -30, stockAfter: 10, date: now),
    ]);
    expect(fast.kelas, 'Fast Moving');
    expect(fast.daysOfStock, 10);
    final tidur = hitungSlowFast(stokKini: 5, kini: now, mutasi: []);
    expect(tidur.kelas, 'Tidur-Mati');
    expect(tidur.daysOfStock, isNull);
  });

}
