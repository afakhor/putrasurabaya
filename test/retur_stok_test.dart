import 'dart:ffi';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/database/daos/retur_dao.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';

void main() {
  // Database in-memory butuh libsqlite3 host; di mesin tanpa
  // library itu test dilewati, bukan gagal.
  if (Platform.isLinux) {
    try {
      DynamicLibrary.open('libsqlite3.so');
    } catch (_) {
      test('retur/stok (dilewati: libsqlite3 host tidak ada)', () {},
          skip: true);
      return;
    }
  }
  late LocalDatabase db;

  setUp(() async {
    db = LocalDatabase(NativeDatabase.memory());
    await db.into(db.products).insert(ProductsCompanion.insert(
          id: 'p1',
          name: 'Kanal',
          stock: const Value(10),
          minStock: const Value(5),
          buyPrice: const Value(10000),
          sellPriceGeneral: const Value(15000),
        ));
  });
  tearDown(() => db.close());

  Future<double> stok() async =>
      (await db.productDao.getProductById('p1'))!.stock;

  test('stok keluar melebihi sisa ditolak, stok utuh', () async {
    await expectLater(
      db.stockMutationDao.catatItemKeluar(
          productId: 'p1', qty: 11, refNo: 'OUT-1', userId: 'owner-01'),
      throwsA(isA<Exception>()),
    );
    expect(await stok(), 10);
  });

  test('opname fisik minus ditolak, koreksi minus lama ke 0 boleh', () async {
    await expectLater(
      db.stockMutationDao.catatOpname(
          productId: 'p1', stokFisik: -10, refNo: 'OPN-1', userId: 'owner-01'),
      throwsA(isA<Exception>()),
    );
    expect(await stok(), 10);
    // Data minus lama: koreksi ke 0 diterima.
    await (db.update(db.products)..where((t) => t.id.equals('p1')))
        .write(const ProductsCompanion(stock: Value(-4)));
    await db.stockMutationDao.catatOpname(
        productId: 'p1', stokFisik: 0, refNo: 'OPN-2', userId: 'owner-01');
    expect(await stok(), 0);
    // Kulak masuk selalu boleh walau stok masih minus lama.
    await (db.update(db.products)..where((t) => t.id.equals('p1')))
        .write(const ProductsCompanion(stock: Value(-4)));
    await db.stockMutationDao.catatMasukDirect(
        productId: 'p1',
        qtyMasuk: 2,
        hargaBeliPerPcs: 10000,
        refNo: 'IN-1',
        userId: 'owner-01');
    expect(await stok(), -2);
  });

  test('retur toko tanpa harga hanya mutasi stok + log', () async {
    await db.returDao
        .catatRetur(productId: 'p1', jenis: JenisRetur.toko, qty: 2);
    expect(await stok(), 12);
    final log = await db.returDao.getRetur('p1', jenis: JenisRetur.toko);
    expect(log.length, 1);
    expect(log.single.harga, isNull);
    expect(await db.select(db.expenses).get(), isEmpty);
    expect(await db.select(db.bukuKasManuals).get(), isEmpty);
  });

  test('retur toko berharga memotong piutang dan membalik margin', () async {
    await db.into(db.customers).insert(CustomersCompanion.insert(
          id: 'c1',
          name: 'TB Makmur',
          sisaHutang: const Value(100000),
        ));
    await db.into(db.receivables).insert(ReceivablesCompanion.insert(
          id: 'RC-1',
          invoiceNo: const Value('TRX-1'),
          customerId: const Value('c1'),
          customerName: const Value('TB Makmur'),
          totalAmount: const Value(100000),
          remainingAmount: const Value(100000),
          remaining: const Value(100000),
          status: const Value('unpaid'),
        ));
    // Retur 2 @15.000 = 30.000: piutang 100.000 -> 70.000,
    // margin (15.000-10.000)x2 = 10.000 jadi Expenses.
    await db.returDao.catatRetur(
      productId: 'p1',
      jenis: JenisRetur.toko,
      qty: 2,
      harga: 15000,
      customerName: 'TB Makmur',
      invoiceNo: 'TRX-1',
    );
    expect(await stok(), 12);
    final rc = await db.select(db.receivables).getSingle();
    expect(rc.remainingAmount, 70000);
    final cust = await db.select(db.customers).getSingle();
    expect(cust.sisaHutang, 70000);
    final exp = await db.select(db.expenses).getSingle();
    expect(exp.amount, 10000);
    expect(exp.category, 'retur_toko');
    // Tanpa piutang tersisa, refund masuk buku kas manual keluar.
    await db.returDao.catatRetur(
      productId: 'p1',
      jenis: JenisRetur.toko,
      qty: 1,
      harga: 15000,
      customerName: 'Umum',
    );
    final kas = await db.select(db.bukuKasManuals).getSingle();
    expect(kas.arah, 'keluar');
    expect(kas.nominal, 15000);
  });

  test('retur supplier berharga memotong hutang, stok tidak minus', () async {
    await db.into(db.payables).insert(PayablesCompanion.insert(
          id: 'PY-1',
          purchaseId: const Value('KULAK-1'),
          supplierName: const Value('Supplier A'),
          totalAmount: const Value(50000),
          remainingAmount: const Value(50000),
          remaining: const Value(50000),
          status: const Value('unpaid'),
        ));
    await db.returDao.catatRetur(
      productId: 'p1',
      jenis: JenisRetur.supplier,
      qty: 3,
      harga: 10000,
      supplierName: 'Supplier A',
      invoiceNo: 'KULAK-1',
    );
    expect(await stok(), 7);
    final py = await db.select(db.payables).getSingle();
    expect(py.remainingAmount, 20000);
    // Keluar melebihi stok ditolak, log tidak bertambah.
    await expectLater(
      db.returDao.catatRetur(
          productId: 'p1', jenis: JenisRetur.rusak, qty: 99, harga: 10000),
      throwsA(isA<Exception>()),
    );
    expect(await stok(), 7);
    expect(await db.returDao.getRetur('p1', jenis: JenisRetur.rusak), isEmpty);
  });

  test('rusak berharga jadi kerugian Expenses', () async {
    await db.returDao.catatRetur(
        productId: 'p1', jenis: JenisRetur.rusak, qty: 2, harga: 10000);
    expect(await stok(), 8);
    final exp = await db.select(db.expenses).getSingle();
    expect(exp.amount, 20000);
    expect(exp.category, 'rusak');
  });

  test('migrasi 33 ke 34 menambah returs + kolom BEP, data lama utuh',
      () async {
    final dir = await Directory.systemTemp.createTemp('migrasi34');
    final file = File('${dir.path}/db.sqlite');
    var lama = LocalDatabase(NativeDatabase(file));
    await lama.into(lama.products).insert(ProductsCompanion.insert(
          id: 'lama',
          name: 'Barang Lama',
          stock: const Value(7),
        ));
    // Mundurkan ke bentuk schema 33.
    await lama.customStatement('DROP TABLE returs');
    await lama.customStatement(
        'ALTER TABLE products DROP COLUMN bep_paket_minus_persen');
    await lama.customStatement('PRAGMA user_version = 33');
    await lama.close();

    final baru = LocalDatabase(NativeDatabase(file));
    final prod = await baru.productDao.getProductById('lama');
    expect(prod, isNotNull);
    expect(prod!.stock, 7);
    expect(prod.bepPaketMinusPersen, 5);
    expect(await baru.select(baru.returs).get(), isEmpty);
    await baru.close();
    await dir.delete(recursive: true);
  });

  test('migrasi 34 ke 35 menghapus rak + SKU, data lama utuh', () async {
    final dir = await Directory.systemTemp.createTemp('migrasi35');
    final file = File('${dir.path}/db.sqlite');
    var lama = LocalDatabase(NativeDatabase(file));
    await lama.into(lama.products).insert(ProductsCompanion.insert(
          id: 'lama',
          name: 'Barang Lama',
          stock: const Value(7),
        ));
    await lama.into(lama.productVariants).insert(
        ProductVariantsCompanion.insert(
            id: 'v1', productId: 'lama', variantName: 'Besar'));
    // Mundurkan ke bentuk schema 34 (kolom rak/SKU masih ada).
    await lama.customStatement(
        'ALTER TABLE products ADD COLUMN code TEXT');
    await lama.customStatement(
        'ALTER TABLE products ADD COLUMN rack_location TEXT');
    await lama.customStatement(
        'ALTER TABLE products ADD COLUMN warehouse_location TEXT');
    await lama.customStatement(
        "UPDATE products SET code = 'KNL', rack_location = 'A1'");
    await lama.customStatement(
        "ALTER TABLE product_variants ADD COLUMN sku_variant TEXT NOT NULL DEFAULT ''");
    await lama.customStatement('PRAGMA user_version = 34');
    await lama.close();

    final baru = LocalDatabase(NativeDatabase(file));
    final prod = await baru.productDao.getProductById('lama');
    expect(prod, isNotNull);
    expect(prod!.stock, 7);
    final varian = await baru.select(baru.productVariants).get();
    expect(varian.single.variantName, 'Besar');
    for (final tabel in ['products', 'product_variants']) {
      final info =
          await baru.customSelect('PRAGMA table_info("$tabel")').get();
      final kolom = info.map((r) => r.read<String>('name')).toSet();
      expect(
          kolom.intersection(
              {'code', 'rack_location', 'warehouse_location', 'sku_variant'}),
          isEmpty);
    }
    await baru.close();
    await dir.delete(recursive: true);
  });

  test('jual paket bahan nipis ditolak, jual biasa melebihi stok ditolak',
      () async {
    // Paket berisi Kanal x1; stok Kanal 10, minimum 5 -> belum nipis.
    await db.into(db.products).insert(ProductsCompanion.insert(
          id: 'pkt',
          name: 'Paket Kanal',
          stock: const Value(0),
          sellPriceGeneral: const Value(20000),
        ));
    await db.paketRakitDao.simpanResep('pkt', [('p1', 1)]);
    TransactionsCompanion header(String id) => TransactionsCompanion.insert(
          id: id,
          invoiceNo: id,
          subtotal: 20000,
          grandTotal: 20000,
          payAmount: const Value(20000),
          status: const Value('paid'),
        );
    TransactionItemsCompanion item(String id, String pid, double qty) =>
        TransactionItemsCompanion.insert(
          id: '$id-$pid',
          transactionId: id,
          productId: pid,
          productName: pid,
          unit: 'pcs',
          quantity: qty,
          conversionFactor: const Value(1),
          tier1Price: 0,
          tier2Price: 0,
          tier3Price: 0,
          appliedTierPrice: 20000,
          subtotal: 20000 * qty,
        );
    // Stok bahan turun ke minimum -> paket tidak bisa dijual.
    await (db.update(db.products)..where((t) => t.id.equals('p1')))
        .write(const ProductsCompanion(stock: Value(5)));
    await expectLater(
      db.prosesTransaksiPenyimpanan(
          dataTransaksi: header('TRX-PKT'),
          itemTransaksi: [item('TRX-PKT', 'pkt', 1)]),
      throwsA(predicate((e) => '$e'.contains('stok nipis'))),
    );
    expect(await stok(), 5);
    // Jual barang biasa melebihi stok ditolak sebelum mutasi.
    await expectLater(
      db.prosesTransaksiPenyimpanan(
          dataTransaksi: header('TRX-BIASA'),
          itemTransaksi: [item('TRX-BIASA', 'p1', 6)]),
      throwsA(isA<Exception>()),
    );
    expect(await stok(), 5);
    expect(await db.select(db.transactions).get(), isEmpty);
  });
}
