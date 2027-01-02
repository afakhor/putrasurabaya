import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_database.dart';
import '../../../core/utils/config.dart';
import 'package:intl/intl.dart';
import 'faktur_menunggu_page.dart';
import 'master_barang_page.dart';
import 'payables/payables_dashboard_page.dart';
import 'receivables/receivables_dashboard_page.dart';
import 'widgets/sheet_bayar_kalender.dart';
import '../../../core/utils/bayar_kalender.dart';

final financeProvider = StreamProvider((ref) => ref.watch(localDatabaseProvider).dashboardDao.watchFinanceSummary());
final riskProvider = StreamProvider((ref) => ref.watch(localDatabaseProvider).dashboardDao.watchOwnerRiskStatus());

class DashboardOwnerPage extends ConsumerWidget {
  const DashboardOwnerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final finance = ref.watch(financeProvider);
    final risk = ref.watch(riskProvider);
    final fmt = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 2);
    final db = ref.watch(localDatabaseProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: finance.when(
        data: (d) => ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
          children: [
            risk.when(
              data: (r) => GlassCard(
                child: Row(
                  children: [
                    const Icon(Icons.shield_rounded, color: Colors.green),
                    const SizedBox(width: 8),
                    Text('Status Toko: $r', style: const TextStyle(fontWeight: FontWeight.bold, fontFamily: 'Poppins')),
                  ],
                ),
              ),
              loading: () => const SizedBox(),
              error: (_, __) => const SizedBox(),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.4,
              children: [
                _card(context, 'Omset Hari Ini', fmt.format(d.omsetHariIni), '${d.jumlahTransaksiHariIni} faktur', Icons.trending_up_rounded, Colors.blue, null),
                _card(context, 'Laba Kotor Hari Ini', fmt.format(d.labaKotorHariIni), 'Pengeluaran ${fmt.format(d.pengeluaranHariIni)}', Icons.account_balance_wallet_rounded, Colors.green, null),
                _card(context, 'Piutang Customer', fmt.format(d.totalSisaPiutang), '${d.jumlahPiutangAktif} faktur belum lunas', Icons.receipt_long_rounded, Colors.orange, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReceivablesDashboardPage()))),
                _card(context, 'Hutang Supplier', fmt.format(d.totalSisaHutang), '${d.jumlahHutangAktif} faktur belum lunas', Icons.money_off_rounded, Colors.red, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PayablesDashboardPage()))),
                _card(context, 'Stok Menipis', '${d.stokMenipisCount} item', 'Stok di bawah min stock', Icons.warning_rounded, Colors.purple, () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MasterBarangPage()))),
                StreamBuilder<List<SalesOrderData>>(
                  stream: (db.select(db.salesOrders)
                        ..where((t) =>
                            t.status.equals('menunggu_owner') |
                            t.status.equals('belum_terkirim')))
                      .watch(),
                  builder: (_, snap) => _card(
                      context,
                      'Faktur Menunggu Owner',
                      '${snap.data?.length ?? 0} faktur sales',
                      'Edit · Kirim · Tidak Kirim · Bukti absen',
                      Icons.fact_check_rounded,
                      Colors.deepPurple,
                      () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const FakturMenungguPage()))),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _judulSeksi(Icons.event_busy_rounded, Colors.red, 'Jatuh Tempo Lewat', 'Dari input faktur customer & supplier'),
            _seksiJatuhTempo(context, db, fmt),
            const SizedBox(height: 16),
            _judulSeksi(Icons.warning_amber_rounded, Colors.purple, 'Stok Nipis / Habis', 'Dari master barang & mutasi stok'),
            _seksiStokNipis(db),
            const SizedBox(height: 16),
            _judulSeksi(Icons.bolt_rounded, Colors.teal, 'Aktivitas Terakhir', 'Penjualan, kulak, dan mutasi terbaru'),
            _seksiAktivitas(context, db, fmt),
          ],
        ),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Error: $e')),
      ),
    );
  }

  Widget _judulSeksi(IconData icon, Color color, String judul, String sub) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(9)), child: Icon(icon, color: color, size: 17)),
        const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judul, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, fontFamily: 'Poppins')),
          Text(sub, style: const TextStyle(fontSize: 9, color: Colors.grey, fontFamily: 'Poppins')),
        ])),
        const Icon(Icons.sensors_rounded, size: 14, color: Colors.green),
        const SizedBox(width: 3),
        const Text('LIVE', style: TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: Colors.green)),
      ]),
    );
  }

  Widget _barisInfo(IconData icon, Color color, String judul, String sub, String kanan, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: color.withOpacity(0.13), shape: BoxShape.circle), child: Icon(icon, color: color, size: 15)),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(judul, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, fontFamily: 'Poppins'), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(sub, style: const TextStyle(fontSize: 9, color: Colors.grey, fontFamily: 'Poppins'), maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          Text(kanan, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: color, fontFamily: 'Poppins')),
        ]),
      ),
    );
  }

  Color _warnaStatus(String status) {
    switch (status.toLowerCase()) {
      case 'paid':
      case 'lunas':
        return Colors.green;
      case 'partial':
        return Colors.orange;
      case 'void':
        return Colors.grey;
      default:
        return Colors.red;
    }
  }

  Widget _seksiJatuhTempo(BuildContext context, LocalDatabase db, NumberFormat fmt) {
    final sekarang = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day); // lewat = sebelum hari ini, jatuh tempo hari ini belum lewat
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(children: [
        StreamBuilder<List<ReceivableData>>(
          stream: (db.select(db.receivables)..where((t) => t.remainingAmount.isBiggerThanValue(0))).watch(),
          builder: (_, s) {
            final lewat = (s.data ?? []).where((e) => e.dueDate != null && e.dueDate!.isBefore(sekarang)).toList();
            final total = lewat.fold<double>(0, (a, e) => a + e.remainingAmount);
            return _barisInfo(Icons.credit_score_rounded, Colors.red, 'Piutang Customer Lewat Jatuh Tempo', '${lewat.length} faktur, tagih yang paling lama dulu', fmt.format(total),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReceivablesDashboardPage())));
          },
        ),
        const Divider(height: 1),
        StreamBuilder<List<PayableData>>(
          stream: db.payablesDao.watchActivePayables(),
          builder: (_, s) {
            final lewat = (s.data ?? []).where((e) => e.dueDate != null && e.dueDate!.isBefore(sekarang)).toList();
            final total = lewat.fold<double>(0, (a, e) => a + e.remainingAmount);
            return _barisInfo(Icons.request_quote_rounded, Colors.deepOrange, 'Hutang Supplier Lewat Jatuh Tempo', '${lewat.length} faktur, jangan sampai telat bayar', fmt.format(total),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PayablesDashboardPage())));
          },
        ),
      ]),
    );
  }

  Widget _seksiStokNipis(LocalDatabase db) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: StreamBuilder<List<ProductData>>(
        stream: db.productDao.watchActiveProducts(),
        builder: (_, s) {
          final nipis = (s.data ?? []).where((e) => e.stock <= e.minStock).toList()
            ..sort((a, b) => a.stock.compareTo(b.stock));
          if (nipis.isEmpty) {
            return _barisInfo(Icons.verified_rounded, Colors.green, 'Stok Aman', 'Tidak ada barang di bawah min stock', 'OK');
          }
          return Column(children: [
            for (final e in nipis.take(5))
              _barisInfo(e.stock <= 0 ? Icons.remove_shopping_cart_rounded : Icons.inventory_2_rounded,
                  e.stock <= 0 ? Colors.red : Colors.orange, e.name,
                  'Min ${e.minStock} ${e.unit}',
                  '${e.stock} ${e.unit}'),
            if (nipis.length > 5)
              Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('+ ${nipis.length - 5} barang nipis lainnya', style: const TextStyle(fontSize: 9, color: Colors.grey))),
          ]);
        },
      ),
    );
  }

  Widget _seksiAktivitas(BuildContext context, LocalDatabase db, NumberFormat fmt) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        StreamBuilder<List<TransactionData>>(
          stream: (db.select(db.transactions)..orderBy([(t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc)])..limit(3)).watch(),
          builder: (_, s) {
            final list = s.data ?? [];
            if (list.isEmpty) return _barisInfo(Icons.point_of_sale_rounded, Colors.blue, 'Belum ada penjualan', 'Input dari Shortcut 1', '-');
            return Column(children: [
              for (final e in list)
                _barisInfo(Icons.point_of_sale_rounded, _warnaStatus(e.status), 'Jual ${e.invoiceNo}',
                    '${sistemBayar(e.grandTotal, e.payAmount)} • sisa ${fmt.format(e.remainingDebt)}', fmt.format(e.grandTotal),
                    onTap: () => _tapFakturCustomer(context, db, e)),
            ]);
          },
        ),
        const Divider(height: 1),
        StreamBuilder<List<PurchaseData>>(
          stream: (db.select(db.purchases)..orderBy([(t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc)])..limit(3)).watch(),
          builder: (_, s) {
            final list = s.data ?? [];
            if (list.isEmpty) return _barisInfo(Icons.shopping_cart_rounded, Colors.indigo, 'Belum ada kulak', 'Input dari Shortcut 1', '-');
            return Column(children: [
              for (final e in list)
                _barisInfo(Icons.shopping_cart_rounded, _warnaStatus(e.status), 'Kulak ${e.invoiceNo}',
                    '${sistemBayar(e.totalAmount, e.paidAmount)} • sisa hutang ${fmt.format(e.debtAmount)}', fmt.format(e.totalAmount),
                    onTap: () => _tapFakturSupplier(context, db, e)),
            ]);
          },
        ),
        const Divider(height: 1),
        StreamBuilder<List<StockMutationData>>(
          stream: (db.select(db.stockMutations)..orderBy([(t) => OrderingTerm(expression: t.date, mode: OrderingMode.desc)])..limit(3)).watch(),
          builder: (_, s) {
            final list = s.data ?? [];
            if (list.isEmpty) return _barisInfo(Icons.swap_horiz_rounded, Colors.teal, 'Belum ada mutasi stok', 'Input dari Shortcut 3', '-');
            return Column(children: [
              for (final e in list)
                _barisInfo(e.quantity > 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                    e.quantity > 0 ? Colors.green : Colors.red, 'Mutasi ${e.type}',
                    'Stok ${e.stockBefore} -> ${e.stockAfter}${e.referenceNo != null ? ' • ${e.referenceNo}' : ''}',
                    '${e.quantity > 0 ? '+' : ''}${e.quantity}'),
            ]);
          },
        ),
      ]),
    );
  }

  // [BAYAR-KALENDER] Tap faktur COD/TITIP: LOG PEMBAYARAN + bayar sisa.
  Future<void> _tapFakturCustomer(
      BuildContext context, LocalDatabase db, TransactionData tx) async {
    final r = await (db.select(db.receivables)
          ..where((t) => t.transactionId.equals(tx.id)))
        .getSingleOrNull();
    if (!context.mounted) return;
    showSheetBayarKalender(
      context,
      judul: 'Faktur Customer',
      nama: r?.customerName ?? 'Umum',
      invoice: tx.invoiceNo,
      sisa: r?.remainingAmount ?? tx.remainingDebt,
      sistem: sistemBayar(tx.grandTotal, tx.payAmount),
      total: tx.grandTotal,
      dibayar: r?.paidAmount ?? tx.payAmount,
      muatLog: () => muatLogFakturCustomer(db, tx),
      tanggalAwal: DateTime.now(),
      onSelesai: (nominal, metode, tanggal) async {
        if (r == null) throw Exception('Tidak ada piutang faktur ini');
        await db.receivablesDao.bayarAngsuranPiutang(
          receivableId: r.id,
          nominalBayar: nominal,
          paymentMethod: metode,
          userId: 'owner-01',
          paymentDate: tanggal,
        );
      },
    );
  }

  Future<void> _tapFakturSupplier(
      BuildContext context, LocalDatabase db, PurchaseData pur) async {
    final p = await (db.select(db.payables)
          ..where((t) => t.purchaseId.equals(pur.id)))
        .getSingleOrNull();
    if (!context.mounted) return;
    showSheetBayarKalender(
      context,
      judul: 'Faktur Supplier',
      nama: p?.supplierName ?? pur.supplierId,
      invoice: pur.invoiceNo,
      sisa: p?.remainingAmount ?? pur.debtAmount,
      sistem: sistemBayar(pur.totalAmount, pur.paidAmount),
      total: pur.totalAmount,
      dibayar: p?.paidAmount ?? pur.paidAmount,
      muatLog: () => muatLogFakturSupplier(db, pur),
      tanggalAwal: DateTime.now(),
      onSelesai: (nominal, metode, tanggal) async {
        if (p == null) throw Exception('Tidak ada hutang faktur ini');
        await db.payablesDao.bayarAngsuranHutang(
          payableId: p.id,
          nominalBayar: nominal,
          paymentMethod: metode,
          paymentDate: tanggal,
        );
      },
    );
  }

  Widget _card(BuildContext ctx, String t, String v, String sub, IconData i, Color c, VoidCallback? onTap) {
    return GlassCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: c.withOpacity(0.15), shape: BoxShape.circle),
            child: Icon(i, color: c, size: 20),
          ),
          const Spacer(),
          Text(t, style: const TextStyle(fontSize: 11, fontFamily: 'Poppins')),
          const SizedBox(height: 4),
          Text(v, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, fontFamily: 'Poppins'), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(sub, style: const TextStyle(fontSize: 9, fontFamily: 'Poppins', color: Colors.grey), maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}