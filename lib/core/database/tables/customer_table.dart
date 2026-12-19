import 'package:drift/drift.dart';
@DataClassName('CustomerData')
class Customers extends Table {
  TextColumn get id => text()();
  TextColumn get code => text().nullable()();
  TextColumn get name => text()();
  TextColumn get phone => text().nullable()();
  TextColumn get wa => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get kelurahan => text().nullable()();
  TextColumn get kota => text().nullable()();
  TextColumn get kelas => text().withDefault(const Constant('Retail'))();
  TextColumn get paymentType => text().withDefault(const Constant('Tunai'))();
  TextColumn get tierHarga => text().withDefault(const Constant('Umum'))();
  TextColumn get categoryId => text().nullable()();
  RealColumn get plafonHutang => real().withDefault(const Constant(0))();
  RealColumn get sisaHutang => real().withDefault(const Constant(0))();
  TextColumn get notes => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('aktif'))();
  TextColumn get blacklistReason => text().nullable()();
  TextColumn get blacklistBy => text().nullable()();
  DateTimeColumn get blacklistAt => dateTime().nullable()();
  TextColumn get kartuDosa => text().nullable()();
  // [PEMBAGIAN-CUSTOMER] Satu customer satu Sales penanggung jawab.
  // assignedSalesId null = customer Owner belum dibagi.
  TextColumn get assignedSalesId => text().nullable()();
  // Sumber penambahan: 'owner' atau 'sales'.
  TextColumn get sumberCustomer => text().withDefault(const Constant('owner'))();
  // 'aktif' | 'menunggu_owner' | 'ditolak'. Terpisah dari status
  // aktif/nonaktif lama supaya blacklist tidak tertimpa persetujuan.
  TextColumn get statusPersetujuan => text().withDefault(const Constant('aktif'))();
  TextColumn get requestedBySalesId => text().nullable()();
  TextColumn get approvedBy => text().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();
  BoolColumn get isSynced => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
  @override Set<Column> get primaryKey => {id};
}
/// [PEMBAGIAN-CUSTOMER] Riwayat bagi/pindah/tarik customer oleh Owner.
@DataClassName('CustomerAssignmentHistoryData')
class CustomerAssignmentHistories extends Table {
  TextColumn get id => text()();
  TextColumn get customerId => text()();
  TextColumn get fromSalesId => text().nullable()();
  TextColumn get toSalesId => text().nullable()();
  TextColumn get byOwnerId => text()();
  // 'bagi' | 'pindah' | 'tarik' | 'setuju' | 'tolak'
  TextColumn get aksi => text().withDefault(const Constant('bagi'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  @override Set<Column> get primaryKey => {id};
}
