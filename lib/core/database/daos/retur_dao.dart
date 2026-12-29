import 'package:drift/drift.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/tables/finance_table.dart';
import 'package:ud_putra_kasir/core/database/tables/product_table.dart';
import 'package:ud_putra_kasir/core/database/tables/retur_table.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

part 'retur_dao.g.dart';

/// [RETUR] Jenis retur dari '-' di stok opname.
class JenisRetur {
  static const toko = 'toko';
  static const supplier = 'supplier';
  static const rusak = 'rusak';
  static const lain = 'lain';

  static String label(String jenis) => switch (jenis) {
        toko => 'Retur Toko',
        supplier => 'Retur Supplier',
        rusak => 'Rusak',
        _ => 'Alasan Lain',
      };
}

/// [RETUR] Catat retur/rusak: log + mutasi stok jalur lama + uang,
/// satu transaksi. Harga kosong = mutasi stok saja. Harga terisi:
/// - toko: piutang faktur terpilih/terbaru customer berkurang,
///   sisanya refund kas manual; margin penjualan dibalik lewat
///   Expenses (laba rugi membaca Expenses), stok masuk lagi.
/// - supplier: hutang supplier berkurang, sisanya kas manual masuk;
///   stok keluar, tidak boleh minus.
/// - rusak/lain: stok keluar tidak boleh minus; rusak berharga =
///   kerugian HPP lewat Expenses.
@DriftAccessor(tables: [
  Returs,
  Products,
  Receivables,
  Payables,
  Expenses,
  BukuKasManuals,
])
class ReturDao extends DatabaseAccessor<LocalDatabase> with _$ReturDaoMixin {
  ReturDao(LocalDatabase db) : super(db);

  Stream<List<ReturData>> watchRetur(String productId, {String? jenis}) {
    final q = select(returs)
      ..where((t) => jenis == null
          ? t.productId.equals(productId)
          : t.productId.equals(productId) & t.jenis.equals(jenis))
      ..orderBy([(t) => OrderingTerm.desc(t.date)]);
    return q.watch();
  }

  Future<List<ReturData>> getRetur(String productId, {String? jenis}) =>
      watchRetur(productId, jenis: jenis).first;

  String _teksQty(double v) => v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toString().replaceAll('.', ',');

  /// Simpan satu retur. Mengembalikan ringkasan untuk ditampilkan.
  Future<String> catatRetur({
    required String productId,
    required String jenis,
    required double qty,
    double? harga,
    String? customerName,
    String? supplierName,
    String? invoiceNo,
    String? notes,
    String userId = 'owner-01',
  }) async {
    if (qty <= 0) throw Exception('Qty retur harus lebih dari 0');
    if (harga != null && harga < 0) {
      throw Exception('Harga retur tidak boleh minus');
    }
    final now = DateTime.now();
    await db.pastikanTanggalTerbuka(now, aksi: JenisRetur.label(jenis));
    return transaction(() async {
      final prod = await (select(products)
            ..where((p) => p.id.equals(productId)))
          .getSingleOrNull();
      if (prod == null) throw Exception('Barang tidak ditemukan');
      final label = JenisRetur.label(jenis);
      final ref = 'RTR-${now.microsecondsSinceEpoch}';
      final catatan = [
        label,
        if ((customerName ?? '').trim().isNotEmpty) customerName!.trim(),
        if ((supplierName ?? '').trim().isNotEmpty) supplierName!.trim(),
        if ((invoiceNo ?? '').trim().isNotEmpty) invoiceNo!.trim(),
        if ((notes ?? '').trim().isNotEmpty) notes!.trim(),
      ].join(' • ');
      final ringkas = <String>['$label ${prod.name} x${_teksQty(qty)}'];

      // Stok dulu lewat jalur mutasi lama (audit + kartu stok sama);
      // keluar yang membuat stok minus ditolak di _coreMutation.
      if (jenis == JenisRetur.toko) {
        await db.stockMutationDao.catatItemMasuk(
          productId: productId,
          qty: qty,
          // Masuk kembali senilai HPP kini: HPP MA tidak berubah.
          hargaBeli: prod.buyPrice,
          refNo: ref,
          userId: userId,
          notes: catatan,
        );
      } else {
        await db.stockMutationDao.catatItemKeluar(
          productId: productId,
          qty: qty,
          refNo: ref,
          userId: userId,
          notes: catatan,
        );
      }

      if (harga != null && harga > 0) {
        final total = harga * qty;
        if (jenis == JenisRetur.toko) {
          final potong = await _potongPiutang(
            total: total,
            customerName: customerName,
            invoiceNo: invoiceNo,
            now: now,
          );
          if (potong > 0) {
            ringkas.add('piutang berkurang ${formatRupiah(potong)}');
          }
          final refund = total - potong;
          if (refund > 0) {
            await into(bukuKasManuals).insert(BukuKasManualsCompanion.insert(
              id: 'KAS-$ref',
              tanggal: now,
              arah: 'keluar',
              judul: 'Refund $label ${prod.name} x${_teksQty(qty)}',
              nominal: refund,
            ));
            ringkas.add('refund kas ${formatRupiah(refund)}');
          }
          // Laba rugi: margin penjualan asal dibalik. Omset/HPP asal
          // tetap di faktur; Expenses dibaca laporan laba rugi dan
          // Cermin Laba sebagai pengurang laba.
          final margin = (harga - prod.buyPrice) * qty;
          if (margin != 0) {
            await into(expenses).insert(ExpensesCompanion.insert(
              id: 'EXP-$ref',
              title: '$label ${prod.name} x${_teksQty(qty)}',
              amount: margin,
              category: const Value('retur_toko'),
              date: Value(now),
              notes: Value(catatan),
            ));
          }
        } else if (jenis == JenisRetur.supplier) {
          final potong = await _potongHutang(
            total: total,
            supplierName: supplierName,
            invoiceNo: invoiceNo,
            now: now,
          );
          if (potong > 0) {
            ringkas.add('hutang berkurang ${formatRupiah(potong)}');
          }
          final kembali = total - potong;
          if (kembali > 0) {
            await into(bukuKasManuals).insert(BukuKasManualsCompanion.insert(
              id: 'KAS-$ref',
              tanggal: now,
              arah: 'masuk',
              judul: 'Refund $label ${prod.name} x${_teksQty(qty)}',
              nominal: kembali,
            ));
            ringkas.add('kas masuk ${formatRupiah(kembali)}');
          }
        } else if (jenis == JenisRetur.rusak) {
          await into(expenses).insert(ExpensesCompanion.insert(
            id: 'EXP-$ref',
            title: 'Rusak ${prod.name} x${_teksQty(qty)}',
            amount: total,
            category: const Value('rusak'),
            date: Value(now),
            notes: Value(catatan),
          ));
          ringkas.add('kerugian ${formatRupiah(total)}');
        }
        // Alasan lain berharga: stok saja yang bergerak di atas;
        // harga tersimpan di log retur.
      }

      await into(returs).insert(RetursCompanion.insert(
        id: ref,
        productId: productId,
        jenis: jenis,
        qty: qty,
        harga: Value(harga),
        customerName: Value(
            (customerName ?? '').trim().isEmpty ? null : customerName!.trim()),
        supplierName: Value(
            (supplierName ?? '').trim().isEmpty ? null : supplierName!.trim()),
        invoiceNo:
            Value((invoiceNo ?? '').trim().isEmpty ? null : invoiceNo!.trim()),
        date: Value(now),
        notes: Value((notes ?? '').trim().isEmpty ? null : notes!.trim()),
      ));
      await db.auditLogDao.catat(userId: 'owner-01', aksi: 'RETUR', judul: 'Retur $jenis qty $qty', deskripsi: ringkas.join(', '), referensi: ref, fraud: harga != null && harga > 0, nilai: (harga ?? 0) * qty);
      return '${ringkas.join(', ')} tersimpan';
    });
  }

  /// Kurangi piutang faktur terpilih, atau piutang terbaru customer
  /// itu bila faktur tidak dipilih. Tanpa cash: bukan DebtPayments.
  Future<double> _potongPiutang({
    required double total,
    String? customerName,
    String? invoiceNo,
    required DateTime now,
  }) async {
    final semua = await (select(receivables)
          ..where((t) => t.remainingAmount.isBiggerThanValue(0))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    ReceivableData? target;
    final inv = (invoiceNo ?? '').trim().toLowerCase();
    final nama = (customerName ?? '').trim().toLowerCase();
    if (inv.isNotEmpty) {
      target = semua
          .where((r) => (r.invoiceNo ?? '').toLowerCase() == inv)
          .firstOrNull;
    }
    if (target == null && nama.isNotEmpty) {
      target = semua
          .where((r) => (r.customerName ?? '').toLowerCase() == nama)
          .firstOrNull;
    }
    if (target == null) return 0;
    final potong =
        total > target.remainingAmount ? target.remainingAmount : total;
    final sisa = target.remainingAmount - potong;
    await (update(receivables)..where((t) => t.id.equals(target!.id))).write(
      ReceivablesCompanion(
        remainingAmount: Value(sisa),
        remaining: Value(sisa),
        status: Value(sisa <= 0
            ? 'paid'
            : target.status == 'macet'
                ? 'macet'
                : target.paidAmount > 0
                    ? 'partial'
                    : 'unpaid'),
        isSynced: const Value(false),
        updatedAt: Value(now),
      ),
    );
    if (target.customerId != null) {
      final cust = await (db.select(db.customers)
            ..where((t) => t.id.equals(target!.customerId!)))
          .getSingleOrNull();
      if (cust != null) {
        final sisaCust = cust.sisaHutang - potong;
        await (db.update(db.customers)..where((t) => t.id.equals(cust.id)))
            .write(CustomersCompanion(
          sisaHutang: Value(sisaCust < 0 ? 0 : sisaCust),
          isSynced: const Value(false),
          updatedAt: Value(now),
        ));
      }
    }
    return potong;
  }

  /// Kurangi hutang faktur kulak terpilih, atau hutang terbaru
  /// supplier itu. Tanpa cash: bukan DebtPayments.
  Future<double> _potongHutang({
    required double total,
    String? supplierName,
    String? invoiceNo,
    required DateTime now,
  }) async {
    final semua = await (select(payables)
          ..where((t) => t.remainingAmount.isBiggerThanValue(0))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    PayableData? target;
    final inv = (invoiceNo ?? '').trim().toLowerCase();
    final nama = (supplierName ?? '').trim().toLowerCase();
    if (inv.isNotEmpty) {
      target = semua
          .where((r) => (r.purchaseId ?? '').toLowerCase() == inv)
          .firstOrNull;
    }
    if (target == null && nama.isNotEmpty) {
      target = semua
          .where((r) => (r.supplierName ?? '').toLowerCase() == nama)
          .firstOrNull;
    }
    if (target == null) return 0;
    final potong =
        total > target.remainingAmount ? target.remainingAmount : total;
    final sisa = target.remainingAmount - potong;
    await (update(payables)..where((t) => t.id.equals(target!.id))).write(
      PayablesCompanion(
        remainingAmount: Value(sisa),
        remaining: Value(sisa),
        status: Value(sisa <= 0
            ? 'paid'
            : target.status == 'macet'
                ? 'macet'
                : target.paidAmount > 0
                    ? 'partial'
                    : 'unpaid'),
        isSynced: const Value(false),
        updatedAt: Value(now),
      ),
    );
    return potong;
  }
}
