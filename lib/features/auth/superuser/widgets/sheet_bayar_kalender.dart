import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

/// [BAYAR-KALENDER] Satu sheet untuk Piutang Customer dan Hutang
/// Supplier, COD maupun TITIP: sistem, total, dibayar, sisa,
/// LOG PEMBAYARAN kronologis, lalu bayar tanggal kalender terpilih
/// metode TUNAI/TF/QRIS, tap Selesai. Sesudah Selesai log langsung
/// bertambah di sheet yang sama. Simpan lewat DAO lama pemanggil.
Future<bool> showSheetBayarKalender(
  BuildContext context, {
  required String judul,
  required String nama,
  required String invoice,
  required double sisa,
  required DateTime tanggalAwal,
  required Future<void> Function(
          double nominal, String metode, DateTime tanggal)
      onSelesai,
  String sistem = 'TITIP',
  double total = 0,
  double dibayar = 0,
  Future<List<BarisLogBayar>> Function()? muatLog,
}) async {
  final hasil = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _SheetBayar(
      judul: judul,
      nama: nama,
      invoice: invoice,
      sisa: sisa,
      tanggalAwal: tanggalAwal,
      onSelesai: onSelesai,
      sistem: sistem,
      total: total,
      dibayar: dibayar,
      muatLog: muatLog,
    ),
  );
  return hasil ?? false;
}

// ---------- Loader LOG PEMBAYARAN ----------

Future<List<PembayaranTercatat>> _tercatat(
    LocalDatabase db, String refId, String type) async {
  final rows = await (db.select(db.debtPayments)
        ..where((t) => t.refId.equals(refId) & t.type.equals(type)))
      .get();
  return [
    for (final r in rows)
      (
        tanggal: r.paymentDate,
        nominal: r.amount,
        metode: r.paymentMethod,
        notes: r.notes,
      )
  ];
}

Future<List<BarisLogBayar>> muatLogPiutang(
    LocalDatabase db, ReceivableData r) async {
  final tx = r.transactionId == null
      ? null
      : await (db.select(db.transactions)
            ..where((t) => t.id.equals(r.transactionId!)))
          .getSingleOrNull();
  final tercatat = await _tercatat(db, r.id, 'receivable');
  final angsuran = tercatat
      .where((p) =>
          !(p.notes ?? '').toLowerCase().contains('dp') &&
          !(p.notes ?? '').toLowerCase().contains('uang muka'))
      .fold(0.0, (s, p) => s + p.nominal);
  final dibayarAwal = tx?.payAmount ??
      (r.paidAmount - angsuran).clamp(0, double.infinity).toDouble();
  return susunLogPembayaran(
    sistem: sistemBayar(r.totalAmount, dibayarAwal),
    total: r.totalAmount,
    dibayarAwal: dibayarAwal,
    tanggalAwal: tx?.date ?? r.invoiceDate ?? r.createdAt,
    metodeAwal: tx?.paymentMethod,
    tercatat: tercatat,
  );
}

Future<List<BarisLogBayar>> muatLogHutang(
    LocalDatabase db, PayableData p) async {
  final pur = p.purchaseId == null
      ? null
      : await (db.select(db.purchases)
            ..where((t) => t.id.equals(p.purchaseId!)))
          .getSingleOrNull();
  final tercatat = await _tercatat(db, p.id, 'payable');
  final angsuran = tercatat
      .where((x) => !(x.notes ?? '').toLowerCase().contains('dp'))
      .fold(0.0, (s, x) => s + x.nominal);
  final dibayarAwal = pur?.paidAmount ??
      (p.paidAmount - angsuran).clamp(0, double.infinity).toDouble();
  return susunLogPembayaran(
    sistem: sistemBayar(p.totalAmount, dibayarAwal),
    total: p.totalAmount,
    dibayarAwal: dibayarAwal,
    tanggalAwal: pur?.createdAt ?? p.createdAt,
    metodeAwal: pur?.paymentMethod,
    tercatat: tercatat,
  );
}

/// Faktur customer COD/TITIP dari header transaksi (COD tidak punya
/// piutang, log awal diturunkan dari header).
Future<List<BarisLogBayar>> muatLogFakturCustomer(
    LocalDatabase db, TransactionData tx) async {
  final r = await (db.select(db.receivables)
        ..where((t) => t.transactionId.equals(tx.id)))
      .getSingleOrNull();
  if (r != null) return muatLogPiutang(db, r);
  return susunLogPembayaran(
    sistem: sistemBayar(tx.grandTotal, tx.payAmount),
    total: tx.grandTotal,
    dibayarAwal: tx.payAmount,
    tanggalAwal: tx.date,
    metodeAwal: tx.paymentMethod,
    tercatat: const [],
  );
}

/// Faktur supplier COD/TITIP dari header pembelian.
Future<List<BarisLogBayar>> muatLogFakturSupplier(
    LocalDatabase db, PurchaseData pur) async {
  final p = await (db.select(db.payables)
        ..where((t) => t.purchaseId.equals(pur.id)))
      .getSingleOrNull();
  if (p != null) return muatLogHutang(db, p);
  return susunLogPembayaran(
    sistem: sistemBayar(pur.totalAmount, pur.paidAmount),
    total: pur.totalAmount,
    dibayarAwal: pur.paidAmount,
    tanggalAwal: pur.createdAt,
    metodeAwal: pur.paymentMethod,
    tercatat: const [],
  );
}

// ---------- Sheet ----------

class _SheetBayar extends StatefulWidget {
  final String judul;
  final String nama;
  final String invoice;
  final double sisa;
  final DateTime tanggalAwal;
  final Future<void> Function(double, String, DateTime) onSelesai;
  final String sistem;
  final double total;
  final double dibayar;
  final Future<List<BarisLogBayar>> Function()? muatLog;
  const _SheetBayar({
    required this.judul,
    required this.nama,
    required this.invoice,
    required this.sisa,
    required this.tanggalAwal,
    required this.onSelesai,
    required this.sistem,
    required this.total,
    required this.dibayar,
    required this.muatLog,
  });

  @override
  State<_SheetBayar> createState() => _SheetBayarState();
}

class _SheetBayarState extends State<_SheetBayar> {
  late final TextEditingController _nominalCtrl;
  late DateTime _tanggal;
  late double _sisa;
  late double _dibayar;
  String _metode = 'TUNAI';
  bool _menyimpan = false;
  bool _pernahBayar = false;
  List<BarisLogBayar> _log = const [];

  @override
  void initState() {
    super.initState();
    _sisa = widget.sisa;
    _dibayar = widget.dibayar;
    _nominalCtrl = TextEditingController(text: teksRupiahInput(_sisa));
    _tanggal = widget.tanggalAwal;
    _refreshLog();
  }

  Future<void> _refreshLog() async {
    if (widget.muatLog == null) return;
    final log = await widget.muatLog!();
    if (mounted) setState(() => _log = log);
  }

  @override
  void dispose() {
    _nominalCtrl.dispose();
    super.dispose();
  }

  String _tgl(DateTime t) =>
      '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year}';

  Future<void> _selesai() async {
    final nominal = nominalEfektifBayar(parseRupiah(_nominalCtrl.text), _sisa);
    if (nominal <= 0 || _menyimpan) return;
    setState(() => _menyimpan = true);
    try {
      await widget.onSelesai(nominal, _metode, _tanggal);
      if (!mounted) return;
      setState(() {
        _menyimpan = false;
        _pernahBayar = true;
        _sisa = sisaSesudahBayar(_sisa, nominal);
        _dibayar += nominal;
        _nominalCtrl.text = teksRupiahInput(_sisa);
      });
      await _refreshLog();
    } catch (e) {
      if (!mounted) return;
      setState(() => _menyimpan = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
          top: 48, bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface, // [BACKGROUND-SOLID]
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(widget.judul,
                          style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: 17,
                              fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      icon: const Icon(Icons.close_rounded, size: 28),
                      onPressed: () => Navigator.pop(context, _pernahBayar),
                    ),
                  ],
                ),
                Text('${widget.nama} · ${widget.invoice}',
                    style: const TextStyle(
                        fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  Chip(label: Text(widget.sistem)),
                  Chip(label: Text('Total ${formatRupiah(widget.total)}')),
                  Chip(label: Text('Dibayar ${formatRupiah(_dibayar)}')),
                  Chip(
                      label: Text('Sisa ${formatRupiah(_sisa)}',
                          style: TextStyle(
                              color: _sisa > 0 ? Colors.red : Colors.green,
                              fontWeight: FontWeight.w800))),
                ]),
                const SizedBox(height: 14),
                const Text('LOG PEMBAYARAN',
                    style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                if (_log.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Belum ada pembayaran.',
                        style: TextStyle(fontFamily: 'Poppins', fontSize: 12)),
                  ),
                for (final b in _log)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                        '${_tgl(b.tanggal)} · ${b.jenis}${b.keterangan.isEmpty ? '' : ' · ${b.keterangan}'}',
                        style: const TextStyle(
                            fontFamily: 'Poppins', fontSize: 12)),
                    trailing: Text(formatRupiah(b.nominal),
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontWeight: FontWeight.w800)),
                  ),
                if (_sisa > 0) ...[
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_month_rounded),
                    title: const Text('Tanggal Bayar',
                        style:
                            TextStyle(fontFamily: 'Poppins', fontSize: 12)),
                    subtitle: Text(_tgl(_tanggal),
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 16,
                            fontWeight: FontWeight.w800)),
                    trailing: const Icon(Icons.edit_calendar_rounded),
                    onTap: () async {
                      final pilih = await showDatePicker(
                        context: context,
                        initialDate: _tanggal,
                        firstDate: DateTime(_tanggal.year - 5),
                        lastDate: DateTime(_tanggal.year + 2),
                      );
                      if (pilih != null) setState(() => _tanggal = pilih);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nominalCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [RupiahInputFormatter()],
                    decoration: const InputDecoration(
                      labelText: 'Nominal Bayar',
                      prefixText: 'Rp ',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final m in metodeBayarKalender)
                        ChoiceChip(
                          label: Text(m),
                          selected: _metode == m,
                          onSelected: (_) => setState(() => _metode = m),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      onPressed: _menyimpan ? null : _selesai,
                      child: Text(_menyimpan ? 'Menyimpan...' : 'Selesai',
                          style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ] else
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.check_circle, color: Colors.green),
                    title: Text('Lunas',
                        style: TextStyle(
                            fontFamily: 'Poppins',
                            fontWeight: FontWeight.w800)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pilihan metode DP/dibayar awal: TUNAI / TF / QRIS.
class PilihanMetodeBayar extends StatelessWidget {
  final String metode;
  final ValueChanged<String> onPilih;
  const PilihanMetodeBayar(
      {super.key, required this.metode, required this.onPilih});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        children: [
          for (final m in metodeBayarKalender)
            ChoiceChip(
              label: Text(m),
              selected: metode == m,
              onSelected: (_) => onPilih(m),
            ),
        ],
      ),
    );
  }
}
