import 'package:drift/drift.dart';
import 'product_table.dart';

/// [PAKET-RAKIT] Resep paket: satu baris = satu item isi paket.
/// Paketnya sendiri adalah baris Products biasa (kode sendiri, harga
/// jual + tier seperti barang); stok paket TIDAK dicatat di barisnya,
/// stok hidup hanya di item isi. Jual/kulak paket menggerakkan stok
/// item isi sesuai resep ini.
@DataClassName('ProductBundleItemData')
class ProductBundleItems extends Table {
  TextColumn get bundleProductId =>
      text().references(Products, #id, onDelete: KeyAction.cascade)();
  TextColumn get componentProductId =>
      text().references(Products, #id, onDelete: KeyAction.cascade)();
  RealColumn get qtyPerBundle => real().withDefault(const Constant(1))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  @override
  Set<Column> get primaryKey => {bundleProductId, componentProductId};
}
