import 'package:flutter/material.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

/// [BAYAR-KALENDER] Satu sheet pembayaran untuk Piutang Customer dan
/// Hutang Supplier: tanggal bayar dari kalender terpilih, nominal
/// default sisa penuh, metode Tunai/Transfer/QRIS, tap Selesai.
/// Simpan tetap lewat DAO lama oleh pemanggil.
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
    ),
  );
  return hasil ?? false;
}

class _SheetBayar extends StatefulWidget {
  final String judul;
  final String nama;
  final String invoice;
  final double sisa;
  final DateTime tanggalAwal;
  final Future<void> Function(double, String, DateTime) onSelesai;
  const _SheetBayar({
    required this.judul,
    required this.nama,
    required this.invoice,
    required this.sisa,
    required this.tanggalAwal,
    required this.onSelesai,
  });

  @override
  State<_SheetBayar> createState() => _SheetBayarState();
}

class _SheetBayarState extends State<_SheetBayar> {
  late final TextEditingController _nominalCtrl;
  late DateTime _tanggal;
  String _metode = 'TUNAI';
  bool _menyimpan = false;

  @override
  void initState() {
    super.initState();
    _nominalCtrl = TextEditingController(text: teksRupiahInput(widget.sisa));
    _tanggal = widget.tanggalAwal;
  }

  @override
  void dispose() {
    _nominalCtrl.dispose();
    super.dispose();
  }

  String get _tgl =>
      '${_tanggal.day.toString().padLeft(2, '0')}/${_tanggal.month.toString().padLeft(2, '0')}/${_tanggal.year}';

  Future<void> _selesai() async {
    final nominal =
        nominalEfektifBayar(parseRupiah(_nominalCtrl.text), widget.sisa);
    if (nominal <= 0 || _menyimpan) return;
    setState(() => _menyimpan = true);
    try {
      await widget.onSelesai(nominal, _metode, _tanggal);
      if (mounted) Navigator.pop(context, true);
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
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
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
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ],
                ),
                Text('${widget.nama} · ${widget.invoice}',
                    style: const TextStyle(
                        fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Sisa ${formatRupiah(widget.sisa)}',
                    style: const TextStyle(
                        fontFamily: 'Poppins', color: Colors.red)),
                const SizedBox(height: 14),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_rounded),
                  title: const Text('Tanggal Bayar',
                      style: TextStyle(fontFamily: 'Poppins', fontSize: 12)),
                  subtitle: Text(_tgl,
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
                        label: Text(m == 'TUNAI'
                            ? 'Tunai'
                            : m == 'TRANSFER'
                                ? 'Transfer'
                                : 'QRIS'),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pilihan metode DP/dibayar awal, dipakai form faktur customer/supplier.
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
              label: Text(m == 'TUNAI'
                  ? 'Tunai'
                  : m == 'TRANSFER'
                      ? 'Transfer'
                      : 'QRIS'),
              selected: metode == m,
              onSelected: (_) => onPilih(m),
            ),
        ],
      ),
    );
  }
}
