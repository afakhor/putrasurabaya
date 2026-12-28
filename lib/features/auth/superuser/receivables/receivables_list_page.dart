import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/daos/receivables_dao.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import '../widgets/filter_cari_tanggal.dart';
import '../widgets/cermin_arus.dart';
import '../widgets/termin_section.dart';
import '../widgets/sheet_bayar_kalender.dart';
import '../widgets/daftar_faktur_arus.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';
import 'receivable_detail_page.dart';

// [SATU-HALAMAN] Piutang Customer: ringkasan + grafik aging + daftar
// SEMUA piutang (lunas dan belum) untuk review grade customer.
// Piutang lahir dari faktur Kasir Terpadu, tidak ada input manual.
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
  DateTime? _tanggalBayar; // [BAYAR-KALENDER]
  String? _pihak; // [CERMIN-ARUS] pintu tap Customer

  int _telat(ReceivableData r) => r.dueDate == null
      ? -999
      : DateTime.now().difference(r.dueDate!).inDays;

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Piutang Customer'),
        backgroundColor: Colors.orange.shade700,
      ),
      body: StreamBuilder(
        stream: db.receivablesDao.watchSemuaReceivables(),
        builder: (ctx, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final semua = snap.data!;
          final belum = semua
              .where((e) => e.receivable.remainingAmount > 0 && e.receivable.status != 'macet')
              .toList();
          final totalSisa = belum.fold<double>(
              0, (a, e) => a + e.receivable.remainingAmount);
          final aging = <String, double>{
            'belum_jt': 0, 'telat_30': 0, 'telat_45': 0,
            'telat_60': 0, 'telat_90': 0, 'telat_90plus': 0,
          };
          final perCustomer = <String, double>{};
          for (final e in belum) {
            final t = _telat(e.receivable);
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
            aging[kunci] = aging[kunci]! + e.receivable.remainingAmount;
            final nama =
                e.customer?.name ?? e.receivable.customerName ?? 'Umum';
            perCustomer[nama] =
                (perCustomer[nama] ?? 0) + e.receivable.remainingAmount;
          }
          final top5 = Map<String, double>.fromEntries(
              (perCustomer.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .take(5));
          final sekarang = DateTime.now();
          final perTanggal = <int, double>{};
          for (final e in belum) {
            final jt = e.receivable.dueDate;
            if (jt != null && jt.year == sekarang.year && jt.month == sekarang.month) {
              perTanggal[jt.day] = (perTanggal[jt.day] ?? 0) + e.receivable.remainingAmount;
            }
          }
          final gradePer = <String, (double, int)>{};
          for (final e in semua) {
            final nama = e.customer?.name ?? e.receivable.customerName ?? 'Umum';
            final lama = gradePer[nama] ?? (0.0, -999);
            gradePer[nama] = (lama.$1 + e.receivable.remainingAmount,
                _telat(e.receivable) > lama.$2 && e.receivable.remainingAmount > 0 ? _telat(e.receivable) : lama.$2);
          }
          final kotakGrade = (gradePer.entries.toList()
                ..sort((a, b) => b.value.$1.compareTo(a.value.$1)))
              .map((e) {
            final sisa = e.value.$1, telat = e.value.$2;
            final warna = sisa <= 0
                ? Colors.blueGrey
                : telat <= 0
                    ? const Color(0xFF00A65A)
                    : telat <= 30
                        ? const Color(0xFFF9A825)
                        : telat <= 60
                            ? const Color(0xFFEF6C00)
                            : const Color(0xFFB71C1C);
            return (e.key,
                sisa <= 0 ? 'Lunas ✓' : '${formatRupiah(sisa)} • ${telat > 0 ? 'telat $telat hari' : 'belum JT'}',
                sisa, warna);
          }).toList();
          final saran = <String>{
            for (final e in semua) ...[
              e.customer?.name ?? e.receivable.customerName ?? 'Umum',
              e.receivable.invoiceNo ?? e.receivable.id,
            ],
          }.toList()
            ..sort();
          final list = semua.where((e) {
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
            if (_filter == 'Macet') return r.status == 'macet';
            return true;
          }).toList()
            ..sort((a, b) {
              final ra = a.receivable, rb = b.receivable;
              final la = ra.remainingAmount <= 0, lb = rb.remainingAmount <= 0;
              if (la != lb) return la ? 1 : -1;
              if (!la) return _telat(rb).compareTo(_telat(ra));
              return rb.createdAt.compareTo(ra.createdAt);
            });
          return ListView(children: [
            DonutAging(aging: aging, total: totalSisa, jumlahBelum: belum.length),
            KalenderTermin(
              tipe: 'receivable',
              judul: 'Kalender Tagih — bulan ini',
              perTanggalDasar: perTanggal,
              tanggalTerpilih: _tanggalBayar,
              // [CERMIN-ARUS] Tap tanggal membuka SEMUA faktur di bawah
              // (chip status), tanggal jadi konteks tanggal bayar.
              onTapTanggal: (t) => setState(() => _tanggalBayar = t),
            ),
            if (_tanggalBayar != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                child: InputChip(
                  label: Text(
                      'Tanggal Bayar ${_tanggalBayar!.day}/${_tanggalBayar!.month}/${_tanggalBayar!.year}'),
                  onDeleted: () => setState(() => _tanggalBayar = null),
                ),
              ),
            _daftarSemuaFaktur(db, semua),
            TreemapGrade(judul: 'Grade Customer', kotak: kotakGrade, onTapNama: (n) => setState(() => _pihak = n)),
            Top5Batang(judul: 'Top 5 Piutang Customer', perNama: perCustomer, onTapNama: (n) => setState(() => _pihak = n)),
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
                for (final f in const ['Semua', 'Belum JT', 'Telat', 'Lunas', 'Macet'])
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
                  child: Center(child: Text('Tidak ada piutang.'))),
            for (final e in list)
              Builder(builder: (_) {
                final r = e.receivable;
                final nama = e.customer?.name ?? r.customerName ?? 'Umum';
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
                  margin:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: ListTile(
                    onTap: () {
                      // [BAYAR-KALENDER] Dari kalender: tap faktur langsung
                      // sheet bayar tanggal terpilih. Tanpa kalender: detail.
                      if (_tanggalBayar != null && !lunas) {
                        showSheetBayarKalender(
                          context,
                          judul: 'Terima Bayaran',
                          nama: nama,
                          invoice: r.invoiceNo ?? r.id,
                          sisa: r.remainingAmount,
                          sistem: 'TITIP',
                          total: r.totalAmount,
                          dibayar: r.paidAmount,
                          muatLog: () => muatLogPiutang(db, r),
                          tanggalAwal: _tanggalBayar!,
                          onSelesai: (nominal, metode, tanggal) =>
                              db.receivablesDao.bayarAngsuranPiutang(
                            receivableId: r.id,
                            nominalBayar: nominal,
                            paymentMethod: metode,
                            userId: 'owner-01',
                            paymentDate: tanggal,
                          ),
                        );
                      } else {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ReceivableDetailPage(
                                receivable: r, customerName: nama),
                          ),
                        );
                      }
                    },
                    leading: CircleAvatar(
                      backgroundColor: warna,
                      child: Text(lunas ? '✓' : '${telat > 0 ? telat : 0}d',
                          style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ),
                    title: Text(nama,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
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
              }),
            const SizedBox(height: 16),
          ]);
        },
      ),
    );
  }

  // [CERMIN-ARUS] Semua faktur customer: header transaksi + piutang,
  // COD lunas dan riwayat ikut, TITIP tidak dobel.
  Widget _daftarSemuaFaktur(
      LocalDatabase db, List<ReceivableWithCustomer> semua) {
    return StreamBuilder<List<TransactionData>>(
      stream: db.select(db.transactions).watch(),
      builder: (ctx, txSnap) {
        return StreamBuilder<List<CustomerData>>(
          stream: db.select(db.customers).watch(),
          builder: (ctx2, custSnap) {
            final namaCust = {
              for (final c in custSnap.data ?? const <CustomerData>[])
                c.id: c.name
            };
            final rByTx = {
              for (final e in semua)
                if (e.receivable.transactionId != null)
                  e.receivable.transactionId!: e
            };
            final faktur = <FakturArus>[];
            final txIds = <String>{};
            for (final tx in txSnap.data ?? const <TransactionData>[]) {
              final st = tx.status.toLowerCase();
              if (st == 'void' || st == 'cancelled' || st == 'batal') continue;
              txIds.add(tx.id);
              final e = rByTx[tx.id];
              final r = e?.receivable;
              final nama = e?.customer?.name ??
                  namaCust[tx.customerId] ??
                  r?.customerName ??
                  'Umum';
              faktur.add(FakturArus(
                invoice: tx.invoiceNo,
                nama: nama,
                tanggal: tx.date,
                dueDate: r?.dueDate ?? tx.dueDate,
                total: tx.grandTotal,
                dibayar: r?.paidAmount ?? tx.payAmount,
                sisa: r?.remainingAmount ?? tx.remainingDebt,
                sistem: sistemBayar(tx.grandTotal, tx.payAmount),
                buka: (tanggalBayar) => showSheetBayarKalender(
                  context,
                  judul: 'Faktur Customer',
                  nama: nama,
                  invoice: tx.invoiceNo,
                  sisa: r?.remainingAmount ?? tx.remainingDebt,
                  sistem: sistemBayar(tx.grandTotal, tx.payAmount),
                  total: tx.grandTotal,
                  dibayar: r?.paidAmount ?? tx.payAmount,
                  muatLog: () => muatLogFakturCustomer(db, tx),
                  tanggalAwal: tanggalBayar,
                  onSelesai: (nominal, metode, tanggal) async {
                    if (r == null) {
                      throw Exception('Tidak ada piutang faktur ini');
                    }
                    await db.receivablesDao.bayarAngsuranPiutang(
                      receivableId: r.id,
                      nominalBayar: nominal,
                      paymentMethod: metode,
                      userId: 'owner-01',
                      paymentDate: tanggal,
                    );
                  },
                ),
              ));
            }
            for (final e in semua) {
              final r = e.receivable;
              if (r.transactionId != null && txIds.contains(r.transactionId)) {
                continue;
              }
              final nama = e.customer?.name ?? r.customerName ?? 'Umum';
              faktur.add(FakturArus(
                invoice: r.invoiceNo ?? r.id,
                nama: nama,
                tanggal: r.invoiceDate ?? r.createdAt,
                dueDate: r.dueDate,
                total: r.totalAmount,
                dibayar: r.paidAmount,
                sisa: r.remainingAmount,
                sistem: 'TITIP',
                buka: (tanggalBayar) => showSheetBayarKalender(
                  context,
                  judul: 'Terima Bayaran',
                  nama: nama,
                  invoice: r.invoiceNo ?? r.id,
                  sisa: r.remainingAmount,
                  sistem: 'TITIP',
                  total: r.totalAmount,
                  dibayar: r.paidAmount,
                  muatLog: () => muatLogPiutang(db, r),
                  tanggalAwal: tanggalBayar,
                  onSelesai: (nominal, metode, tanggal) =>
                      db.receivablesDao.bayarAngsuranPiutang(
                    receivableId: r.id,
                    nominalBayar: nominal,
                    paymentMethod: metode,
                    userId: 'owner-01',
                    paymentDate: tanggal,
                  ),
                ),
              ));
            }
            final tampil = _pihak == null
                ? faktur
                : faktur.where((f) => f.nama == _pihak).toList();
            return DaftarFakturArus(
              judul: 'Semua Faktur Customer',
              faktur: tampil,
              tanggalBayar: _tanggalBayar,
              pihak: _pihak,
              onHapusPihak: () => setState(() => _pihak = null),
            );
          },
        );
      },
    );
  }
}
