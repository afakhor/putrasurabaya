import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/services/bskr_service.dart';

void main() {
  test('bskr round-trip bungkus dan periksa', () {
    final isi = jsonEncode(bskrBungkus(
      app: 'putrasurabaya',
      tabel: {
        'products': [
          {'id': 'p1', 'name': 'Kanal'},
        ],
        'customers': [],
      },
    ));
    final info = bskrPeriksa(isi, appHarapan: 'putrasurabaya');
    expect(info.totalBaris, 1);
    expect(info.jumlahPerTabel['products'], 1);
  });

  test('bskr tolak aplikasi lain dan file rusak', () {
    final isi = jsonEncode(
        bskrBungkus(app: 'babeperkakas', tabel: const {}));
    expect(() => bskrPeriksa(isi, appHarapan: 'putrasurabaya'),
        throwsFormatException);
    expect(() => bskrPeriksa('bukan json', appHarapan: 'putrasurabaya'),
        throwsFormatException);
    expect(
        () => bskrPeriksa('{"marker":"LAIN"}',
            appHarapan: 'putrasurabaya'),
        throwsFormatException);
  });
}
