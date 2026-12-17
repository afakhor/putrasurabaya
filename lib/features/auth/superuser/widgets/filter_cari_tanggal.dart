import 'package:flutter/material.dart';

// [FILTER] Cari dengan auto-suggestion/auto-complete + filter tanggal
// tertentu / range tanggal. Dipakai daftar piutang dan hutang.
class FilterCariTanggal extends StatelessWidget {
  final List<String> saran;
  final String hint;
  final DateTimeRange? rentang;
  final ValueChanged<String> onCari;
  final ValueChanged<DateTimeRange?> onRentang;
  const FilterCariTanggal({
    super.key,
    required this.saran,
    required this.hint,
    required this.rentang,
    required this.onCari,
    required this.onRentang,
  });

  String _tgl(DateTime t) => '${t.day}/${t.month}/${t.year}';

  Future<void> _pilihTanggal(BuildContext context) async {
    final sekarang = DateTime.now();
    final hasil = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(sekarang.year + 2),
      initialDateRange: rentang,
      helpText: 'Pilih tanggal / range tanggal jatuh tempo',
      saveText: 'Pakai',
    );
    if (hasil != null) onRentang(hasil);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Autocomplete<String>(
        optionsBuilder: (v) {
          final q = v.text.trim().toLowerCase();
          if (q.isEmpty) return const Iterable<String>.empty();
          return saran.where((s) => s.toLowerCase().contains(q)).take(8);
        },
        onSelected: onCari,
        fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextField(
          controller: ctrl,
          focusNode: focus,
          onChanged: onCari,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(Icons.search),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pilihTanggal(context),
            icon: const Icon(Icons.date_range_rounded, size: 18),
            label: Text(
              rentang == null
                  ? 'Filter Tanggal / Range'
                  : rentang!.start == rentang!.end
                      ? 'Tanggal ${_tgl(rentang!.start)}'
                      : '${_tgl(rentang!.start)} — ${_tgl(rentang!.end)}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
        if (rentang != null)
          IconButton(
            tooltip: 'Hapus filter tanggal',
            onPressed: () => onRentang(null),
            icon: const Icon(Icons.close_rounded),
          ),
      ]),
    ]);
  }
}

/// Tanggal [t] masuk rentang (inklusif, per hari).
bool dalamRentang(DateTime? t, DateTimeRange? rentang) {
  if (rentang == null) return true;
  if (t == null) return false;
  final hari = DateTime(t.year, t.month, t.day);
  final awal =
      DateTime(rentang.start.year, rentang.start.month, rentang.start.day);
  final akhir = DateTime(rentang.end.year, rentang.end.month, rentang.end.day);
  return !hari.isBefore(awal) && !hari.isAfter(akhir);
}
