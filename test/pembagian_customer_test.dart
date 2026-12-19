import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/pembagian_customer.dart';

void main() {
  group('pembagian customer', () {
    test('customer tugas hanya yang dibagi ke sales itu dan aktif', () {
      expect(
          customerTugasSales(
              assignedSalesId: 'sales-a',
              statusPersetujuan: kPersetujuanAktif,
              status: 'aktif',
              salesId: 'sales-a'),
          isTrue);
      // Customer Sales lain tidak bocor.
      expect(
          customerTugasSales(
              assignedSalesId: 'sales-b',
              statusPersetujuan: kPersetujuanAktif,
              status: 'aktif',
              salesId: 'sales-a'),
          isFalse);
      // Customer Owner belum dibagi tidak tampil ke Sales.
      expect(
          customerTugasSales(
              assignedSalesId: null,
              statusPersetujuan: kPersetujuanAktif,
              status: 'aktif',
              salesId: 'sales-a'),
          isFalse);
      // Menunggu Owner belum jadi tugas aktif.
      expect(
          customerTugasSales(
              assignedSalesId: 'sales-a',
              statusPersetujuan: kPersetujuanMenunggu,
              status: 'aktif',
              salesId: 'sales-a'),
          isFalse);
    });

    test('pengajuan menunggu/ditolak hanya milik pengaju', () {
      expect(
          pengajuanCustomerSales(
              requestedBySalesId: 'sales-a',
              statusPersetujuan: kPersetujuanMenunggu,
              salesId: 'sales-a'),
          isTrue);
      expect(
          pengajuanCustomerSales(
              requestedBySalesId: 'sales-a',
              statusPersetujuan: kPersetujuanDitolak,
              salesId: 'sales-b'),
          isFalse);
      expect(
          pengajuanCustomerSales(
              requestedBySalesId: 'sales-a',
              statusPersetujuan: kPersetujuanAktif,
              salesId: 'sales-a'),
          isFalse);
    });

    test('menunggu/ditolak tidak bisa difaktur', () {
      expect(
          customerBisaDifaktur(
              statusPersetujuan: kPersetujuanAktif, status: 'aktif'),
          isTrue);
      expect(
          customerBisaDifaktur(
              statusPersetujuan: kPersetujuanMenunggu, status: 'aktif'),
          isFalse);
      expect(
          customerBisaDifaktur(
              statusPersetujuan: kPersetujuanDitolak, status: 'aktif'),
          isFalse);
      expect(
          customerBisaDifaktur(
              statusPersetujuan: kPersetujuanAktif, status: 'nonaktif'),
          isFalse);
    });

    test('cek dobel nama dan nomor 62/0', () {
      expect(
          customerDobel(
              namaBaru: 'Toko  Berkah',
              namaLama: 'toko berkah'),
          isTrue);
      expect(
          customerDobel(
              namaBaru: 'Toko Baru',
              nomorBaru: '+62 812-3456-7890',
              namaLama: 'Toko Lama',
              waLama: '081234567890'),
          isTrue);
      expect(
          customerDobel(
              namaBaru: 'Toko Baru',
              nomorBaru: '0812999888777',
              namaLama: 'Toko Lama',
              waLama: '081234567890'),
          isFalse);
    });

    test('aksi riwayat bagi/pindah/tarik', () {
      expect(aksiPembagian(null, 'sales-a'), 'bagi');
      expect(aksiPembagian('sales-a', 'sales-b'), 'pindah');
      expect(aksiPembagian('sales-a', null), 'tarik');
    });
  });
}
