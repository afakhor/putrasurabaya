import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/tagihan_tempo.dart';
import 'package:ud_putra_kasir/features/auth/rooms/gps_absen.dart';

void main() {
  final sekarang = DateTime(2027, 1, 2, 10);
  test('warna tempo hijau kuning merah', () {
    expect(warnaTempo(DateTime(2027, 2, 1), sekarang: sekarang),
        WarnaTempo.hijau);
    expect(warnaTempo(DateTime(2027, 1, 17), sekarang: sekarang),
        WarnaTempo.kuning);
    expect(warnaTempo(DateTime(2027, 1, 2), sekarang: sekarang),
        WarnaTempo.merah);
    expect(warnaTempo(DateTime(2026, 12, 30), sekarang: sekarang),
        WarnaTempo.merah);
    expect(
        warnaTempo(DateTime(2026, 12, 30), sekarang: sekarang, sisa: 0),
        WarnaTempo.lunas);
    expect(jatuhTempoHariIni(DateTime(2027, 1, 2), sekarang: sekarang),
        isTrue);
  });

  test('segel absen berubah bila foto diubah', () {
    final waktu = DateTime(2027, 1, 2, 9, 30);
    final hash = hashFotoAbsen([1, 2, 3]);
    final segel = segelAbsen(
      hashFoto: hash,
      customerId: 'C1',
      salesId: 'S1',
      latitude: -7.25,
      longitude: 112.75,
      alamat: 'Jl. Contoh',
      waktuGps: waktu,
    );
    final segelLain = segelAbsen(
      hashFoto: hashFotoAbsen([1, 2, 4]),
      customerId: 'C1',
      salesId: 'S1',
      latitude: -7.25,
      longitude: 112.75,
      alamat: 'Jl. Contoh',
      waktuGps: waktu,
    );
    expect(segel, isNot(segelLain));
    expect(segel.length, 64);
  });
}
