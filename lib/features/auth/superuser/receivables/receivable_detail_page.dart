import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

// [PIUTANG] Detail piutang customer: info, terima bayaran, riwayat.
// Menyamai detail hutang supplier. Bayar tunai penuh = lunas.
class ReceivableDetailPage extends ConsumerWidget {
  final ReceivableData receivable;
  final String customerName;
  const ReceivableDetailPage(
      {super.key, required this.receivable, required this.customerName});

  int get _telat => receivable.dueDate == null
      ? -999
      : DateTime.now().difference(receivable.dueDate!).inDays;

  String get _badge {
    if (receivable.remainingAmount <= 0) return 'Lunas';
    if (_telat <= 0) return 'Belum Jatuh Tempo';
    return 'Telat $_telat hari';
  }

  Color get _warna {
    if (receivable.remainingAmount <= 0) return Colors.blueGrey;
    if (_telat <= 0) return const Color(0xFF00A65A);
    if (_telat <= 30) return Colors.amber.shade800;
    if (_telat <= 45) return Colors.orange;
    if (_telat <= 60) return Colors.deepOrange;
    if (_telat <= 90) return Colors.red.shade400;
    return Colors.red;
  }

  Future<void> _bayar(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Terima Bayaran — $customerName'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
              alignment: Alignment.centerLeft,
              child: Text('Sisa ${formatRupiah(receivable.remainingAmount)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey))),
          const SizedBox(height: 8),
          TextField(
            controller: ctrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [RupiahInputFormatter()],
            decoration: const InputDecoration(
                labelText: 'Nominal Tunai', prefixText: 'Rp '),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true) return;
    final nominal = parseRupiah(ctrl.text);
    if (nominal <= 0) return;
    await ref.read(localDatabaseProvider).receivablesDao.bayarAngsuranPiutang(
          receivableId: receivable.id,
          nominalBayar: nominal,
          paymentMethod: 'CASH',
          userId: 'owner-01',
        );
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
          title: const Text('Detail Piutang'),
          backgroundColor: Colors.orange.shade700),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(customerName,
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold))),
                    Chip(
                        label: Text(_badge,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11)),
                        backgroundColor: _warna),
                  ]),
                  const Divider(),
                  _kv('Invoice', receivable.invoiceNo ?? receivable.id),
                  _kv('Total', formatRupiah(receivable.totalAmount)),
                  _kv('Sudah dibayar', formatRupiah(receivable.paidAmount)),
                  _kv('Sisa piutang', formatRupiah(receivable.remainingAmount),
                      merah: true),
                  _kv('Jatuh tempo',
                      receivable.dueDate?.toString().substring(0, 10) ?? '-'),
                ]),
          ),
        ),
        const SizedBox(height: 10),
        if (receivable.remainingAmount > 0)
          SizedBox(
            height: 52,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00A65A)),
              onPressed: () => _bayar(context, ref),
              child: const Text('TERIMA BAYARAN TUNAI',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          )
        else
          const Card(
              child: ListTile(
                  leading: Icon(Icons.check_circle, color: Colors.green),
                  title: Text('Lunas'))),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Riwayat Pembayaran',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  FutureBuilder(
                    future:
                        db.receivablesDao.getPaymentHistory(receivable.id),
                    builder: (ctx, snap) {
                      final list = snap.data ?? const [];
                      if (list.isEmpty) {
                        return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text('Belum ada pembayaran.'));
                      }
                      return Column(children: [
                        for (final p in list)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${p.paymentDate.toString().substring(0, 10)} • ${p.notes ?? p.paymentMethod ?? '-'}',
                                style: const TextStyle(fontSize: 12)),
                            trailing: Text(formatRupiah(p.amount),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                          ),
                      ]);
                    },
                  ),
                ]),
          ),
        ),
      ]),
    );
  }

  Widget _kv(String k, String v, {bool merah = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k),
          Text(v,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: merah ? Colors.red : null)),
        ]),
      );
}
