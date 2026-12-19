import 'package:drift/drift.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/tables/customer_table.dart';
import 'package:ud_putra_kasir/core/utils/pembagian_customer.dart';
part 'customer_dao.g.dart';

@DriftAccessor(tables: [Customers, CustomerAssignmentHistories])
class CustomerDao extends DatabaseAccessor<LocalDatabase> with _$CustomerDaoMixin {
  CustomerDao(LocalDatabase db) : super(db);
  Future<CustomerData?> getCustomerById(String id) => (select(customers)..where((c) => c.id.equals(id))).getSingleOrNull();
  Stream<List<CustomerData>> watchAllCustomers() {
    return (select(customers)..where((c) => c.status.equals('aktif') & c.statusPersetujuan.equals(kPersetujuanAktif))..orderBy([(c) => OrderingTerm.asc(c.name)])).watch();
  }
  Stream<List<CustomerData>> watchBlacklisted() {
    return (select(customers)..where((c) => c.blacklistReason.isNotNull())..orderBy([(c) => OrderingTerm.desc(c.blacklistAt)])).watch();
  }
  Stream<List<CustomerData>> searchCustomer(String q) {
    if(q.isEmpty) return watchAllCustomers();
    return (select(customers)..where((c) => c.name.like('%$q%') | c.wa.like('%$q%') | c.phone.like('%$q%'))).watch();
  }
  // [PEMBAGIAN-CUSTOMER] Jalur buat customer lama, sekarang membawa
  // pembagian: tambahan Owner langsung aktif (assignedSalesId boleh
  // null = belum dibagi); tambahan Sales menunggu Owner.
  Future<String> createCustomerFull({required String name, String? phone, String? wa, String? address, String? kota, String kelas = 'Retail', String paymentType = 'Tunai', String tierHarga = 'Umum', String? assignedSalesId, String sumberCustomer = kSumberOwner, String statusPersetujuan = kPersetujuanAktif, String? requestedBySalesId}) async {
    final now = DateTime.now();
    final id = 'CUS-${now.microsecondsSinceEpoch}';
    await into(customers).insert(CustomersCompanion.insert(
      id: id, code: Value('CUS-${now.millisecondsSinceEpoch.toString().substring(8)}'), name: name,
      phone: Value(phone), wa: Value(wa), address: Value(address), kota: Value(kota),
      kelas: Value(kelas), paymentType: Value(paymentType), tierHarga: Value(tierHarga),
      status: const Value('aktif'), isSynced: const Value(false),
      assignedSalesId: Value(assignedSalesId),
      sumberCustomer: Value(sumberCustomer),
      statusPersetujuan: Value(statusPersetujuan),
      requestedBySalesId: Value(requestedBySalesId),
    ));
    return id;
  }

  /// Semua customer untuk Owner: aktif, belum dibagi, menunggu, ditolak.
  Stream<List<CustomerData>> watchSemuaCustomerOwner() {
    return (select(customers)..orderBy([(c) => OrderingTerm.asc(c.name)])).watch();
  }

  Future<List<CustomerData>> semuaCustomer() => select(customers).get();

  /// Cari customer dobel nama/HP/WA (cek sebelum pengajuan Sales).
  Future<CustomerData?> cariDobel({required String name, String? phone, String? wa}) async {
    for (final c in await semuaCustomer()) {
      if (customerDobel(namaBaru: name, nomorBaru: wa ?? phone, namaLama: c.name, phoneLama: c.phone, waLama: c.wa)) {
        return c;
      }
    }
    return null;
  }

  Future<void> _catatRiwayat({required String customerId, String? dari, String? ke, required String byOwnerId, required String aksi}) async {
    final now = DateTime.now();
    await into(customerAssignmentHistories).insert(CustomerAssignmentHistoriesCompanion.insert(
      id: 'CAH-${now.microsecondsSinceEpoch}',
      customerId: customerId,
      fromSalesId: Value(dari),
      toSalesId: Value(ke),
      byOwnerId: byOwnerId,
      aksi: Value(aksi),
      createdAt: Value(now),
    ));
  }

  /// Owner membagi / memindah / menarik (keSalesId null) customer.
  /// Riwayat tercatat; salesId faktur/piutang lama tidak diubah.
  Future<void> bagiCustomer({required String customerId, required String? keSalesId, required String byOwnerId}) async {
    final c = await getCustomerById(customerId);
    if (c == null) throw Exception('Customer tidak ditemukan');
    if (c.assignedSalesId == keSalesId) return;
    await transaction(() async {
      await (update(customers)..where((t) => t.id.equals(customerId))).write(CustomersCompanion(
        assignedSalesId: Value(keSalesId),
        updatedAt: Value(DateTime.now()),
        isSynced: const Value(false),
      ));
      await _catatRiwayat(customerId: customerId, dari: c.assignedSalesId, ke: keSalesId, byOwnerId: byOwnerId, aksi: aksiPembagian(c.assignedSalesId, keSalesId));
    });
  }

  /// Owner menyetujui pengajuan Sales: aktif + tugas Sales penambah.
  Future<void> setujuiCustomer({required String customerId, required String byOwnerId}) async {
    final c = await getCustomerById(customerId);
    if (c == null) throw Exception('Customer tidak ditemukan');
    final now = DateTime.now();
    await transaction(() async {
      await (update(customers)..where((t) => t.id.equals(customerId))).write(CustomersCompanion(
        statusPersetujuan: const Value(kPersetujuanAktif),
        assignedSalesId: Value(c.requestedBySalesId),
        approvedBy: Value(byOwnerId),
        approvedAt: Value(now),
        updatedAt: Value(now),
        isSynced: const Value(false),
      ));
      await _catatRiwayat(customerId: customerId, dari: c.assignedSalesId, ke: c.requestedBySalesId, byOwnerId: byOwnerId, aksi: 'setuju');
    });
  }

  /// Owner menolak pengajuan Sales: tidak aktif, Sales melihat ditolak.
  Future<void> tolakCustomer({required String customerId, required String byOwnerId}) async {
    final c = await getCustomerById(customerId);
    if (c == null) throw Exception('Customer tidak ditemukan');
    final now = DateTime.now();
    await transaction(() async {
      await (update(customers)..where((t) => t.id.equals(customerId))).write(CustomersCompanion(
        statusPersetujuan: const Value(kPersetujuanDitolak),
        assignedSalesId: const Value(null),
        approvedBy: Value(byOwnerId),
        approvedAt: Value(now),
        updatedAt: Value(now),
        isSynced: const Value(false),
      ));
      await _catatRiwayat(customerId: customerId, dari: c.assignedSalesId, ke: null, byOwnerId: byOwnerId, aksi: 'tolak');
    });
  }

  Stream<List<CustomerAssignmentHistoryData>> watchRiwayatCustomer(String customerId) {
    return (select(customerAssignmentHistories)
          ..where((t) => t.customerId.equals(customerId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }
  Future<void> updateCustomerDebt(String id, double sisa) => (update(customers)..where((c)=> c.id.equals(id))).write(CustomersCompanion(sisaHutang: Value(sisa), updatedAt: Value(DateTime.now()), isSynced: const Value(false)));
  Future<void> setStatus(String id, String status) => (update(customers)..where((c)=> c.id.equals(id))).write(CustomersCompanion(status: Value(status), updatedAt: Value(DateTime.now())));
  Future<void> blacklistCustomer({required String id, required String reason, required String ownerId}) async {
    await (update(customers)..where((c)=> c.id.equals(id))).write(CustomersCompanion(blacklistReason: Value(reason), blacklistBy: Value(ownerId), blacklistAt: Value(DateTime.now()), status: const Value('nonaktif'), updatedAt: Value(DateTime.now())));
  }
  Future<void> unblacklistCustomer(String id) async {
    await (update(customers)..where((c)=> c.id.equals(id))).write(CustomersCompanion(blacklistReason: const Value.absent(), blacklistBy: const Value.absent(), blacklistAt: const Value.absent(), status: const Value('aktif'), updatedAt: Value(DateTime.now())));
  }
}