import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/bukti_bayar_thermal.dart';

void main() {
  test('format waktu lengkap hari tanggal bulan jam menit detik', () {
    // 02 Januari 2027 = Sabtu.
    expect(formatWaktuLengkap(DateTime(2027, 1, 2, 15, 44, 8)),
        'Sabtu, 02 Januari 2027 15:44:08');
  });

  test('hari ini memakai waktu input, tanggal lain tetap pilihan', () {
    final sekarang = DateTime(2027, 1, 2, 15, 44, 8);
    expect(waktuBayarEfektif(DateTime(2027, 1, 2), sekarang), sekarang);
    expect(waktuBayarEfektif(DateTime(2026, 12, 30), sekarang),
        DateTime(2026, 12, 30));
  });

  test('bytes 2ply rangkap customer dan arsip, waktu lengkap', () {
    final bukti = BuktiBayar(
      namaToko: 'PUTRA SURABAYA',
      jenis: 'PIUTANG CUSTOMER',
      nama: 'Toko Berkah',
      invoice: 'INV-1',
      waktu: DateTime(2027, 1, 2, 15, 44, 8),
      nominal: 500000,
      metode: 'TUNAI',
      total: 1000000,
      dibayarSesudah: 1000000,
      sisaSesudah: 0,
    );
    final satu = latin1.decode(bytesBuktiBayar(bukti, 'Rangkap 1 - Customer/Supplier'));
    final dua = latin1.decode(bytesBuktiBayar(bukti, 'Rangkap 2 - Arsip'));
    expect(satu, contains('Rangkap 1'));
    expect(dua, contains('Rangkap 2 - Arsip'));
    expect(satu, contains('Sabtu, 02 Januari 2027'));
    expect(satu, contains('15:44:08'));
    expect(satu, contains('LUNAS'));
  });
}
