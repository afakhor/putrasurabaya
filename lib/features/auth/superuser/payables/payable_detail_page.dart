import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/daos/payables_dao.dart';
import '../widgets/sheet_bayar_kalender.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';
import '../widgets/termin_section.dart';

class PayableDetailPage extends ConsumerStatefulWidget {
  final PayableData payable;
  const PayableDetailPage({super.key, required this.payable});

  @override
  ConsumerState<PayableDetailPage> createState() => _PayableDetailPageState();
}

class _PayableDetailPageState extends ConsumerState<PayableDetailPage> {
  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    final fmt = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 2);
    final invNo = widget.payable.purchaseId ?? widget.payable.id;

    return Scaffold(
      appBar: AppBar(title: Text('Detail $invNo', style: const TextStyle(fontSize: 14))),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Invoice: ${widget.payable.purchaseId}', style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('Supplier: ${widget.payable.supplierName ?? "-"}'),
                Text('Jatuh Tempo: ${widget.payable.dueDate != null ? DateFormat('dd MMM yyyy').format(widget.payable.dueDate!) : "-"}'),
                Text('Status: ${widget.payable.payableStatus.name} | Overdue: ${widget.payable.daysOverdue} hari'),
                const Divider(),
                Text('Total: ${fmt.format(widget.payable.totalAmount)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                Text('Sisa: ${fmt.format(widget.payable.remainingAmount)}', style: TextStyle(fontWeight: FontWeight.bold, color: widget.payable.remainingAmount > 0 ? Colors.red : Colors.green)),
                Text('Bayar: ${fmt.format(widget.payable.paidAmount)}'),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          const Text('Mutasi Stok Terkait (1 Faktur = 1 Mutasi)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          const SizedBox(height: 6),
          FutureBuilder<List<StockMutationData>>(
            future: () async {
              final id = widget.payable.id;
              final purchaseId = widget.payable.purchaseId ?? '';
              final allMutasi = await db.select(db.stockMutations).get();
              return allMutasi.where((m) => m.referenceNo == purchaseId || m.referenceId == purchaseId || m.referenceNo == id || m.referenceId == id).toList();
            }(),
            builder: (c, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final list = snap.data!;
              if (list.isEmpty) {
                return const Card(color: Color(0xFFFFEBEE), child: ListTile(leading: Icon(Icons.warning, color: Colors.red), title: Text('⚠️ HUTANG FIKTIF - tidak ada mutasi!', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12))));
              }
              return Column(children: list.map((m) => Card(margin: const EdgeInsets.only(bottom: 4), child: ListTile(dense: true, title: Text('${m.type} ${m.productId} qty ${m.quantity}', style: const TextStyle(fontSize: 12)), subtitle: Text('Before ${m.stockBefore} -> After ${m.stockAfter} Ref ${m.referenceNo} Date ${m.date}', style: const TextStyle(fontSize: 10))))).toList());
            },
          ),
          const SizedBox(height: 16),
          const Text('LOG PEMBAYARAN', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          FutureBuilder<List<BarisLogBayar>>(future: muatLogHutang(db, widget.payable), builder: (c, snap) {
            if (!snap.hasData || snap.data!.isEmpty) return const Text('Belum ada pembayaran', style: TextStyle(fontSize: 11));
            final hist = snap.data!;
            return Column(children: hist.map((h) => ListTile(dense: true, leading: const Icon(Icons.payment, size: 16), title: Text('${fmt.format(h.nominal)} - ${h.keterangan} - ${h.jenis}', style: const TextStyle(fontSize: 12)), subtitle: Text(DateFormat('dd MMM yyyy').format(h.tanggal), style: const TextStyle(fontSize: 10)))).toList());
          }),
          const SizedBox(height: 24),
          if (widget.payable.remainingAmount > 0) SizedBox(width: double.infinity, child: ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: Colors.green.shade700), icon: const Icon(Icons.payment, color: Colors.white), label: const Text('Bayar Hutang Ini', style: TextStyle(color: Colors.white)), onPressed: () => _bayarDialog(invNo))),
          const SizedBox(height: 16),
          TerminMacetSection(
            refId: widget.payable.id,
            tipe: 'payable',
            sisa: widget.payable.remainingAmount,
            dibayar: widget.payable.paidAmount,
            macet: widget.payable.status == 'macet',
            onMacet: (m) => db.payablesDao.tandaiMacet(widget.payable.id, m),
          ),
          const SizedBox(height: 100),
        ],
      ),
    );
  }

  Future<void> _bayarDialog(String invNo) async {
    // [BAYAR-KALENDER] Sheet sama: tanggal + metode + Selesai.
    final ok = await showSheetBayarKalender(
      context,
      judul: 'Bayar Hutang',
      nama: widget.payable.supplierName ?? '-',
      invoice: invNo,
      sisa: widget.payable.remainingAmount,
      sistem: 'TITIP',
      total: widget.payable.totalAmount,
      dibayar: widget.payable.paidAmount,
      muatLog: () =>
          muatLogHutang(ref.read(localDatabaseProvider), widget.payable),
      tanggalAwal: DateTime.now(),
      onSelesai: (nominal, metode, tanggal) =>
          ref.read(localDatabaseProvider).onPayablePaid(
                invoiceNo: invNo,
                amount: nominal,
                userId: 'owner-01',
                paymentMethod: metode,
                paymentDate: tanggal,
              ),
    );
    if (ok && mounted) setState(() {});
  }
}
