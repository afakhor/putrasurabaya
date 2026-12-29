import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/database/daos/retur_dao.dart';
import '../../../../core/database/daos/stock_mutation_dao.dart';
import '../../../../core/database/local_database.dart';
import '../../../../core/utils/format_rupiah.dart';
import '../../../../core/utils/stok_opname.dart';
import 'kartu_stock_page.dart';

/// [STOK-OPNAME-LENGKAP] Sesi hitung banyak barang sekaligus.
/// Stok program mengikuti stream produk + mutasi stok realtime:
/// penjualan/kulak/mutasi/opname lain yang masuk saat sesi terbuka
/// langsung mengubah stok program dan selisih dihitung ulang, fisik
/// yang sudah diketik tidak ditimpa. Simpan tetap lewat
/// StockMutationDao.catatOpname jalur lama (audit + kartu stok sama).
class OpnameLengkapPage extends ConsumerStatefulWidget {
  const OpnameLengkapPage({super.key});
  @override
  ConsumerState<OpnameLengkapPage> createState() => _OpnameLengkapState();
}

class _OpnameLengkapState extends ConsumerState<OpnameLengkapPage> {
  final _cariC = TextEditingController();
  final _catatanC = TextEditingController();
  final Map<String, TextEditingController> _fisikC = {};
  final Map<String, TextEditingController> _rakC = {};

  /// Stok program saat fisik baris itu pertama diketik; untuk penanda
  /// "stok program berubah" bila ada mutasi lain masuk di tengah sesi.
  final Map<String, double> _stokSaatKetik = {};

  String _tab = 'sesi'; // sesi | riwayat | lama
  String _status = 'Semua'; // Semua | Belum dihitung | Cocok | Selisih
  String? _rak;
  String? _kategori;
  DateTime _tgl = DateTime.now();
  bool _menyimpan = false;

  @override
  void dispose() {
    _cariC.dispose();
    _catatanC.dispose();
    for (final c in _fisikC.values) {
      c.dispose();
    }
    for (final c in _rakC.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _fisik(String id) =>
      _fisikC.putIfAbsent(id, () => TextEditingController());
  TextEditingController _rakBaru(String id) =>
      _rakC.putIfAbsent(id, () => TextEditingController());

  double? _fisikNilai(String id) {
    final teks = _fisikC[id]?.text.trim() ?? '';
    if (teks.isEmpty) return null;
    return double.tryParse(teks.replaceAll(',', '.'));
  }

  BarisOpnameHitung _hitung(ProductData p) => BarisOpnameHitung(
        stokProgram: p.stock,
        stokFisik: _fisikNilai(p.id),
        hppMa: p.buyPrice,
      );

  Future<void> _pilihTanggal() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
      initialDate: _tgl,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_tgl),
    );
    if (!mounted) return;
    setState(() => _tgl = DateTime(d.year, d.month, d.day, t?.hour ?? _tgl.hour,
        t?.minute ?? _tgl.minute));
  }

  Future<void> _simpanSemua(
      List<ProductData> produk, Set<String> idPaket) async {
    final baris = <ProductData>[];
    for (final p in produk) {
      if (idPaket.contains(p.id)) continue;
      final fisik = _fisikNilai(p.id);
      if (fisik == null) continue;
      final rak = _rakC[p.id]?.text.trim() ?? '';
      // Selisih 0 tanpa rak baru tidak membuat mutasi (perilaku lama);
      // selisih 0 + rak baru tetap diteruskan supaya rak diperbarui.
      if (fisik - p.stock == 0 && rak.isEmpty) continue;
      baris.add(p);
    }
    // [STOK-TIDAK-MINUS] Fisik negatif ditolak sebelum simpan;
    // ketik '-' di kolom fisik untuk retur/rusak.
    final negatif = baris.where((p) => (_fisikNilai(p.id) ?? 0) < 0).toList();
    if (negatif.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Stok fisik ${negatif.first.name} tidak boleh minus'),
          backgroundColor: Colors.red.shade700));
      return;
    }
    if (baris.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Belum ada baris selisih untuk disimpan')));
      return;
    }
    final ringkas = ringkasanSesiOpname([
      for (final p in produk)
        if (!idPaket.contains(p.id)) _hitung(p),
    ]);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Simpan Opname?'),
        content: Text(
          'Dihitung ${ringkas.dihitung} barang, cocok ${ringkas.cocok}, '
          'selisih ${ringkas.selisih}.\n'
          'Nilai plus ${formatRupiah(ringkas.nilaiPlus)}, '
          'minus ${formatRupiah(ringkas.nilaiMinus)}, '
          'net ${formatRupiah(ringkas.nilaiNet)}.\n'
          '${baris.length} baris dicatat ke mutasi stok.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simpan')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _menyimpan = true);
    final db = ref.read(localDatabaseProvider);
    final sesi = _tgl.millisecondsSinceEpoch;
    try {
      for (var i = 0; i < baris.length; i++) {
        final p = baris[i];
        final rak = _rakC[p.id]?.text.trim() ?? '';
        await db.stockMutationDao.catatOpname(
          productId: p.id,
          stokFisik: _fisikNilai(p.id)!,
          refNo: 'OPN-$sesi-${i + 1}',
          userId: 'owner-01',
          notes: _catatanC.text.trim().isEmpty
              ? 'Opname lengkap'
              : _catatanC.text.trim(),
          date: _tgl,
          newRack: rak.isEmpty ? null : rak,
        );
      }
      if (!mounted) return;
      setState(() {
        for (final c in _fisikC.values) {
          c.clear();
        }
        for (final c in _rakC.values) {
          c.clear();
        }
        _stokSaatKetik.clear();
        _catatanC.clear();
        _tgl = DateTime.now();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Opname tersimpan: ${baris.length} baris mutasi')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Gagal simpan opname: $e')));
      }
    } finally {
      if (mounted) setState(() => _menyimpan = false);
    }
  }

  /// [RETUR] Pilihan dari '-' di kolom stok fisik.
  Future<void> _bukaPilihanRetur(ProductData p) async {
    final jenis = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(p.name,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
                'Stok ${teksAngkaOpname(p.stock)} ${p.unit} • HPP ${formatRupiah(p.buyPrice)}'),
          ),
          const Divider(height: 1),
          for (final j in const [
            JenisRetur.toko,
            JenisRetur.supplier,
            JenisRetur.rusak,
            JenisRetur.lain,
          ])
            ListTile(
              leading: Icon(
                j == JenisRetur.toko
                    ? Icons.assignment_return_rounded
                    : j == JenisRetur.supplier
                        ? Icons.local_shipping_rounded
                        : j == JenisRetur.rusak
                            ? Icons.broken_image_rounded
                            : Icons.more_horiz_rounded,
              ),
              title: Text(JenisRetur.label(j)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(ctx, j),
            ),
        ]),
      ),
    );
    if (jenis == null || !mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => _SheetRetur(
        db: ref.read(localDatabaseProvider),
        produk: p,
        jenis: jenis,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stok Opname Lengkap',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.orange.shade800,
        foregroundColor: Colors.white,
      ),
      body: StreamBuilder<List<ProductData>>(
        stream: db.productDao.watchActiveProducts(),
        builder: (context, snapProduk) {
          final produk = snapProduk.data ?? const <ProductData>[];
          return StreamBuilder<List<StockCardItemData>>(
            stream: db.stockMutationDao.watchAllStockMutations(),
            builder: (context, snapMutasi) {
              final mutasi = snapMutasi.data ?? const <StockCardItemData>[];
              return StreamBuilder<List<ProductBundleItemData>>(
                stream: db.select(db.productBundleItems).watch(),
                builder: (context, snapResep) {
                  final idPaket = (snapResep.data ?? const [])
                      .map((r) => r.bundleProductId)
                      .toSet();
                  if (snapProduk.connectionState == ConnectionState.waiting &&
                      produk.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return Column(children: [
                    _tabBar(),
                    Expanded(
                      child: _tab == 'sesi'
                          ? _sesi(produk, idPaket)
                          : _tab == 'riwayat'
                              ? _riwayat(mutasi)
                              : _lama(produk, mutasi, idPaket),
                    ),
                  ]);
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _tabBar() {
    Widget chip(String nilai, String label, IconData icon) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            avatar: Icon(icon, size: 16),
            label: Text(label),
            selected: _tab == nilai,
            onSelected: (_) => setState(() => _tab = nilai),
          ),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          chip('sesi', 'Sesi Hitung', Icons.rule_rounded),
          chip('riwayat', 'Riwayat Opname', Icons.history_rounded),
          chip('lama', 'Lama Tidak Diopname', Icons.alarm_rounded),
        ]),
      ),
    );
  }

  Widget _sesi(List<ProductData> produk, Set<String> idPaket) {
    final bukanPaket = produk.where((p) => !idPaket.contains(p.id)).toList();
    final ringkas =
        ringkasanSesiOpname([for (final p in bukanPaket) _hitung(p)]);
    final raks = <String>{
      for (final p in produk)
        if ((p.rackLocation ?? '').trim().isNotEmpty) p.rackLocation!.trim(),
    }.toList()
      ..sort();
    final kategoris = <String>{
      for (final p in produk)
        if (p.categoryId.trim().isNotEmpty) p.categoryId.trim(),
    }.toList()
      ..sort();
    final q = _cariC.text.trim().toLowerCase();
    final tampil = produk.where((p) {
      if (q.isNotEmpty &&
          !p.name.toLowerCase().contains(q) &&
          !(p.code ?? '').toLowerCase().contains(q) &&
          !(p.rackLocation ?? '').toLowerCase().contains(q)) {
        return false;
      }
      if (_rak != null && (p.rackLocation ?? '').trim() != _rak) return false;
      if (_kategori != null && p.categoryId.trim() != _kategori) {
        return false;
      }
      if (_status != 'Semua') {
        if (idPaket.contains(p.id)) return false;
        final h = _hitung(p);
        if (_status == 'Belum dihitung' && h.sudahDihitung) return false;
        if (_status == 'Cocok' && !h.cocok) return false;
        if (_status == 'Selisih' && !(h.sudahDihitung && !h.cocok)) {
          return false;
        }
      }
      return true;
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return Column(children: [
      Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        color: Colors.orange.shade50,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              'Dihitung ${ringkas.dihitung} • Cocok ${ringkas.cocok} • '
              'Selisih ${ringkas.selisih}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              'Nilai plus ${formatRupiah(ringkas.nilaiPlus)} • '
              'minus ${formatRupiah(ringkas.nilaiMinus)} • '
              'net ${formatRupiah(ringkas.nilaiNet)}',
              style: const TextStyle(fontSize: 12),
            ),
            const Text(
              'Stok program realtime dari mutasi stok; fisik yang '
              'diketik tidak ditimpa.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: TextField(
          controller: _cariC,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            hintText: 'Cari nama / kode / rak',
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          for (final s in ['Semua', 'Belum dihitung', 'Cocok', 'Selisih'])
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(s),
                selected: _status == s,
                onSelected: (_) => setState(() => _status = s),
              ),
            ),
          if (raks.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: DropdownButton<String?>(
                value: _rak,
                hint: const Text('Rak'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Semua rak')),
                  for (final r in raks)
                    DropdownMenuItem(value: r, child: Text(r)),
                ],
                onChanged: (v) => setState(() => _rak = v),
              ),
            ),
          if (kategoris.isNotEmpty)
            DropdownButton<String?>(
              value: _kategori,
              hint: const Text('Kategori'),
              items: [
                const DropdownMenuItem(
                    value: null, child: Text('Semua kategori')),
                for (final k in kategoris)
                  DropdownMenuItem(value: k, child: Text(k)),
              ],
              onChanged: (v) => setState(() => _kategori = v),
            ),
        ]),
      ),
      Expanded(
        child: tampil.isEmpty
            ? const Center(child: Text('Tidak ada barang untuk filter ini'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                itemCount: tampil.length,
                itemBuilder: (context, i) =>
                    _baris(tampil[i], idPaket.contains(tampil[i].id)),
              ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pilihTanggal,
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text('Tanggal ${_tgl.toString().substring(0, 16)}'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _catatanC,
                  decoration: const InputDecoration(
                    labelText: 'Keterangan sesi',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange.shade800,
                    foregroundColor: Colors.white),
                onPressed:
                    _menyimpan ? null : () => _simpanSemua(produk, idPaket),
                icon: const Icon(Icons.save_rounded),
                label: Text(_menyimpan ? 'MENYIMPAN...' : 'SIMPAN SEMUA OPNAME',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _baris(ProductData p, bool paket) {
    if (paket) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.precision_manufacturing_rounded,
              color: Colors.purple.shade700),
          title: Text('${p.name}  [PAKET]',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(
              '${p.code ?? '-'} • Paket tidak diopname; hitung bahan isinya'),
        ),
      );
    }
    final h = _hitung(p);
    final awal = _stokSaatKetik[p.id];
    final berubah = h.sudahDihitung && awal != null && awal != p.stock;
    final warna = !h.sudahDihitung
        ? Colors.grey
        : h.cocok
            ? Colors.green.shade700
            : h.selisih.abs() >= 3
                ? Colors.red.shade700
                : Colors.amber.shade800;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(p.name,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (h.sudahDihitung)
              Chip(
                label: Text(
                  h.cocok
                      ? 'COCOK'
                      : 'SELISIH ${h.selisih > 0 ? '+' : ''}'
                          '${teksAngkaOpname(h.selisih)}',
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
                backgroundColor: warna,
                visualDensity: VisualDensity.compact,
              ),
          ]),
          Text(
            '${p.code ?? '-'} • Rak ${p.rackLocation ?? '-'} • '
            '${p.categoryId}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          Text(
            'Stok program ${teksAngkaOpname(p.stock)} ${p.unit} • '
            'HPP ${formatRupiah(p.buyPrice)}',
            style: const TextStyle(fontSize: 12),
          ),
          if (berubah)
            Text(
              'Stok program berubah ${teksAngkaOpname(awal)} -> '
              '${teksAngkaOpname(p.stock)} sejak fisik diketik; '
              'selisih dihitung dari stok terbaru.',
              style: TextStyle(
                  fontSize: 12,
                  color: Colors.red.shade700,
                  fontWeight: FontWeight.bold),
            ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _fisik(p.id),
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: true),
                decoration: InputDecoration(
                  labelText: 'Stok fisik (${p.unit})',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  errorText: (_fisikNilai(p.id) ?? 0) < 0
                      ? 'Stok fisik tidak boleh minus'
                      : null,
                ),
                onChanged: (v) {
                  // [RETUR] '-' sebagai karakter pertama = retur/rusak,
                  // bukan stok fisik minus.
                  if (v.trim().startsWith('-')) {
                    _fisik(p.id).clear();
                    _stokSaatKetik.remove(p.id);
                    setState(() {});
                    _bukaPilihanRetur(p);
                    return;
                  }
                  setState(() {
                    if (v.trim().isEmpty) {
                      _stokSaatKetik.remove(p.id);
                    } else {
                      _stokSaatKetik[p.id] = p.stock;
                    }
                  });
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _rakBaru(p.id),
                decoration: const InputDecoration(
                  labelText: 'Rak baru',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          ]),
          if (h.sudahDihitung)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Selisih ${h.selisih > 0 ? '+' : ''}'
                '${teksAngkaOpname(h.selisih)} ${p.unit} • '
                'nilai ${formatRupiah(h.nilaiSelisih)}',
                style: TextStyle(color: warna, fontWeight: FontWeight.bold),
              ),
            ),
        ]),
      ),
    );
  }

  Widget _riwayat(List<StockCardItemData> mutasi) {
    final opname =
        mutasi.where((e) => e.mutation.type == 'opname').take(100).toList();
    if (opname.isEmpty) {
      return const Center(child: Text('Belum ada riwayat opname'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: opname.length,
      itemBuilder: (context, i) {
        final e = opname[i];
        final m = e.mutation;
        final hpp = m.hppSnapshot != 0
            ? m.hppSnapshot
            : (m.buyPriceAtThatTime != 0
                ? m.buyPriceAtThatTime
                : e.product.buyPrice);
        final nilai = m.quantity * hpp;
        return Card(
          child: ListTile(
            leading: Icon(
              m.quantity >= 0
                  ? Icons.arrow_downward_rounded
                  : Icons.arrow_upward_rounded,
              color: m.quantity >= 0 ? Colors.green : Colors.red,
            ),
            title: Text(e.product.name,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              'Selisih ${m.quantity > 0 ? '+' : ''}'
              '${teksAngkaOpname(m.quantity)} ${e.product.unit} • '
              '${formatRupiah(nilai)}\n'
              '${m.date.toString().substring(0, 16)} • '
              '${m.notes ?? '-'} • ${m.referenceNo ?? '-'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => KartuStockPage(productId: e.product.id)),
            ),
          ),
        );
      },
    );
  }

  Widget _lama(List<ProductData> produk, List<StockCardItemData> mutasi,
      Set<String> idPaket) {
    final terakhir = <String, DateTime?>{};
    for (final p in produk) {
      if (!idPaket.contains(p.id)) terakhir[p.id] = null;
    }
    for (final e in mutasi) {
      if (e.mutation.type != 'opname') continue;
      if (!terakhir.containsKey(e.product.id)) continue;
      final ada = terakhir[e.product.id];
      if (ada == null || e.mutation.date.isAfter(ada)) {
        terakhir[e.product.id] = e.mutation.date;
      }
    }
    final byId = {for (final p in produk) p.id: p};
    final urut = urutLamaTidakDiopname(terakhir);
    if (urut.isEmpty) {
      return const Center(child: Text('Belum ada barang untuk diopname'));
    }
    final sekarang = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: urut.length,
      itemBuilder: (context, i) {
        final p = byId[urut[i]]!;
        final tgl = terakhir[p.id];
        final hari = hariSejakOpname(tgl, sekarang);
        return Card(
          child: ListTile(
            leading: Icon(Icons.alarm_rounded,
                color:
                    tgl == null ? Colors.red.shade700 : Colors.orange.shade800),
            title: Text(p.name,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(
              '${p.code ?? '-'} • Rak ${p.rackLocation ?? '-'} • '
              'Stok ${teksAngkaOpname(p.stock)} ${p.unit}\n'
              '${tgl == null ? 'Belum pernah diopname' : 'Terakhir ${tgl.toString().substring(0, 16)} • $hari hari lalu'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              _tab = 'sesi';
              _cariC.text = p.code ?? p.name;
            }),
          ),
        );
      },
    );
  }
}

/// [RETUR] Log retur barang ini + form tambah retur satu jenis.
/// Harga kosong = hanya mutasi stok. Harga terisi = stok + uang
/// (piutang/hutang/kas/laba) lewat ReturDao satu transaksi.
class _SheetRetur extends StatefulWidget {
  final LocalDatabase db;
  final ProductData produk;
  final String jenis;
  const _SheetRetur(
      {required this.db, required this.produk, required this.jenis});
  @override
  State<_SheetRetur> createState() => _SheetReturState();
}

class _SheetReturState extends State<_SheetRetur> {
  final _qtyC = TextEditingController();
  final _hargaC = TextEditingController();
  final _pihakC = TextEditingController();
  final _fakturC = TextEditingController();
  final _catatanC = TextEditingController();
  List<String> _namaPihak = const [];
  bool _sibuk = false;

  bool get _toko => widget.jenis == JenisRetur.toko;
  bool get _supplier => widget.jenis == JenisRetur.supplier;
  bool get _berpihak => _toko || _supplier;

  @override
  void initState() {
    super.initState();
    _muatPihak();
  }

  Future<void> _muatPihak() async {
    final nama = _toko
        ? (await widget.db.select(widget.db.customers).get())
            .map((c) => c.name)
            .toList()
        : _supplier
            ? (await widget.db.select(widget.db.suppliers).get())
                .map((c) => c.name)
                .toList()
            : const <String>[];
    if (mounted) setState(() => _namaPihak = nama);
  }

  @override
  void dispose() {
    for (final c in [_qtyC, _hargaC, _pihakC, _fakturC, _catatanC]) {
      c.dispose();
    }
    super.dispose();
  }

  void _pesan(String teks, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(teks),
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF00A65A),
    ));
  }

  Future<void> _simpan() async {
    final qty =
        double.tryParse(_qtyC.text.trim().replaceAll(',', '.')) ?? 0;
    if (qty <= 0) {
      _pesan('Qty harus lebih dari 0', error: true);
      return;
    }
    final harga =
        _hargaC.text.trim().isEmpty ? null : parseRupiah(_hargaC.text);
    setState(() => _sibuk = true);
    try {
      final hasil = await widget.db.returDao.catatRetur(
        productId: widget.produk.id,
        jenis: widget.jenis,
        qty: qty,
        harga: harga,
        customerName: _toko ? _pihakC.text : null,
        supplierName: _supplier ? _pihakC.text : null,
        invoiceNo: _berpihak ? _fakturC.text : null,
        notes: _catatanC.text,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(hasil),
        backgroundColor: const Color(0xFF00A65A),
      ));
    } catch (e) {
      _pesan('$e'.replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  String _tgl(DateTime t) =>
      '${t.day}/${t.month}/${t.year} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  Widget _field(TextEditingController c, String label,
          {bool uang = false, bool angka = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          keyboardType: uang || angka
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          inputFormatters: uang ? [RupiahInputFormatter()] : null,
          decoration: InputDecoration(
            labelText: label,
            prefixText: uang ? 'Rp ' : null,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.produk;
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${JenisRetur.label(widget.jenis)} • ${p.name}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                Text(
                    'Stok ${teksAngkaOpname(p.stock)} ${p.unit} • HPP ${formatRupiah(p.buyPrice)}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
                const SizedBox(height: 10),
                FutureBuilder<List<ReturData>>(
                  future:
                      widget.db.returDao.getRetur(p.id, jenis: widget.jenis),
                  builder: (ctx, snap) {
                    final log = snap.data ?? const <ReturData>[];
                    if (log.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text('Belum ada log.',
                            style: TextStyle(color: Colors.grey)),
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 180),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: log.length,
                        itemBuilder: (c, i) {
                          final r = log[i];
                          final pihak = r.customerName ?? r.supplierName;
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                                '${_tgl(r.date)} • x${teksAngkaOpname(r.qty)} ${p.unit}'
                                '${r.harga == null ? '' : ' @ ${formatRupiah(r.harga!)}'}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text(
                                [
                                  if (pihak != null) pihak,
                                  if (r.invoiceNo != null) r.invoiceNo!,
                                  if (r.notes != null) r.notes!,
                                ].join(' • '),
                                style: const TextStyle(fontSize: 12)),
                          );
                        },
                      ),
                    );
                  },
                ),
                const Divider(),
                Row(children: [
                  Expanded(
                      child: _field(_qtyC, 'Qty (${p.unit})', angka: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child:
                          _field(_hargaC, 'Harga (opsional)', uang: true)),
                ]),
                if (_berpihak) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Autocomplete<String>(
                      optionsBuilder: (v) {
                        final q = v.text.trim().toLowerCase();
                        if (q.isEmpty) return const Iterable<String>.empty();
                        return _namaPihak
                            .where((n) => n.toLowerCase().contains(q));
                      },
                      onSelected: (n) => _pihakC.text = n,
                      fieldViewBuilder: (ctx, ctrl, fokus, onSubmit) =>
                          TextField(
                        controller: ctrl,
                        focusNode: fokus,
                        onChanged: (v) => _pihakC.text = v,
                        decoration: InputDecoration(
                          labelText:
                              _toko ? 'Customer (opsional)' : 'Supplier (opsional)',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ),
                  _field(_fakturC, 'No Faktur (opsional)'),
                ],
                _field(_catatanC, 'Catatan (opsional)'),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orange.shade800,
                        foregroundColor: Colors.white),
                    onPressed: _sibuk ? null : _simpan,
                    child: Text(
                        _sibuk
                            ? 'MENYIMPAN...'
                            : 'SIMPAN ${JenisRetur.label(widget.jenis).toUpperCase()}',
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ]),
        ),
      ),
    );
  }
}
