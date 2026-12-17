import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import '../widgets/filter_cari_tanggal.dart';
import 'receivable_detail_page.dart';
import 'receivables_dashboard_page.dart';

// [PIUTANG] Daftar piutang: cari auto-complete, filter status dan
// tanggal/range jatuh tempo, tap masuk detail untuk terima bayaran.
class ReceivablesListPage extends ConsumerStatefulWidget {
  const ReceivablesListPage({super.key});
  @override
  ConsumerState<ReceivablesListPage> createState() =>
      _ReceivablesListPageState();
}

class _ReceivablesListPageState extends ConsumerState<ReceivablesListPage> {
  String _filter = 'Semua';
  String _cari = '';
  DateTimeRange? _rentang;

  int _telat(ReceivableData r) => r.dueDate == null
      ? -999
      : DateTime.now().difference(r.dueDate!).inDays;

  @override
  Widget build(BuildContext context) {
    final listAsync = ref.watch(activeReceivablesStreamProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daftar Piutang Customer'),
        backgroundColor: Colors.orange.shade700,
      ),
      body: listAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error $err')),
        data: (semua) {
          final saran = <String>{
            for (final e in semua) ...[
              e.customer?.name ?? e.receivable.customerName ?? 'Umum',
              e.receivable.invoiceNo ?? e.receivable.id,
            ],
          }.toList()
            ..sort();
          var list = semua.where((e) {
            final r = e.receivable;
            final nama =
                (e.customer?.name ?? r.customerName ?? 'Umum').toLowerCase();
            if (_cari.isNotEmpty &&
                !nama.contains(_cari) &&
                !(r.invoiceNo ?? r.id).toLowerCase().contains(_cari)) {
              return false;
            }
            if (!dalamRentang(r.dueDate, _rentang)) return false;
            if (_filter == 'Belum JT') {
              return r.remainingAmount > 0 && _telat(r) <= 0;
            }
            if (_filter == 'Telat') {
              return r.remainingAmount > 0 && _telat(r) > 0;
            }
            if (_filter == 'Lunas') return r.remainingAmount <= 0;
            return true;
          }).toList();
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: FilterCariTanggal(
                saran: saran,
                hint: 'Cari nama customer / invoice...',
                rentang: _rentang,
                onCari: (v) => setState(() => _cari = v.toLowerCase()),
                onRentang: (r) => setState(() => _rentang = r),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Wrap(spacing: 6, children: [
                for (final f in const ['Semua', 'Belum JT', 'Telat', 'Lunas'])
                  ChoiceChip(
                    label: Text(f),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('Tidak ada piutang.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final e = list[i];
                        final r = e.receivable;
                        final nama =
                            e.customer?.name ?? r.customerName ?? 'Umum';
                        final telat = _telat(r);
                        final lunas = r.remainingAmount <= 0;
                        final warna = lunas
                            ? Colors.blueGrey
                            : telat <= 0
                                ? const Color(0xFF00A65A)
                                : telat <= 30
                                    ? Colors.amber.shade800
                                    : telat <= 60
                                        ? Colors.orange
                                        : Colors.red;
                        return Card(
                          child: ListTile(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ReceivableDetailPage(
                                    receivable: r, customerName: nama),
                              ),
                            ),
                            leading: CircleAvatar(
                              backgroundColor: warna,
                              child: Text(
                                  lunas ? '✓' : '${telat > 0 ? telat : 0}d',
                                  style: const TextStyle(
                                      fontSize: 10,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold)),
                            ),
                            title: Text(nama,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                                '${r.invoiceNo ?? r.id} • JT ${r.dueDate?.toString().substring(0, 10) ?? '-'}'
                                '${lunas ? ' • Lunas' : telat > 0 ? ' • Telat $telat hari' : ' • Belum JT'}',
                                style: const TextStyle(fontSize: 11)),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(formatRupiah(r.remainingAmount),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Colors.red)),
                                Text('Total ${formatRupiah(r.totalAmount)}',
                                    style: const TextStyle(fontSize: 10)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}
