import 'package:drift/drift.dart';
import 'product_table.dart';

/// [RETUR] Log retur/rusak per barang, dicatat dari '-' di stok
/// opname. jenis: 'toko' (customer kembali, stok masuk),
/// 'supplier' (kembali ke supplier, stok keluar), 'rusak' dan
/// 'lain' (stok keluar). harga null = hanya mutasi stok, tanpa
/// uang; harga terisi = stok + uang (piutang/hutang/kas/laba).
@DataClassName('ReturData')
class Returs extends Table {
  TextColumn get id => text()();
  TextColumn get productId =>
      text().references(Products, #id, onDelete: KeyAction.cascade)();
  TextColumn get jenis => text()();
  RealColumn get qty => real()();
  RealColumn get harga => real().nullable()();
  TextColumn get customerName => text().nullable()();
  TextColumn get supplierName => text().nullable()();
  TextColumn get invoiceNo => text().nullable()();
  DateTimeColumn get date => dateTime().withDefault(currentDateAndTime)();
  TextColumn get notes => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}
