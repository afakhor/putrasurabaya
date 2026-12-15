import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class AgingChart extends StatelessWidget {
  final Map<String, dynamic> summary;
  const AgingChart({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final fmt = NumberFormat.compactCurrency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
    final aging = summary['aging'] as Map<String,double>? ?? const {};
    final belumJt = aging['belum_jt'] ?? 0;
    final t30 = aging['telat_30'] ?? 0;
    final t45 = aging['telat_45'] ?? 0;
    final t60 = aging['telat_60'] ?? 0;
    final t90 = aging['telat_90'] ?? 0;
    final t90plus = aging['telat_90plus'] ?? 0;
    final jumlah = belumJt+t30+t45+t60+t90+t90plus;
    final total = jumlah==0 ? 1 : jumlah;

    Widget bar(String label, double val, Color c){
      final pct = val/total;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(label, style: const TextStyle(fontSize: 11)), Text(fmt.format(val), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold))]),
        const SizedBox(height: 4),
        LinearProgressIndicator(value: pct, color: c, minHeight: 8, borderRadius: BorderRadius.circular(4)),
        const SizedBox(height: 8),
      ]);
    }

    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Aging Hutang (Keterlambatan)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        bar('Belum Jatuh Tempo', belumJt, Colors.green),
        bar('Telat ≤30 Hari', t30, Colors.amber.shade800),
        bar('31-45 Hari', t45, Colors.orange),
        bar('46-60 Hari', t60, Colors.deepOrange),
        bar('61-90 Hari', t90, Colors.red.shade400),
        bar('>90 Hari', t90plus, Colors.red),
      ])),
    );
  }
}