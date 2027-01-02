import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/akuntansi_sekawan.dart';

/// [GRAFT-SEKAWAN] Akuntansi jurnal-neraca, peringatan, aturan validasi.
class AkuntansiPage extends ConsumerWidget {
  const AkuntansiPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    final dao = db.reportDao;
    final fmt =
        NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
    String rp(double v) => fmt.format(v);
    return Scaffold(
      appBar: AppBar(title: const Text('Akuntansi')),
      body: FutureBuilder(
        future: Future.wait([
          dao.getNeraca(),
          dao.getJurnal(),
          dao.getPeringatan(),
        ]),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data!;
          final neracaMap = d[0] as Map<String, double>;
          final jurnal = d[1] as List<BarisJurnal>;
          final besar = bukuBesar(jurnal);
          final peringatan = d[2] as List<String>;
          return ListView(padding: const EdgeInsets.all(12), children: [
            const Text('Neraca',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ListTile(
                title: const Text('Aset'),
                subtitle: Text(
                    'kas ${rp(neracaMap['kas']!)} + piutang ${rp(neracaMap['piutang']!)} + persediaan ${rp(neracaMap['persediaan']!)} = ${rp(neracaMap['aset']!)}')),
            ListTile(
                title: const Text('Kewajiban + Modal/Laba'),
                subtitle: Text(
                    'hutang ${rp(neracaMap['hutang']!)} + modal/laba ${rp(neracaMap['modalLaba']!)} = ${rp(neracaMap['aset']!)}')),
            const Divider(),
            const Text('Buku Besar',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            for (final e in besar.entries)
              ListTile(
                  title: Text(e.key),
                  trailing: Text(e.value >= 0
                      ? 'Debit ${rp(e.value)}'
                      : 'Kredit ${rp(-e.value)}')),
            const Divider(),
            const Text('Peringatan Otomatis',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (peringatan.isEmpty) const ListTile(title: Text('Aman')),
            for (final w in peringatan) ListTile(title: Text(w)),
            const Divider(),
            const Text('Aturan Validasi',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            for (final a in aturanValidasiSekawan) ListTile(title: Text(a)),
            const Divider(),
            const Text('Jurnal Terakhir',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            for (final b in jurnal.take(20))
              ListTile(
                title: Text('${b.akun} • ${b.keterangan}'),
                trailing: Text(b.debit > 0
                    ? 'Debit ${rp(b.debit)}'
                    : 'Kredit ${rp(b.kredit)}'),
              ),
          ]);
        },
      ),
    );
  }
}
