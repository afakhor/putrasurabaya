import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/daos/payables_dao.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import '../widgets/filter_cari_tanggal.dart';
import '../widgets/cermin_arus.dart';
import '../widgets/sheet_bayar_kalender.dart';
import 'payable_detail_page.dart';
import 'widgets/payable_alert_banner.dart';
import 'widgets/payable_card.dart';

// [SATU-HALAMAN] Hutang Supplier: ringkasan + grafik aging + daftar
// SEMUA hutang (lunas dan belum) untuk review grade supplier.
class PayablesListPage extends ConsumerStatefulWidget {
  const PayablesListPage({super.key});
  @override
  ConsumerState<PayablesListPage> createState() => _PayablesListPageState();
}

class _PayablesListPageState extends ConsumerState<PayablesListPage> {
  String _filter = 'Semua';
  String _cari = '';
  DateTimeRange? _rentang;
  DateTime? _tanggalBayar; // [BAYAR-KALENDER]

  @override
  Widget build(BuildContext context) {
    final dao = ref.watch(payablesDaoProvider);
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hutang Supplier'),
        backgroundColor: Colors.red.shade700,
      ),
      body: StreamBuilder<List<PayableData>>(
        stream: dao.watchAll(),
        builder: (ctx, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final semua = snap.data!;
          final belum =
              semua.where((p) => p.remainingAmount > 0).toList();
          final totalSisa =
              belum.fold<double>(0, (a, p) => a + p.remainingAmount);
          final aging = <String, double>{
            'belum_jt': 0, 'telat_30': 0, 'telat_45': 0,
            'telat_60': 0, 'telat_90': 0, 'telat_90plus': 0,
          };
          final perSupplier = <String, double>{};
          for (final p in belum) {
            final t = p.daysOverdue;
            final kunci = t <= 0
                ? 'belum_jt'
                : t <= 30
                    ? 'telat_30'
                    : t <= 45
                        ? 'telat_45'
                        : t <= 60
                            ? 'telat_60'
                            : t <= 90
                                ? 'telat_90'
                                : 'telat_90plus';
            aging[kunci] = aging[kunci]! + p.remainingAmount;
            perSupplier[p.supplierName ?? '-'] =
                (perSupplier[p.supplierName ?? '-'] ?? 0) + p.remainingAmount;
          }
          final top5 = Map<String, double>.fromEntries(
              (perSupplier.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .take(5));
          final sekarang = DateTime.now();
          final perTanggal = <int, double>{};
          var keluar30 = 0.0;
          for (final p in belum) {
            if (p.daysOverdue >= -30) keluar30 += p.remainingAmount;
            final jt = p.dueDate;
            if (jt != null && jt.year == sekarang.year && jt.month == sekarang.month) {
              perTanggal[jt.day] = (perTanggal[jt.day] ?? 0) + p.remainingAmount;
            }
          }
          final kotakSupplier = (perSupplier.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .asMap()
              .entries
              .map((e) => (e.value.key, formatRupiah(e.value.value),
                  e.value.value, paletNama[e.key % paletNama.length]))
              .toList();
          final saran = <String>{
            for (final p in semua) ...[
              p.supplierName ?? '-',
              p.purchaseId ?? p.id,
            ],
          }.toList()
            ..sort();
          final list = semua.where((p) {
            if (_cari.isNotEmpty &&
                !(p.supplierName ?? '').toLowerCase().contains(_cari) &&
                !(p.purchaseId ?? p.id).toLowerCase().contains(_cari)) {
              return false;
            }
            if (!dalamRentang(p.dueDate, _rentang)) return false;
            if (_filter == 'Belum JT') {
              return p.remainingAmount > 0 && p.daysOverdue <= 0;
            }
            if (_filter == 'Telat') {
              return p.remainingAmount > 0 && p.daysOverdue > 0;
            }
            if (_filter == 'Lunas') return p.remainingAmount <= 0;
            return true;
          }).toList()
            ..sort((a, b) {
              final la = a.remainingAmount <= 0, lb = b.remainingAmount <= 0;
              if (la != lb) return la ? 1 : -1;
              if (!la) return b.daysOverdue.compareTo(a.daysOverdue);
              return b.createdAt.compareTo(a.createdAt);
            });
          return ListView(children: [
            const PayableAlertBanner(),
            StreamBuilder(
              stream: db.receivablesDao.watchSemuaReceivables(),
              builder: (_, rs) {
                var masuk30 = 0.0;
                for (final e in rs.data ?? const []) {
                  final r = e.receivable;
                  if (r.remainingAmount > 0 &&
                      r.dueDate != null &&
                      !r.dueDate!.isAfter(sekarang.add(const Duration(days: 30)))) {
                    masuk30 += r.remainingAmount;
                  }
                }
                return GrafikArusKas(masuk30: masuk30, keluar30: keluar30);
              },
            ),
            KalenderPanas(
              judul: 'Kalender Bayar — bulan ini',
              perTanggal: perTanggal,
              tanggalTerpilih: _tanggalBayar,
              onTapTanggal: (t) => setState(() {
                _tanggalBayar = t;
                _rentang = DateTimeRange(start: t, end: t);
              }),
            ),
            if (_tanggalBayar != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: InputChip(
                  label: Text(
                      'Tanggal Bayar ${_tanggalBayar!.day}/${_tanggalBayar!.month}/${_tanggalBayar!.year}'),
                  onDeleted: () => setState(() {
                    _tanggalBayar = null;
                    _rentang = null;
                  }),
                ),
              ),
            DonutKetergantungan(perNama: perSupplier, total: totalSisa),
            TreemapGrade(judul: 'Hutang per Supplier', kotak: kotakSupplier),
            Top5Batang(judul: 'Top 5 Hutang Supplier', perNama: perSupplier),
            Padding(
              padding: const EdgeInsets.all(10),
              child: FilterCariTanggal(
                saran: saran,
                hint: 'Cari nama supplier / invoice...',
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
            if (list.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Tidak ada hutang.'))),
            for (final p in list)
              FutureBuilder<bool>(
                future: dao.isPayableFiktif(p),
                builder: (c2, fiktifSnap) => PayableCard(
                  payable: p,
                  supplierName: p.supplierName ?? '-',
                  isFiktif: fiktifSnap.data ?? false,
                  onTap: () {
                    // [BAYAR-KALENDER] Dari kalender: tap faktur langsung
                    // sheet bayar tanggal terpilih. Tanpa kalender: detail.
                    if (_tanggalBayar != null && p.remainingAmount > 0) {
                      showSheetBayarKalender(
                        context,
                        judul: 'Bayar Hutang',
                        nama: p.supplierName ?? '-',
                        invoice: p.purchaseId ?? p.id,
                        sisa: p.remainingAmount,
                        tanggalAwal: _tanggalBayar!,
                        onSelesai: (nominal, metode, tanggal) =>
                            dao.bayarAngsuranHutang(
                          payableId: p.id,
                          nominalBayar: nominal,
                          paymentMethod: metode,
                          paymentDate: tanggal,
                        ),
                      );
                    } else {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => PayableDetailPage(payable: p)),
                      );
                    }
                  },
                ),
              ),
            const SizedBox(height: 16),
          ]);
        },
      ),
    );
  }
}
