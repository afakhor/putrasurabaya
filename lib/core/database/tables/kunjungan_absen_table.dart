import 'package:drift/drift.dart';
import 'customer_table.dart';

/// [GPS-CAMERA] Bukti absen kunjungan salesman. Foto di file lokal
/// HP salesman (tidak ikut .bskr), baris ini menyimpan lokasi,
/// alamat, waktu fix GPS, dan segel foto. Tidak ada field edit.
@DataClassName('KunjunganAbsenData')
class KunjunganAbsens extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get customerName => text().withDefault(const Constant(''))();
  TextColumn get salesId => text().withDefault(const Constant(''))();
  TextColumn get salesName => text().withDefault(const Constant(''))();
  TextColumn get fotoPath => text().withDefault(const Constant(''))();
  RealColumn get latitude => real().withDefault(const Constant(0))();
  RealColumn get longitude => real().withDefault(const Constant(0))();
  RealColumn get akurasi => real().withDefault(const Constant(0))();
  TextColumn get alamat => text().withDefault(const Constant(''))();
  DateTimeColumn get waktuGps => dateTime()();
  TextColumn get segel => text().withDefault(const Constant(''))();
  TextColumn get hashFoto => text().withDefault(const Constant(''))();
  TextColumn get catatan => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override
  Set<Column> get primaryKey => {id};
}
