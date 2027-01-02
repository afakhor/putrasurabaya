import 'package:flutter/material.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import 'package:ud_putra_kasir/core/utils/tagihan_tempo.dart';

/// [CERMIN-ARUS] Satu baris faktur gabungan header + piutang/hutang.
/// COD lunas dan riwayat lama ikut tampil, TITIP tidak dobel.
class FakturArus {
  final String invoice;
  final String nama;
  final DateTime tanggal;
  final DateTime? dueDate;
  final double total;
  final double dibayar;
  final double sisa;
  final String sistem; // COD / TITIP
  final void Function(DateTime tanggalBayar) buka;
  const FakturArus({
    required this.invoice,
    required this.nama,
    required this.tanggal,
    required this.dueDate,
    required this.total,
    required this.dibayar,
    required this.sisa,
    required this.sistem,
    required this.buka,
  });
}

/// [CERMIN-ARUS] Daftar semua faktur satu sisi. Dua pintu sama kuat:
/// tap tanggal kalender ATAU tap Customer/Supplier. Chip status:
/// Semua | Jatuh Tempo | Belum Jatuh Tempo | Belum Lunas | Lunas/Riwayat.
/// Tanggal terpilih tetap konteks tanggal bayar; faktur jatuh tempo
/// tanggal itu ditandai JT dan didahulukan.
class DaftarFakturArus extends StatefulWidget {
  final String judul;
  final List<FakturArus> faktur;
  final DateTime? tanggalBayar;
  final String? pihak;
  final VoidCallback? onHapusPihak;
  const DaftarFakturArus({
    super.key,
    required this.judul,
    required this.faktur,
    required this.tanggalBayar,
    this.pihak,
    this.onHapusPihak,
  });

  @override
  State<DaftarFakturArus> createState() => _DaftarFakturArusState();
}

class _DaftarFakturArusState extends State<DaftarFakturArus> {
  String _chip = 'Semua';
  static const _chips = [
    'Semua',
    'Jatuh Tempo',
    'Belum Jatuh Tempo',
    'Belum Lunas',
    'Lunas/Riwayat',
  ];

  bool _jtTanggalTerpilih(FakturArus f) {
    final t = widget.tanggalBayar;
    final d = f.dueDate;
    return t != null &&
        d != null &&
        d.year == t.year &&
        d.month == t.month &&
        d.day == t.day;
  }

  bool _lolos(FakturArus f) {
    final sekarang = DateTime.now();
    final akhirHariIni =
        DateTime(sekarang.year, sekarang.month, sekarang.day + 1);
    switch (_chip) {
      case 'Jatuh Tempo':
        return f.sisa > 0 &&
            f.dueDate != null &&
            f.dueDate!.isBefore(akhirHariIni);
      case 'Belum Jatuh Tempo':
        return f.sisa > 0 &&
            (f.dueDate == null || !f.dueDate!.isBefore(akhirHariIni));
      case 'Belum Lunas':
        return f.sisa > 0;
      case 'Lunas/Riwayat':
        return f.sisa <= 0;
      default:
        return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.faktur.where(_lolos).toList()
      ..sort((a, b) {
        final ja = _jtTanggalTerpilih(a), jb = _jtTanggalTerpilih(b);
        if (ja != jb) return ja ? -1 : 1;
        final la = a.sisa <= 0, lb = b.sisa <= 0;
        if (la != lb) return la ? 1 : -1;
        if (!la) {
          return (a.dueDate ?? a.tanggal).compareTo(b.dueDate ?? b.tanggal);
        }
        return b.tanggal.compareTo(a.tanggal);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(widget.judul,
                    style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 15,
                        fontWeight: FontWeight.w800)),
              ),
              if (widget.pihak != null)
                InputChip(
                  label: Text(widget.pihak!),
                  onDeleted: widget.onHapusPihak,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Wrap(
            spacing: 6,
            children: [
              for (final c in _chips)
                ChoiceChip(
                  label: Text(c, style: const TextStyle(fontSize: 11)),
                  selected: _chip == c,
                  onSelected: (_) => setState(() => _chip = c),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Text('Tidak ada faktur.')),
          ),
        for (final f in list)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: ListTile(
              onTap: () => f.buka(widget.tanggalBayar ?? DateTime.now()),
              leading: Container(
                width: 14,
                height: 44,
                decoration: BoxDecoration(
                  color: switch (warnaTempo(f.dueDate, sisa: f.sisa)) {
                    WarnaTempo.merah => Colors.red,
                    WarnaTempo.kuning => Colors.amber,
                    WarnaTempo.hijau => Colors.green,
                    WarnaTempo.lunas => Colors.grey,
                  },
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              title: Text('${f.nama} · ${f.invoice}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: 'Poppins', fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${f.sistem} · ${f.tanggal.toString().substring(0, 10)}'
                '${f.dueDate == null ? '' : ' · JT ${f.dueDate!.toString().substring(0, 10)}'}'
                '${_jtTanggalTerpilih(f) ? ' · JT TANGGAL INI' : ''}'
                ' · ${labelTempo(f.dueDate, sisa: f.sisa)}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatRupiah(f.sisa),
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: f.sisa > 0 ? Colors.red : Colors.green)),
                  Text('Total ${formatRupiah(f.total)}',
                      style: const TextStyle(fontSize: 10)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
