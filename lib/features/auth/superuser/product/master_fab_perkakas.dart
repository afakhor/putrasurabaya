import 'dart:math';
import 'package:flutter/material.dart';

// [KATALOG-FAB] FAB katalog: 4 opsi berlabel.
// Katalog = tampil katalog saja tanpa info.
// Customer/Supplier/Mutasi = info + semua log jenis itu tampil.
// Algoritma FAB tetap: tap tombol utama membuka opsi radial,
// memilih opsi menutup FAB kembali ke awal.
class MasterFabPerkakas extends StatefulWidget {
  final void Function(String? mode) onPilih;
  const MasterFabPerkakas({super.key, required this.onPilih});
  @override
  State<MasterFabPerkakas> createState() => _MasterFabPerkakasState();
}

class _MasterFabPerkakasState extends State<MasterFabPerkakas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  bool _terbuka = false;

  static const _opsi = <(String?, String, IconData, Color)>[
    (null, 'Katalog', Icons.menu_book_rounded, Color(0xFF455A64)),
    ('Customer', 'Customer', Icons.people_rounded, Color(0xFF00897B)),
    ('Supplier', 'Supplier', Icons.local_shipping_rounded, Color(0xFF00A65A)),
    ('Mutasi', 'Mutasi', Icons.swap_horiz_rounded, Color(0xFF7B1FA2)),
  ];

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 280));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _terbuka = !_terbuka);
    _terbuka ? _c.forward() : _c.reverse();
  }

  void _pilih(String? mode) {
    setState(() => _terbuka = false);
    _c.reverse();
    widget.onPilih(mode);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 320,
      height: 320,
      child: Stack(alignment: Alignment.bottomRight, children: [
        for (var i = 0; i < _opsi.length; i++)
          AnimatedBuilder(
            animation: _c,
            builder: (_, __) {
              final p = _c.value;
              final ang = (pi / 2) * (i / (_opsi.length - 1));
              const r = 125.0;
              return Transform.translate(
                offset: Offset(-r * p * cos(ang), -r * p * sin(ang)),
                child: Opacity(
                  opacity: p.clamp(0.0, 1.0),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: const [
                            BoxShadow(color: Colors.black26, blurRadius: 4)
                          ]),
                      child: Text(_opsi[i].$2,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    FloatingActionButton.small(
                      heroTag: 'katalog_fab_$i',
                      backgroundColor: _opsi[i].$4,
                      onPressed: _terbuka ? () => _pilih(_opsi[i].$1) : null,
                      child: Icon(_opsi[i].$3, color: Colors.white),
                    ),
                  ]),
                ),
              );
            },
          ),
        FloatingActionButton(
          heroTag: 'master_fab',
          backgroundColor:
              _terbuka ? Colors.black87 : const Color(0xFF007F00),
          onPressed: _toggle,
          child: AnimatedIcon(icon: AnimatedIcons.menu_close, progress: _c),
        ),
      ]),
    );
  }
}
