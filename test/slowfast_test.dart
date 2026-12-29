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

  test('slowfast paket dari faktur customer, void tidak dihitung', () {
    final now = DateTime(2026, 12, 29);
    // Bisa 10 paket, terjual 30 dalam 30 hari -> fast, stok cukup 10 hari.
    final fast = hitungSlowFastPaket(bisaPaket: 10, kini: now, penjualan: [
      (qty: 20, date: now, status: 'paid'),
      (qty: 10, date: now.subtract(const Duration(days: 5)), status: 'unpaid'),
      (qty: 99, date: now, status: 'void'),
      (qty: 99, date: now.subtract(const Duration(days: 31)), status: 'paid'),
    ]);
    expect(fast.terjual30, 30);
    expect(fast.kelas, 'Fast Moving');
    expect(fast.daysOfStock, 10);
    // Terjual sedikit, bisa paket banyak -> slow.
    final slow = hitungSlowFastPaket(bisaPaket: 100, kini: now, penjualan: [
      (qty: 3, date: now, status: 'paid'),
    ]);
    expect(slow.kelas, 'Slow Moving');
    expect(slow.daysOfStock, 1000);
    // Belum pernah terjual -> tidur-mati, bukan karena mutasi bahan.
    final tidur = hitungSlowFastPaket(bisaPaket: 12, kini: now, penjualan: [
      (qty: 5, date: now, status: 'VOID'),
    ]);
    expect(tidur.kelas, 'Tidur-Mati');
    expect(tidur.daysOfStock, isNull);
  });
}
