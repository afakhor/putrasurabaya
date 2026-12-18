import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/dashboard_salesman.dart';

void main() {
  final tx = <OmsetTx>[
    (tanggal: DateTime(2026, 12, 1, 9), total: 100),
    (tanggal: DateTime(2026, 12, 18, 9), total: 250),
    (tanggal: DateTime(2026, 11, 18, 9), total: 80),
    (tanggal: DateTime(2026, 1, 5, 9), total: 50),
  ];

  test('status void/batal tidak masuk omset', () {
    expect(statusOmsetValid('paid'), isTrue);
    expect(statusOmsetValid('VOID'), isFalse);
    expect(statusOmsetValid('Cancelled'), isFalse);
    expect(statusOmsetValid('batal'), isFalse);
  });

  test('omset rentang batas akhir eksklusif', () {
    expect(
        omsetRentang(tx, DateTime(2026, 12, 18), DateTime(2026, 12, 19)), 250);
    expect(omsetRentang(tx, DateTime(2026, 12), DateTime(2026, 12, 19)), 350);
  });

  test('kumulatif harian dan bulanan', () {
    final harian = omsetKumulatifHarian(tx, 2026, 12, 18);
    expect(harian.length, 18);
    expect(harian.first, 100);
    expect(harian.last, 350);
    final bulanan = omsetKumulatifBulanan(tx, 2026, 12);
    expect(bulanan.first, 50);
    expect(bulanan.last, 480);
  });

  test('target, fast/slow, sisa tagihan', () {
    expect(persenTarget(50, 100), 50);
    expect(persenTarget(50, 0), 0);
    expect(isFastMoving(1), isTrue);
    expect(isFastMoving(0), isFalse);
    expect(sisaTagihan(0, 75), 75);
    expect(sisaTagihan(90, 75), 90);
    expect(tagihanLunas('belum_lunas', 0), isTrue);
    expect(tagihanLunas('belum_lunas', 10), isFalse);
  });
}
