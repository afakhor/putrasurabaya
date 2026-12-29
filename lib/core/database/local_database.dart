import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'tables/user_table.dart';
import 'tables/product_table.dart';
import 'tables/bundle_table.dart'; // [PAKET-RAKIT] resep paket
import 'tables/stock_mutation_table.dart';
import 'tables/customer_table.dart';
import 'tables/transaction_table.dart';
import 'tables/finance_table.dart';
import 'tables/supplier_table.dart';
import 'tables/category_table.dart';
import 'tables/purchase_table.dart';
import 'tables/audit_log_table.dart';
import 'tables/closing_book_table.dart';
import 'tables/sales_order_table.dart'; // [SURAT-PESANAN]
import 'tables/retur_table.dart'; // [RETUR] log retur/rusak
import 'daos/user_dao.dart';
import 'daos/dashboard_dao.dart';
import 'daos/category_dao.dart';
import 'daos/product_dao.dart';
import 'daos/customer_dao.dart';
import 'daos/supplier_dao.dart';
import 'daos/payables_dao.dart';
import 'daos/receivables_dao.dart';
import 'daos/stock_mutation_dao.dart';
import 'daos/paket_rakit_dao.dart'; // [PAKET-RAKIT]
import '../utils/paket_rakit.dart'; // [PAKET-RAKIT] hitung resep
import 'daos/audit_log_dao.dart';
import 'daos/transaction_dao.dart';
import 'daos/report_dao.dart';
import 'daos/shift_dao.dart';
import 'daos/expense_dao.dart';
import 'daos/retur_dao.dart'; // [RETUR]
part 'local_database.g.dart';

@DriftDatabase(tables: [Users, ShiftKasir, Categories, Products, ProductAssets, ProductUnits, ProductVariants, ProductBundleItems, Suppliers, StockMutations, Purchases, PurchaseItems, Transactions, TransactionItems, Customers, Payables, Receivables, DebtPayments, Expenses, AuditLogs, FraudAlerts, ClosingBooks, CategoryReportSnapshots, SalesOrders, SalesOrderItems, CustomerAssignmentHistories, TerminJadwals, BukuKasManuals, Returs])
class LocalDatabase extends _$LocalDatabase {
  // Executor opsional hanya untuk test (database in-memory);
  // pemakaian aplikasi persis seperti sebelumnya.
  LocalDatabase([QueryExecutor? executor])
      : super(executor ?? driftDatabase(name: 'putra_sby_db_v21'));
  late final UserDao userDao = UserDao(this);
  late final DashboardDao dashboardDao = DashboardDao(this);
  late final CategoryDao categoryDao = CategoryDao(this);
  late final ProductDao productDao = ProductDao(this);
  late final CustomerDao customerDao = CustomerDao(this);
  late final SupplierDao supplierDao = SupplierDao(this);
  late final PayablesDao payablesDao = PayablesDao(this);
  late final ReceivablesDao receivablesDao = ReceivablesDao(this);
  late final StockMutationDao stockMutationDao = StockMutationDao(this);
  late final PaketRakitDao paketRakitDao = PaketRakitDao(this); // [PAKET-RAKIT]
  late final AuditLogDao auditLogDao = AuditLogDao(this);
  late final TransactionDao transactionDao = TransactionDao(this);
  late final ReportDao reportDao = ReportDao(this);
  late final ShiftDao shiftDao = ShiftDao(this);
  late final ExpenseDao expenseDao = ExpenseDao(this);
  late final ReturDao returDao = ReturDao(this); // [RETUR]
  AuditLogDao get fraudAlertDao => auditLogDao;
  
  @override int get schemaVersion => 34; // [RETUR+BEP-PAKET] 34: tabel returs + kolom bep paket; 33: termin + buku kas manual
  
  @override MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      await into(users).insert(UsersCompanion.insert(id: 'owner-01', name: 'Owner Putra Surabaya', role: 'owner', username: const Value('owner'), passwordHash: const Value('owner'), pinCode: const Value('123456'), status: const Value('aktif'), createdAt: Value(DateTime.now()), canOverridePrice: const Value(true), canGiveDiscount: const Value(true), canVoidTransaction: const Value(true), canManageStock: const Value(true), canCreateCustomer: const Value(true), canCollectPayment: const Value(true), canProcessReturn: const Value(true), maxDiscountPercent: const Value(100), isSynced: const Value(false), canDeleteTransaction: const Value(true), canEditHpp: const Value(true), canViewProfit: const Value(true), canViewDashboardBos: const Value(true)));
      await categoryDao.seedDefaults();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if(from < 27){
        await m.createTable(closingBooks);
        await m.createTable(categoryReportSnapshots);
      }
      // [PAKET-RAKIT] tabel resep paket saja; data lama tidak disentuh.
      if(from < 28){
        await m.createTable(productBundleItems);
      }
      // [CERMIN-LABA] kolom snapshot kas/void saja; data lama aman.
      // Dari <27 tabel closing baru dibuat createTable di atas dengan
      // skema terbaru, jadi addColumn hanya untuk DB 27/28.
      // [DASHBOARD-SALESMAN] target omset per Salesman; data lama aman.
      if(from < 30){
        await m.addColumn(users, users.targetOmsetBulan);
      }
      // [SURAT-PESANAN] tabel pesanan saja; data lama tidak disentuh.
      if(from < 31){
        await m.createTable(salesOrders);
        await m.createTable(salesOrderItems);
      }
      // [PEMBAGIAN-CUSTOMER] kolom pembagian + tabel riwayat saja.
      // Customer lama tetap aktif milik Owner, belum dibagi
      // (assignedSalesId null); tidak ditebak dari faktur lama.
      if(from < 32){
        await m.addColumn(customers, customers.assignedSalesId);
        await m.addColumn(customers, customers.sumberCustomer);
        await m.addColumn(customers, customers.statusPersetujuan);
        await m.addColumn(customers, customers.requestedBySalesId);
        await m.addColumn(customers, customers.approvedBy);
        await m.addColumn(customers, customers.approvedAt);
        await m.createTable(customerAssignmentHistories);
      }
      if(from < 33){
        await m.createTable(terminJadwals);
        await m.createTable(bukuKasManuals);
      }
      // [RETUR+BEP-PAKET] tabel log retur + kolom x BEP paket saja;
      // data lama tidak disentuh, x lama terisi default 5.
      if(from < 34){
        await m.createTable(returs);
        await m.addColumn(products, products.bepPaketMinusPersen);
      }
      if(from >= 27 && from < 29){
        await m.addColumn(closingBooks, closingBooks.kasMasuk);
        await m.addColumn(closingBooks, closingBooks.kasKeluar);
        await m.addColumn(closingBooks, closingBooks.arusKas);
        await m.addColumn(closingBooks, closingBooks.totalVoid);
      }
    },
    beforeOpen: (details) async { await customStatement('PRAGMA foreign_keys = ON;'); },
  );

  // [CERMIN-LABA] Penegakan kunci periode di jalur simpan pusat.
  // Tanggal yang jatuh di closing terkunci ditolak; koreksi harus
  // dicatat pada periode berikutnya yang masih terbuka.
  Future<void> pastikanTanggalTerbuka(DateTime tanggal, {String aksi = 'Transaksi'}) async {
    final terkunci = await (select(closingBooks)
          ..where((t) =>
              t.isLocked.equals(true) &
              t.startDate.isSmallerOrEqualValue(tanggal) &
              t.endDate.isBiggerOrEqualValue(tanggal))
          ..limit(1))
        .getSingleOrNull();
    if (terkunci != null) {
      final label = terkunci.periodeLabel.isNotEmpty
          ? terkunci.periodeLabel
          : terkunci.periode;
      throw Exception(
          '$aksi ditolak: periode $label sudah ditutup dan terkunci. Catat koreksi di periode berikutnya.');
    }
  }

  Future<void> _pastikanCompanionTerbuka({
    required Value<DateTime> date,
    required Value<DateTime> createdAt,
    required String aksi,
  }) async {
    final now = DateTime.now();
    await pastikanTanggalTerbuka(date.present ? date.value : now, aksi: aksi);
    if (createdAt.present) {
      await pastikanTanggalTerbuka(createdAt.value, aksi: aksi);
    }
  }

  // LOGIKA LAMA - TIDAK DIUBAH SAMA SEKALI
  Future<void> prosesTransaksiPenyimpanan({required TransactionsCompanion dataTransaksi, required List<TransactionItemsCompanion> itemTransaksi}) async {
    await _pastikanCompanionTerbuka(date: dataTransaksi.date, createdAt: dataTransaksi.createdAt, aksi: 'Faktur customer'); // [CERMIN-LABA]
    await transaction(() async {
      // [PAKET-RAKIT] Baris paket tetap satu baris faktur, tetapi stok
      // yang keluar adalah item isinya per resep. Kecukupan SEMUA
      // baris dicek dulu sebelum mutasi apa pun (atomik).
      final resepPerBaris = <int, List<BahanPaket>>{};
      final kebutuhan = <String, double>{};
      for (var i = 0; i < itemTransaksi.length; i++) {
        final item = itemTransaksi[i];
        final qtyDasar = item.quantity.value * item.conversionFactor.value;
        final bahan = await paketRakitDao.resepPaket(item.productId.value);
        if (bahan.isEmpty) {
          kebutuhan[item.productId.value] =
              (kebutuhan[item.productId.value] ?? 0) + qtyDasar;
        } else {
          resepPerBaris[i] = bahan;
          for (final b in bahan) {
            kebutuhan[b.productId] =
                (kebutuhan[b.productId] ?? 0) + b.qtyPerPaket * qtyDasar;
          }
        }
      }
      // [STOK-NIPIS] Paket tidak dijual bila ada bahan isi yang
      // stoknya nipis (sisa <= minimum), walau bisa-paket masih ada.
      for (final e in resepPerBaris.entries) {
        final nipis = bahanNipisPaket(e.value);
        if (nipis.isNotEmpty) {
          final paket =
              await productDao.getProductById(itemTransaksi[e.key].productId.value);
          final b = nipis.first;
          throw Exception(
              'Paket ${paket?.name ?? ''} tidak bisa dijual: bahan ${b.nama} stok nipis, sisa ${_qtyPaketTeks(b.stok)} ${b.satuan} (minimum ${_qtyPaketTeks(b.minStock)} ${b.satuan})');
        }
      }
      // [STOK-TIDAK-MINUS] Kecukupan semua baris (barang biasa dan
      // bahan paket, digabung per barang) dicek sebelum mutasi apa
      // pun; stok hasil penjualan tidak pernah negatif.
      for (final e in kebutuhan.entries) {
        final prod = await productDao.getProductById(e.key);
        if (prod == null) continue;
        if (prod.stock + 1e-9 < e.value) {
          throw Exception(
              'Stok ${prod.name} tidak cukup: butuh ${_qtyPaketTeks(e.value)} ${prod.unit}, sisa ${_qtyPaketTeks(prod.stock)} ${prod.unit}');
        }
      }
      await into(transactions).insert(dataTransaksi);
      String custName = 'Umum'; String? custId = dataTransaksi.customerId.value;
      if(custId!= null){ final c = await (select(customers)..where((t)=> t.id.equals(custId))).getSingleOrNull(); if(c!= null) custName = c.name; }
      for (var i = 0; i < itemTransaksi.length; i++) {
        final item = itemTransaksi[i];
        final bahan = resepPerBaris[i];
        if (bahan == null) {
          await into(transactionItems).insert(item);
          await stockMutationDao.catatPenjualanDirect(productId: item.productId.value, qty: item.quantity.value * item.conversionFactor.value, refNo: dataTransaksi.invoiceNo.value, userId: dataTransaksi.salesId.value?? 'kasir-01', customerName: custName, paymentStatus: dataTransaksi.status.value.toUpperCase(), tier: item.selectedTier.value, hargaJual: item.appliedTierPrice.value, total: item.subtotal.value);
        } else {
          // [PAKET-RAKIT] HPP baris = HPP resep saat transaksi; stok
          // baris paket tidak berkurang, bahan yang keluar per resep.
          final qtyDasar = item.quantity.value * item.conversionFactor.value;
          final hppResep = await paketRakitDao.sinkronHppPaket(item.productId.value);
          await into(transactionItems).insert(item.copyWith(buyPriceAtTransaction: Value(hppResep)));
          final paket = await productDao.getProductById(item.productId.value);
          for (final b in bahan) {
            await stockMutationDao.catatPenjualanDirect(productId: b.productId, qty: b.qtyPerPaket * qtyDasar, refNo: dataTransaksi.invoiceNo.value, userId: dataTransaksi.salesId.value ?? 'kasir-01', customerName: custName, paymentStatus: dataTransaksi.status.value.toUpperCase(), notes: 'Paket Rakit: ${paket?.name ?? item.productId.value} x${_qtyPaketTeks(qtyDasar)} (${_qtyPaketTeks(b.qtyPerPaket)} per paket)');
          }
        }
      }
      if (dataTransaksi.remainingDebt.value > 0 && custId!= null) {
        final now = DateTime.now();
        await into(receivables).insert(ReceivablesCompanion.insert(id: 'RC-${dataTransaksi.id.value}', transactionId: Value(dataTransaksi.id.value), invoiceNo: Value(dataTransaksi.invoiceNo.value), customerId: Value(custId), customerIdRef: Value(custId), customerName: Value(custName), salesId: Value(dataTransaksi.salesId.value), salesmanId: Value(dataTransaksi.salesId.value), totalAmount: Value(dataTransaksi.grandTotal.value), amount: Value(dataTransaksi.grandTotal.value), paidAmount: Value(dataTransaksi.payAmount.value), remainingAmount: Value(dataTransaksi.remainingDebt.value), remaining: Value(dataTransaksi.remainingDebt.value), dueDate: Value(dataTransaksi.dueDate.value?? DateTime.now().add(const Duration(days: 14))), invoiceDate: Value(now), status: const Value('belum_lunas'), kenapaNgendap: Value('MACET'), umurNgendap: const Value(0), statusNgendapWarna: const Value('HIJAU')));
        final cust = await (select(customers)..where((t)=> t.id.equals(custId))).getSingleOrNull(); if(cust!=null){ await (update(customers)..where((t)=> t.id.equals(cust.id))).write(CustomersCompanion(sisaHutang: Value(cust.sisaHutang + dataTransaksi.remainingDebt.value), updatedAt: Value(DateTime.now()))); }
      }
    });
  }
  
  Future<void> prosesPembelianPenyimpanan({required PurchasesCompanion dataPembelian, required List<PurchaseItemsCompanion> itemPembelian}) async {
    await _pastikanCompanionTerbuka(date: dataPembelian.date, createdAt: dataPembelian.createdAt, aksi: 'Faktur supplier'); // [CERMIN-LABA]
    await transaction(() async {
      await into(purchases).insert(dataPembelian);
      // [DRAFT-KILAT] harga beli baris kulak per satuan terpilih (mis.
      // per dus); HPP rata-rata tetap per satuan dasar -> dibagi faktor.
      // Faktor 1 = perilaku persis seperti dulu.
      for (final item in itemPembelian) {
        await into(purchaseItems).insert(item);
        // [PAKET-RAKIT] Kulak paket: baris kulak tetap satu baris paket,
        // stok item isi yang masuk per resep. Harga beli paket dibagi ke
        // bahan proporsional menurut nilai resep, HPP MA tiap bahan
        // diperbarui lewat jalur lama. Barang biasa persis seperti dulu.
        final bahan = await paketRakitDao.resepPaket(item.productId.value);
        if (bahan.isEmpty) {
          await stockMutationDao.catatMasukDirect(productId: item.productId.value, qtyMasuk: item.quantity.value * item.conversionFactor.value, hargaBeliPerPcs: item.conversionFactor.value > 0 ? item.buyPrice.value / item.conversionFactor.value : item.buyPrice.value, refNo: dataPembelian.invoiceNo.value, userId: dataPembelian.userId.value);
        } else {
          final qtyDasar = item.quantity.value * item.conversionFactor.value;
          final hargaPerPaket = item.conversionFactor.value > 0 ? item.buyPrice.value / item.conversionFactor.value : item.buyPrice.value;
          final distribusi = distribusiHargaKulakPaket(hargaBeliPerPaket: hargaPerPaket, bahan: bahan);
          final paket = await productDao.getProductById(item.productId.value);
          for (var j = 0; j < bahan.length; j++) {
            await stockMutationDao.catatMasukDirect(productId: bahan[j].productId, qtyMasuk: bahan[j].qtyPerPaket * qtyDasar, hargaBeliPerPcs: distribusi[j], refNo: dataPembelian.invoiceNo.value, userId: dataPembelian.userId.value, notes: 'Paket Rakit kulak: ${paket?.name ?? item.productId.value} x${_qtyPaketTeks(qtyDasar)} (${_qtyPaketTeks(bahan[j].qtyPerPaket)} per paket)');
          }
          await paketRakitDao.sinkronHppPaket(item.productId.value);
        }
      }
      if (dataPembelian.debtAmount.value > 0) { final sup = await (select(suppliers)..where((t)=> t.id.equals(dataPembelian.supplierId.value))).getSingleOrNull(); await into(payables).insert(PayablesCompanion.insert(id: 'PY-${dataPembelian.id.value}', purchaseId: Value(dataPembelian.id.value), supplierId: Value(dataPembelian.supplierId.value), supplierName: Value(sup?.name), totalAmount: Value(dataPembelian.totalAmount.value), amount: Value(dataPembelian.totalAmount.value), paidAmount: Value(dataPembelian.paidAmount.value), remainingAmount: Value(dataPembelian.debtAmount.value), remaining: Value(dataPembelian.debtAmount.value), dueDate: Value(dataPembelian.dueDate.value?? DateTime.now().add(const Duration(days: 30))), status: const Value('belum_lunas'))); }
    });
  }
  
  Future<void> onPayablePaid({required String invoiceNo, required double amount, required String userId, String paymentMethod = 'TUNAI', DateTime? paymentDate}) async { 
    var payable = await (select(payables)..where((t)=> t.purchaseId.equals(invoiceNo))).getSingleOrNull(); 
    payable??= await (select(payables)..where((t)=> t.id.equals(invoiceNo))).getSingleOrNull(); 
    if(payable==null) throw Exception('Payable $invoiceNo tidak ditemukan'); 
    await payablesDao.bayarAngsuranHutang(payableId: payable.id, nominalBayar: amount, paymentMethod: paymentMethod, paymentDate: paymentDate, notes: 'Bayar via Invoice $invoiceNo by $userId'); 
  }

  // INI YANG HILANG DI VERSI BARU KAMU - SAYA KEMBALIKAN BIAR PEMBELIAN IN_TRANSIT TETAP JALAN
  Future<void> onPurchaseCreatedFull({required PurchasesCompanion dataPembelian, required List<PurchaseItemsCompanion> items, bool isBarangDiterima = true}) async { 
    if(!isBarangDiterima){ 
      await _pastikanCompanionTerbuka(date: dataPembelian.date, createdAt: dataPembelian.createdAt, aksi: 'Faktur supplier'); // [CERMIN-LABA]
      await transaction(() async { 
        await into(purchases).insert(dataPembelian.copyWith(status: const Value('in_transit'))); 
        if (dataPembelian.debtAmount.value > 0) { 
          final sup = await (select(suppliers)..where((t)=> t.id.equals(dataPembelian.supplierId.value))).getSingleOrNull(); 
          await into(payables).insert(PayablesCompanion.insert(id: 'PY-${dataPembelian.id.value}', purchaseId: Value(dataPembelian.id.value), supplierId: Value(dataPembelian.supplierId.value), supplierName: Value(sup?.name), totalAmount: Value(dataPembelian.totalAmount.value), amount: Value(dataPembelian.totalAmount.value), paidAmount: Value(dataPembelian.paidAmount.value), remainingAmount: Value(dataPembelian.debtAmount.value), remaining: Value(dataPembelian.debtAmount.value), dueDate: Value(dataPembelian.dueDate.value?? DateTime.now().add(const Duration(days: 30))), status: const Value('belum_lunas'))); 
        } 
      }); 
    } else { 
      await prosesPembelianPenyimpanan(dataPembelian: dataPembelian, itemPembelian: items); 
    } 
  }
}
final localDatabaseProvider = Provider<LocalDatabase>((ref) { final db = LocalDatabase(); ref.keepAlive(); return db; });
final allProductsStreamProvider = StreamProvider<List<ProductData>>((ref) { final db = ref.watch(localDatabaseProvider); return db.productDao.watchActiveProducts(); });
final productsStreamProvider = allProductsStreamProvider;
final activeProductsStreamProvider = allProductsStreamProvider;
/// [PAKET-RAKIT] Teks qty ringkas: 6 -> "6", 1.5 -> "1,5".
String _qtyPaketTeks(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString().replaceAll('.', ',');
