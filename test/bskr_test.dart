import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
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

  test('bskr lama berkolom rak/SKU tetap bisa restore', () async {
    if (Platform.isLinux) {
      try {
        DynamicLibrary.open('libsqlite3.so');
      } catch (_) {
        markTestSkipped('libsqlite3 host tidak ada');
        return;
      }
    }
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final isi = jsonEncode(bskrBungkus(
      app: 'putrasurabaya',
      tabel: {
        'products': [
          {
            'id': 'p1',
            'name': 'Kanal',
            'code': 'KNL',
            'rack_location': 'A1',
            'warehouse_location': 'G1',
            'stock': 3,
          },
        ],
        'product_variants': [
          {
            'id': 'v1',
            'product_id': 'p1',
            'sku_variant': 'KNL-B',
            'variant_name': 'Besar',
          },
        ],
      },
    ));
    await BskrService(db, app: 'putrasurabaya').impor(isi);
    final prod = await db.productDao.getProductById('p1');
    expect(prod?.name, 'Kanal');
    expect(prod?.stock, 3);
    expect((await db.select(db.productVariants).get()).single.variantName,
        'Besar');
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
