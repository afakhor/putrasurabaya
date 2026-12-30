import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';

void main() {
  if (Platform.isLinux) {
    try {
      DynamicLibrary.open('libsqlite3.so');
    } catch (_) {
      test('harga faktur (dilewati: libsqlite3 host tidak ada)', () {},
          skip: true);
      return;
    }
  }
  late LocalDatabase db;

  setUp(() async {
    db = LocalDatabase(NativeDatabase.memory());
    await db.into(db.products).insert(ProductsCompanion.insert(
          id: 'p1',
          name: 'Tang Kombinasi',
          stock: const Value(10),
          buyPrice: const Value(10000),
          sellPriceGeneral: const Value(15000),
          sellPriceTier1: const Value(14000),
        ));
  });
  tearDown(() => db.close());

  Future<void> jual(String id, double harga) =>
      db.prosesTransaksiPenyimpanan(
        dataTransaksi: TransactionsCompanion.insert(
          id: id,
          invoiceNo: id,
          salesId: const Value('owner-01'),
          subtotal: harga,
          grandTotal: harga,
          payAmount: Value(harga),
        ),
        itemTransaksi: [
          TransactionItemsCompanion.insert(
            id: '$id-0',
            transactionId: id,
            productId: 'p1',
            productName: 'Tang Kombinasi',
            unit: 'Pcs',
            quantity: 1,
            conversionFactor: const Value(1),
            buyPriceAtTransaction: const Value(10000),
            tier1Price: 14000,
            tier2Price: 0,
            tier3Price: 0,
            appliedTierPrice: harga,
            subtotal: harga,
          ),
        ],
      );

  test('harga di bawah BEP ditolak, stok dan faktur tidak berubah',
      () async {
    // BEP = HPP 10.000 x 110% = 11.000.
    await expectLater(jual('TRX-BAWAH', 10999), throwsA(isA<Exception>()));
    expect((await db.productDao.getProductById('p1'))!.stock, 10);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('harga bebas di atas BEP tersimpan per faktur, master utuh',
      () async {
    await jual('TRX-ATAS', 11500);
    final item = await db.select(db.transactionItems).getSingle();
    expect(item.appliedTierPrice, 11500);
    final p = await db.productDao.getProductById('p1');
    expect(p!.stock, 9);
    expect(p.sellPriceGeneral, 15000);
    expect(p.sellPriceTier1, 14000);
  });
}
