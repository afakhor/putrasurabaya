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

  group('omset kalender tiga banding', () {
    final faktur = <FakturOmset>[
      (customerId: 'a', nama: 'Toko A', tanggal: DateTime(2026, 12, 12, 9), total: 100),
      (customerId: 'a', nama: 'Toko A', tanggal: DateTime(2026, 12, 19, 9), total: 300),
      (customerId: 'b', nama: 'Toko B', tanggal: DateTime(2026, 12, 12, 10), total: 200),
      (customerId: 'b', nama: 'Toko B', tanggal: DateTime(2026, 11, 12, 10), total: 500),
      (customerId: 'c', nama: 'Toko C', tanggal: DateTime(2025, 6, 1, 9), total: 900),
    ];
    final sekarang = DateTime(2026, 12, 19, 12);

    test('rentang level hari/bulan/tahun', () {
      expect(rentangLevelOmset(LevelOmset.hari, DateTime(2026, 12, 31)).sebelum,
          DateTime(2027, 1, 1));
      expect(rentangLevelOmset(LevelOmset.bulan, DateTime(2026, 12, 5)).sebelum,
          DateTime(2027, 1, 1));
      expect(rentangLevelOmset(LevelOmset.tahun, DateTime(2026, 5, 5)).mulai,
          DateTime(2026));
    });

    test('top ten auto menyesuaikan hari yang di-tap', () {
      final top = topTenTokoOmset(
        faktur: faktur,
        level: LevelOmset.hari,
        pilih: DateTime(2026, 12, 12),
        sekarang: sekarang,
        customerKunjungan: {'a', 'b'},
        sisaTagihanPerCustomer: {'a': 40, 'b': 70},
      );
      expect(top.map((e) => e.nama), ['Toko B', 'Toko A']);
      expect(top.first.omsetTap, 200);
      expect(top.first.omsetIni, 0);
      expect(top.last.omsetIni, 300);
      expect(top.last.omsetKunjungan, 300);
      expect(top.last.jumlahFaktur, 1);
      expect(top.last.sisaTagihan, 40);
    });

    test('top ten bulan dan tahun berubah urutan', () {
      final bulan = topTenTokoOmset(
        faktur: faktur,
        level: LevelOmset.bulan,
        pilih: DateTime(2026, 11, 1),
        sekarang: sekarang,
        customerKunjungan: const {},
        sisaTagihanPerCustomer: const {},
      );
      expect(bulan.single.nama, 'Toko B');
      expect(bulan.single.omsetTap, 500);
      expect(bulan.single.omsetIni, 200);

      final tahun = topTenTokoOmset(
        faktur: faktur,
        level: LevelOmset.tahun,
        pilih: DateTime(2026, 1, 1),
        sekarang: sekarang,
        customerKunjungan: const {},
        sisaTagihanPerCustomer: const {},
      );
      expect(tahun.map((e) => e.nama), ['Toko B', 'Toko A']);
      expect(tahun.first.omsetTap, 700);
      expect(tahun.first.jumlahFaktur, 2);
    });
  });

  test('surat pesanan checklist hanya bila terkirim jadi faktur', () {
    expect(suratPesananJadiFaktur('terkirim', 'TRX-1'), isTrue);
    expect(suratPesananJadiFaktur('belum_terkirim', null), isFalse);
    expect(suratPesananJadiFaktur('terkirim', null), isFalse);
    expect(suratPesananJadiFaktur('batal', 'TRX-1'), isFalse);
  });
}
