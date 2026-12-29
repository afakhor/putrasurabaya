import 'package:flutter/material.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import 'cermin_arus.dart';

class TerminMacetSection extends ConsumerStatefulWidget {
  final String refId;
  final String tipe;
  final double sisa;
  final double dibayar;
  final bool macet;
  final Future<void> Function(bool macet) onMacet;
  const TerminMacetSection({
    super.key,
    required this.refId,
    required this.tipe,
    required this.sisa,
    required this.dibayar,
    required this.macet,
    required this.onMacet,
  });

  @override
  ConsumerState<TerminMacetSection> createState() =>
      _TerminMacetSectionState();
}

class _TerminMacetSectionState extends ConsumerState<TerminMacetSection> {
  Future<List<TerminJadwalData>> _muat(LocalDatabase db) {
    return (db.select(db.terminJadwals)
          ..where((t) =>
              t.refId.equals(widget.refId) & t.tipe.equals(widget.tipe))
          ..orderBy([(t) => OrderingTerm.asc(t.urutan)]))
        .get();
  }

  Future<void> _buatJadwal() async {
    final ctrl = TextEditingController(text: '3');
    final jumlah = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Jadwal Termin'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Jumlah termin'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Batal')),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(c, int.tryParse(ctrl.text) ?? 0),
            child: const Text('Buat'),
          ),
        ],
      ),
    );
    if (jumlah == null || jumlah < 1 || jumlah > 36) return;
    final db = ref.read(localDatabaseProvider);
    final sekarang = DateTime.now();
    final per = widget.sisa / jumlah;
    await db.transaction(() async {
      await (db.delete(db.terminJadwals)
            ..where((t) =>
                t.refId.equals(widget.refId) & t.tipe.equals(widget.tipe)))
          .go();
      for (var i = 0; i < jumlah; i++) {
        final nominal =
            i == jumlah - 1 ? widget.sisa - per * (jumlah - 1) : per;
        await db.into(db.terminJadwals).insert(
              TerminJadwalsCompanion.insert(
                id: 'TRM-${widget.refId}-$i',
                refId: widget.refId,
                tipe: widget.tipe,
                urutan: i + 1,
                tanggal: DateTime(
                    sekarang.year, sekarang.month + i + 1, sekarang.day),
                nominal: nominal,
              ),
            );
      }
    });
    await db.auditLogDao.catat(userId: 'owner-01', aksi: 'TERMIN', judul: 'Jadwal termin $jumlah x', deskripsi: '${widget.tipe} ${widget.refId} sisa ${widget.sisa}', referensi: widget.refId, fraud: true, nilai: widget.sisa);
    if (mounted) setState(() {});
  }

  Future<void> _konfirmasiMacet() async {
    final tujuan = !widget.macet;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tujuan ? 'Tandai Macet?' : 'Batalkan Macet?'),
        content: Text(tujuan
            ? 'Keluar dari total aktif dan aging. Riwayat tetap tersimpan.'
            : 'Kembali masuk total aktif dan aging.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Ya')),
        ],
      ),
    );
    if (ok == true) {
      await widget.onMacet(tujuan);
      if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(
              child: Text('Jadwal Termin',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (widget.sisa > 0)
              TextButton(
                  onPressed: _buatJadwal, child: const Text('Buat Jadwal')),
          ]),
          FutureBuilder<List<TerminJadwalData>>(
            future: _muat(db),
            builder: (ctx, snap) {
              final list = snap.data ?? const <TerminJadwalData>[];
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6),
                  child: Text('Belum ada jadwal termin.'),
                );
              }
              var kumulatif = 0.0;
              return Column(children: [
                for (final t in list)
                  Builder(builder: (_) {
                    kumulatif += t.nominal;
                    final lunasTermin = widget.dibayar >= kumulatif - 0.01;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('${t.urutan}',
                            style: const TextStyle(fontSize: 11)),
                      ),
                      title: Text(
                          '${t.tanggal.toString().substring(0, 10)}${lunasTermin ? ' • Lunas' : ''}',
                          style: const TextStyle(fontSize: 12)),
                      trailing: Text(formatRupiah(t.nominal),
                          style: const TextStyle(
                              fontWeight: FontWeight.bold)),
                    );
                  }),
              ]);
            },
          ),
          const Divider(),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _konfirmasiMacet,
              icon: Icon(widget.macet
                  ? Icons.restart_alt_rounded
                  : Icons.block_rounded),
              label: Text(widget.macet ? 'Batalkan Macet' : 'Tandai Macet'),
              style: OutlinedButton.styleFrom(
                  foregroundColor:
                      widget.macet ? Colors.green : Colors.red),
            ),
          ),
        ]),
      ),
    );
  }
}

class KalenderTermin extends ConsumerWidget {
  final String judul;
  final String tipe;
  final Map<int, double> perTanggalDasar;
  final DateTime? tanggalTerpilih;
  final ValueChanged<DateTime> onTapTanggal;
  const KalenderTermin({
    super.key,
    required this.judul,
    required this.tipe,
    required this.perTanggalDasar,
    required this.tanggalTerpilih,
    required this.onTapTanggal,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    return StreamBuilder<List<TerminJadwalData>>(
      stream: (db.select(db.terminJadwals)
            ..where((t) => t.tipe.equals(tipe)))
          .watch(),
      builder: (ctx, snap) {
        final sekarang = DateTime.now();
        final gabung = Map<int, double>.from(perTanggalDasar);
        for (final t in snap.data ?? const <TerminJadwalData>[]) {
          if (t.tanggal.year == sekarang.year &&
              t.tanggal.month == sekarang.month) {
            gabung[t.tanggal.day] =
                (gabung[t.tanggal.day] ?? 0) + t.nominal;
          }
        }
        return KalenderPanas(
          judul: judul,
          perTanggal: gabung,
          tanggalTerpilih: tanggalTerpilih,
          onTapTanggal: onTapTanggal,
        );
      },
    );
  }
}
