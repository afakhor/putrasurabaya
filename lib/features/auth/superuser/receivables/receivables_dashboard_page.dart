import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'receivables_input_page.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

// Provider tanpa type spesifik biar gak error ReceivableWithCustomer
final activeReceivablesStreamProvider = StreamProvider((ref) {
  final db = ref.watch(localDatabaseProvider);
  return db.receivablesDao.watchActiveReceivables();
});

class ReceivablesDashboardPage extends ConsumerWidget {
  const ReceivablesDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receivablesAsync = ref.watch(activeReceivablesStreamProvider);
    final db = ref.watch(localDatabaseProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Piutang - Bos Anti Pusing'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: ()=> db.receivablesDao.refreshUmurNgendapAll())],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: ()=> Navigator.push(context, MaterialPageRoute(builder: (_)=> const ReceivablesInputPage())), 
        label: const Text('Input Piutang'), 
        icon: const Icon(Icons.add)
      ),
      body: FutureBuilder<Map<String,double>>(
        future: db.receivablesDao.getAgingBucket(),
        builder: (ctx, snap) {
          final aging = snap.data ?? {'belum_jt':0.0,'telat_30':0.0,'telat_45':0.0,'telat_60':0.0,'telat_90':0.0,'telat_90plus':0.0};
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              FutureBuilder<double>(
                future: db.receivablesDao.getTotalActiveReceivableAmount(),
                builder: (_, s) => Card(color: Colors.red.shade50, child: ListTile(title: const Text('TOTAL UANG NYANGKUT', style: TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(formatRupiah(s.data??0), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.red)))),
              ),
              const SizedBox(height: 12),
              const Text('Aging Piutang (hari telat dari jatuh tempo)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              const SizedBox(height: 8),
              Row(children: [_agingCard('Belum Jatuh Tempo', aging['belum_jt'] ?? 0, Colors.green), const SizedBox(width: 8), _agingCard('Telat ≤30 Hari', aging['telat_30'] ?? 0, Colors.amber.shade800)]),
              const SizedBox(height: 8),
              Row(children: [_agingCard('31-45 Hari', aging['telat_45'] ?? 0, Colors.orange), const SizedBox(width: 8), _agingCard('46-60 Hari', aging['telat_60'] ?? 0, Colors.deepOrange)]),
              const SizedBox(height: 8),
              Row(children: [_agingCard('61-90 Hari', aging['telat_90'] ?? 0, Colors.red.shade400), const SizedBox(width: 8), _agingCard('>90 MERAH', aging['telat_90plus'] ?? 0, Colors.red)]),
              const Divider(height: 24),
              const Text('Semua Piutang Aktif', style: TextStyle(fontWeight: FontWeight.bold)),
              receivablesAsync.when(
                data: (list) {
                  final dataList = list as List<dynamic>;
                  return Column(
                    children: dataList.map<Widget>((e) {
                      final r = e.receivable as ReceivableData;
                      final cust = e.customer as CustomerData?;
                      return Card(child: ListTile(
                        title: Text('${r.invoiceNo} - ${cust?.name?? r.customerName}'),
                        subtitle: Text('Umur: ${r.umurNgendap} hari | ${r.kenapaNgendap}'),
                        trailing: Text(formatRupiah(r.remainingAmount), style: const TextStyle(fontWeight: FontWeight.bold)),
                      ));
                    }).toList(),
                  );
                },
                loading: ()=> const CircularProgressIndicator(),
                error: (e,s)=> Text('Error $e'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _agingCard(String title, double amount, Color color) {
    return Expanded(child: Card(color: color.withOpacity(0.1), child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.bold)), const SizedBox(height: 4), Text(formatRupiah(amount), style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color))]))));
  }
}