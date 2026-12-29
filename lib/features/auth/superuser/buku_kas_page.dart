import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

class _BarisKas {
  final DateTime tanggal;
  final String judul;
  final double masuk;
  final double keluar;
  const _BarisKas(this.tanggal, this.judul, this.masuk, this.keluar);
}

class BukuKasPage extends ConsumerStatefulWidget {
  const BukuKasPage({super.key});

  @override
  ConsumerState<BukuKasPage> createState() => _BukuKasPageState();
}

class _BukuKasPageState extends ConsumerState<BukuKasPage> {
  DateTime _hari = DateTime.now();

  bool _samaHari(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<List<_BarisKas>> _muat(LocalDatabase db) async {
    final baris = <_BarisKas>[];
    final trx = await db.select(db.transactions).get();
    for (final t in trx) {
      if (t.payAmount > 0) {
        baris.add(_BarisKas(
            t.date, 'Penjualan ${t.invoiceNo}', t.payAmount, 0));
      }
    }
    final pur = await db.select(db.purchases).get();
    for (final p in pur) {
      if (p.paidAmount > 0) {
        baris.add(_BarisKas(
            p.date, 'Kulak ${p.invoiceNo}', 0, p.paidAmount));
      }
    }
    final bayar = await db.select(db.debtPayments).get();
    for (final b in bayar) {
      final catatan = (b.notes ?? '').toLowerCase();
      if (catatan.contains('dp') || catatan.contains('uang muka')) {
        continue;
      }
      if (b.type == 'receivable') {
        baris.add(_BarisKas(
            b.paymentDate, 'Terima piutang ${b.notes ?? ''}', b.amount, 0));
      } else if (b.type == 'payable') {
        baris.add(_BarisKas(
            b.paymentDate, 'Bayar hutang ${b.notes ?? ''}', 0, b.amount));
      }
    }
    final biaya = await db.select(db.expenses).get();
    for (final e in biaya) {
      baris.add(_BarisKas(e.date, e.title, 0, e.amount));
    }
    final manual = await db.select(db.bukuKasManuals).get();
    for (final m in manual) {
      baris.add(_BarisKas(m.tanggal, m.judul,
          m.arah == 'masuk' ? m.nominal : 0,
          m.arah == 'keluar' ? m.nominal : 0));
    }
    baris.sort((a, b) => a.tanggal.compareTo(b.tanggal));
    return baris;
  }

  Future<void> _tambahManual() async {
    final judulCtrl = TextEditingController();
    final nominalCtrl = TextEditingController();
    var arah = 'keluar';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDlg) => AlertDialog(
          title: const Text('Kas Manual'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'masuk', label: Text('Masuk')),
                ButtonSegment(value: 'keluar', label: Text('Keluar')),
              ],
              selected: {arah},
              onSelectionChanged: (s) => setDlg(() => arah = s.first),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: judulCtrl,
              decoration: const InputDecoration(labelText: 'Keterangan'),
            ),
            TextField(
              controller: nominalCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [RupiahInputFormatter()],
              decoration: const InputDecoration(
                  labelText: 'Nominal', prefixText: 'Rp '),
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
      ),
    );
    if (ok != true) return;
    final nominal = parseRupiah(nominalCtrl.text);
    if (nominal <= 0 || judulCtrl.text.trim().isEmpty) return;
    final db = ref.read(localDatabaseProvider);
    await db.into(db.bukuKasManuals).insert(
          BukuKasManualsCompanion.insert(
            id: 'KAS-${DateTime.now().microsecondsSinceEpoch}',
            tanggal: _hari,
            arah: arah,
            judul: judulCtrl.text.trim(),
            nominal: nominal,
          ),
        );
    await db.auditLogDao.catat(userId: 'owner-01', aksi: 'KAS_MANUAL', judul: 'Kas manual $arah $nominal', deskripsi: judulCtrl.text.trim(), fraud: true, nilai: nominal);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Buku Kas Harian')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _tambahManual,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Kas Manual'),
      ),
      body: FutureBuilder<List<_BarisKas>>(
        future: _muat(db),
        builder: (ctx, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final semua = snap.data!;
          final awalHari = DateTime(_hari.year, _hari.month, _hari.day);
          var saldoAwal = 0.0;
          final hariIni = <_BarisKas>[];
          for (final b in semua) {
            if (b.tanggal.isBefore(awalHari)) {
              saldoAwal += b.masuk - b.keluar;
            } else if (_samaHari(b.tanggal, _hari)) {
              hariIni.add(b);
            }
          }
          final masuk = hariIni.fold<double>(0, (a, b) => a + b.masuk);
          final keluar = hariIni.fold<double>(0, (a, b) => a + b.keluar);
          final saldoAkhir = saldoAwal + masuk - keluar;
          Widget kv(String k, double v, {bool tebal = false}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(k,
                          style: TextStyle(
                              fontWeight:
                                  tebal ? FontWeight.bold : null)),
                      Text(formatRupiah(v),
                          style: TextStyle(
                              fontWeight:
                                  tebal ? FontWeight.bold : null)),
                    ]),
              );
          return ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              IconButton(
                onPressed: () => setState(
                    () => _hari = _hari.subtract(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final t = await showDatePicker(
                      context: context,
                      initialDate: _hari,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (t != null) setState(() => _hari = t);
                  },
                  icon: const Icon(Icons.calendar_month_rounded),
                  label: Text(_hari.toString().substring(0, 10)),
                ),
              ),
              IconButton(
                onPressed: () => setState(
                    () => _hari = _hari.add(const Duration(days: 1))),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ]),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(children: [
                  kv('Saldo awal', saldoAwal),
                  kv('Masuk', masuk),
                  kv('Keluar', keluar),
                  const Divider(),
                  kv('Saldo akhir', saldoAkhir, tebal: true),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            if (hariIni.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('Tidak ada kas hari ini.')),
              ),
            for (final b in hariIni)
              Card(
                child: ListTile(
                  leading: Icon(
                    b.masuk > 0
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    color: b.masuk > 0 ? Colors.green : Colors.red,
                  ),
                  title: Text(b.judul,
                      style: const TextStyle(fontSize: 13)),
                  trailing: Text(
                    formatRupiah(b.masuk > 0 ? b.masuk : b.keluar),
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: b.masuk > 0 ? Colors.green : Colors.red),
                  ),
                ),
              ),
            const SizedBox(height: 80),
          ]);
        },
      ),
    );
  }
}
