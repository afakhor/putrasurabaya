import 'package:drift/drift.dart';
import 'customer_table.dart';
import 'product_table.dart';

/// [SURAT-PESANAN] Pesanan customer dari Salesman. Belum terkirim =
/// belum jadi faktur, stok belum keluar, piutang belum lahir.
/// Terkirim = jadi faktur lewat jalur simpan faktur lama
/// (prosesTransaksiPenyimpanan), transactionId/invoiceNo terisi.
/// Diskon hanya Ajukan Owner: discountStatus 'menunggu_owner'
/// menahan konversi jadi faktur.
@DataClassName('SalesOrderData')
class SalesOrders extends Table {
  TextColumn get id => text()();
  TextColumn get orderNo => text()();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get customerName => text().nullable()();
  TextColumn get salesId => text().nullable()();
  // belum_terkirim | terkirim | batal
  TextColumn get status =>
      text().withDefault(const Constant('belum_terkirim'))();
  RealColumn get subtotal => real().withDefault(const Constant(0))();
  RealColumn get discountPercent => real().withDefault(const Constant(0))();
  RealColumn get discountTotal => real().withDefault(const Constant(0))();
  RealColumn get grandTotal => real().withDefault(const Constant(0))();
  // tanpa_diskon | menunggu_owner | disetujui | ditolak
  TextColumn get discountStatus =>
      text().withDefault(const Constant('tanpa_diskon'))();
  TextColumn get transactionId => text().nullable()();
  TextColumn get invoiceNo => text().nullable()();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get date => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deliveredAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SalesOrderItemData')
class SalesOrderItems extends Table {
  TextColumn get id => text()();
  TextColumn get orderId =>
      text().references(SalesOrders, #id, onDelete: KeyAction.cascade)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  TextColumn get unit => text().withDefault(const Constant('pcs'))();
  RealColumn get conversionFactor =>
      real().withDefault(const Constant(1.0))();
  RealColumn get quantity => real()();
  IntColumn get selectedTier => integer().withDefault(const Constant(0))();
  RealColumn get price => real()();
  RealColumn get subtotal => real()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column> get primaryKey => {id};
}
