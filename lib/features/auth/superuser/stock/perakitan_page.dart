import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import '../../../../core/database/local_database.dart';
import '../../../../core/database/daos/paket_rakit_dao.dart';
import '../../../../core/database/daos/stock_mutation_dao.dart';
import '../../../../core/utils/auto_persen.dart';
import '../../../../core/utils/format_rupiah.dart';
import '../../../../core/utils/paket_rakit.dart';
import 'persediaan_stock_barang.dart';

/// [PAKET-RAKIT] Tile Perakitan / Produksi: daftar paket + editor resep.
/// Paket = item master biasa (kode sendiri, harga jual + tier) + resep
/// tersimpan. Stok paket tidak dicatat sendiri; jual/kulak paket
/// menggerakkan stok item isinya. Rakit manual lama tetap ada sebagai
/// opsi terpisah di bawah.
class PerakitanPage extends ConsumerWidget {
  const PerakitanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    final produkAsync = ref.watch(allProductsStreamProvider);
    return Scaffold(
      appBar: AppBar(
          title: const Text('Perakitan / Produksi - Paket Rakit'),
          backgroundColor: Colors.purple.shade700,
          foregroundColor: Colors.white),
      body: produkAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => Center(child: Text('Error DB: $e')),
        data: (semua) => FutureBuilder<Map<String, InfoPaket>>(
          future: db.paketRakitDao.infoSemuaPaket(semua),
          builder: (ctx, snap) {
            final info = snap.data ?? const <String, InfoPaket>{};
            final paket = semua.where((p) => info.containsKey(p.id)).toList()
              ..sort((a, b) =>
                  a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            return ListView(padding: const EdgeInsets.all(16), children: [
              const Text(
                'Paket berisi banyak item. Jual atau kulak paket, stok item isinya bergerak otomatis per resep. HPP paket = HPP resep bahan.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purple.shade700,
                      foregroundColor: Colors.white),
                  icon: const Icon(Icons.add_box_rounded),
                  label: const Text('PAKET BARU',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const _EditorPaketPage())),
                ),
              ),
              const SizedBox(height: 16),
              if (paket.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text('Belum ada paket. Tekan PAKET BARU.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey)),
                )
              else
                for (final p in paket)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                          backgroundColor: Colors.purple.shade100,
                          child: Icon(Icons.precision_manufacturing_rounded,
                              color: Colors.purple.shade700)),
                      title: Text('${p.name}  [PAKET]',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          '${p.code ?? '-'} • ${info[p.id]!.teksBisaPaket} • '
                          'HPP resep ${formatRupiah(info[p.id]!.hppResep)} • '
                          'Jual ${formatRupiah(p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice)}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => _EditorPaketPage(edit: p))),
                    ),
                  ),
              const Divider(height: 36),
              OutlinedButton.icon(
                icon: const Icon(Icons.handyman_rounded),
                label: const Text('Rakit Manual Lama (sekali rakit)'),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const _RakitManualPage())),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// [PAKET-RAKIT] Editor satu paket: nama/kode/harga seperti barang
/// biasa + resep item isi. HPP tidak diketik, hasil hitung resep.
class _EditorPaketPage extends ConsumerStatefulWidget {
  final ProductData? edit;
  const _EditorPaketPage({this.edit});
  @override
  ConsumerState<_EditorPaketPage> createState() => _EditorPaketState();
}

class _BarisBahan {
  final ProductData produk;
  final TextEditingController qtyC;
  _BarisBahan(this.produk, double qty)
      : qtyC = TextEditingController(
            text: qty == qty.roundToDouble()
                ? qty.toInt().toString()
                : qty.toString().replaceAll('.', ','));
}

class _EditorPaketState extends ConsumerState<_EditorPaketPage> {
  final _namaC = TextEditingController();
  final _kodeC = TextEditingController();
  final _kategoriC = TextEditingController(text: 'Umum');
  final _umumC = TextEditingController();
  final _t1C = TextEditingController();
  final _t2C = TextEditingController();
  final _t3C = TextEditingController();
  // [BEP-PAKET] x pada BEP = HPP resep x (110 - x)%, 0..10.
  final _kurangC = TextEditingController(text: '5');
  // Harga yang diketik manual tidak ditimpa saran otomatis.
  final Set<TextEditingController> _hargaManual = {};
  final List<_BarisBahan> _bahan = [];
  Set<String> _idPaketLain = const {};
  List<ProductData> _semuaProduk = const [];
  bool _sibuk = false;
  bool _dimuat = false;

  LocalDatabase get _db => ref.read(localDatabaseProvider);

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _namaC.text = e.name;
      _kodeC.text = e.code ?? '';
      _kategoriC.text = e.categoryId;
      _umumC.text = teksRupiahInput(
          e.sellPriceGeneral > 0 ? e.sellPriceGeneral : e.sellPrice);
      _t1C.text = teksRupiahInput(e.sellPriceTier1);
      _t2C.text = teksRupiahInput(e.sellPriceTier2);
      _t3C.text = teksRupiahInput(e.sellPriceTier3);
      _kurangC.text = e.bepPaketMinusPersen == e.bepPaketMinusPersen.roundToDouble()
          ? e.bepPaketMinusPersen.toInt().toString()
          : e.bepPaketMinusPersen.toString().replaceAll('.', ',');
      // Harga tersimpan = manual, tidak ditimpa saran.
      for (final c in [_umumC, _t1C, _t2C, _t3C]) {
        if (c.text.isNotEmpty) _hargaManual.add(c);
      }
    } else {
      _kodeC.text = 'PKT-';
    }
    _muat();
  }

  Future<void> _muat() async {
    final semua = await _db.productDao.getAllProducts();
    final idPaket = await _db.paketRakitDao.semuaIdPaket();
    if (widget.edit != null) {
      final resep = await _db.paketRakitDao.resepPaket(widget.edit!.id);
      for (final b in resep) {
        final p = await _db.productDao.getProductById(b.productId);
        if (p != null) _bahan.add(_BarisBahan(p, b.qtyPerPaket));
      }
    }
    if (!mounted) return;
    _terapkanSaran();
    setState(() {
      _semuaProduk = semua.where((p) => p.statusActive == 'aktif').toList();
      _idPaketLain = idPaket;
      _dimuat = true;
    });
  }

  @override
  void dispose() {
    for (final c in [_namaC, _kodeC, _kategoriC, _umumC, _t1C, _t2C, _t3C, _kurangC]) {
      c.dispose();
    }
    for (final b in _bahan) {
      b.qtyC.dispose();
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

  double _qty(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

  List<BahanPaket> get _bahanPaket => [
        for (final b in _bahan)
          BahanPaket(
            productId: b.produk.id,
            nama: b.produk.name,
            satuan: b.produk.unit,
            qtyPerPaket: _qty(b.qtyC),
            hppMa: b.produk.buyPrice,
            stok: b.produk.stock,
            minStock: b.produk.minStock,
            hargaJualSatuan: b.produk.sellPriceGeneral > 0
                ? b.produk.sellPriceGeneral
                : b.produk.sellPrice,
          ),
      ];

  double get _kurangPersen =>
      double.tryParse(_kurangC.text.trim().replaceAll(',', '.')) ?? 5;

  double get _bepKini => bepPaket(hppResepPaket(_bahanPaket), _kurangPersen);

  /// [BEP-PAKET] Isi saran harga ke kolom yang belum diketik manual.
  /// Dipanggil tiap resep atau -?% berubah; harga manual utuh.
  void _terapkanSaran() {
    final bahan = _bahanPaket;
    final saran = hitungSaranHargaPaket(
      hppResep: hppResepPaket(bahan),
      kurangPersen: _kurangPersen,
      totalSatuan: totalSatuanPaket(bahan),
    );
    if (saran == null) return;
    void isi(TextEditingController c, double v) {
      if (!_hargaManual.contains(c)) c.text = teksRupiahInput(v);
    }

    isi(_umumC, saran.normal);
    isi(_t1C, saran.tier1);
    isi(_t2C, saran.tier2);
    isi(_t3C, saran.tier3);
  }

  Widget _fieldUang(TextEditingController c, String label) {
    final nilai = parseRupiah(c.text);
    final bawahBep = _bepKini > 0 && nilai > 0 && nilai < _bepKini;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [RupiahInputFormatter()],
        onChanged: (v) => setState(() {
          if (v.trim().isEmpty) {
            _hargaManual.remove(c);
          } else {
            _hargaManual.add(c);
          }
        }),
        style: bawahBep
            ? TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.bold)
            : null,
        decoration: InputDecoration(
            labelText: label,
            prefixText: 'Rp ',
            border: const OutlineInputBorder(),
            isDense: true,
            errorText: bawahBep ? 'di bawah BEP' : null),
      ),
    );
  }

  Widget _fieldTeks(TextEditingController c, String label, {String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              border: const OutlineInputBorder(),
              isDense: true),
        ),
      );

  Future<void> _simpan() async {
    final nama = _namaC.text.trim();
    if (nama.isEmpty) {
      _pesan('Nama paket wajib diisi', error: true);
      return;
    }
    if (_bahan.isEmpty) {
      _pesan('Resep masih kosong, tambah item isi dulu', error: true);
      return;
    }
    for (final b in _bahan) {
      if (_qty(b.qtyC) <= 0) {
        _pesan('Qty ${b.produk.name} per paket harus lebih dari 0',
            error: true);
        return;
      }
    }
    final kurang = _kurangPersen;
    if (kurang < 0 || kurang > 10) {
      _pesan('BEP -?% harus 0 sampai 10', error: true);
      return;
    }
    // [BEP-PAKET] Harga paket tidak boleh di bawah BEP paket.
    final bep = _bepKini;
    if (bep > 0) {
      final umumCek = parseRupiah(_umumC.text);
      double tierCek(TextEditingController c) {
        final v = parseRupiah(c.text);
        return v > 0 ? v : umumCek;
      }

      final hargaCek = <String, double>{
        'TB Level 3': umumCek,
        'TB Level 2': tierCek(_t1C),
        'TB Level 1': tierCek(_t2C),
        'TB Top Level': tierCek(_t3C),
      };
      for (final e in hargaCek.entries) {
        if (e.value < bep) {
          _pesan(
              'Harga ${e.key} ${formatRupiah(e.value)} di bawah BEP paket ${formatRupiah(bep)}',
              error: true);
          return;
        }
      }
    }
    var kode = _kodeC.text.trim();
    if (kode.isEmpty || kode == 'PKT-') {
      kode = 'PKT-${DateTime.now().millisecondsSinceEpoch % 100000}';
    }
    final sama = await _db.productDao.getByCode(kode);
    if (sama != null && sama.id != widget.edit?.id) {
      _pesan('Kode $kode sudah dipakai barang lain', error: true);
      return;
    }
    final umum = parseRupiah(_umumC.text);
    double tier(TextEditingController c) {
      final v = parseRupiah(c.text);
      return v > 0 ? v : umum;
    }

    setState(() => _sibuk = true);
    try {
      final String id;
      if (widget.edit == null) {
        // Jalur lama persis form manual: master stok 0 dulu.
        id = await _db.productDao.createProductQuick(
          name: nama,
          code: kode,
          stock: 0,
          buyPrice: 0,
          categoryId:
              _kategoriC.text.trim().isEmpty ? 'Umum' : _kategoriC.text.trim(),
        );
      } else {
        id = widget.edit!.id;
      }
      await (_db.update(_db.products)..where((t) => t.id.equals(id))).write(
        ProductsCompanion(
          name: Value(nama),
          shortName: Value(nama),
          code: Value(kode),
          categoryId: Value(
              _kategoriC.text.trim().isEmpty ? 'Umum' : _kategoriC.text.trim()),
          unit: const Value('paket'),
          sellPriceGeneral: Value(umum),
          sellPrice: Value(umum),
          sellPriceTier1: Value(tier(_t1C)),
          sellPriceTier2: Value(tier(_t2C)),
          sellPriceTier3: Value(tier(_t3C)),
          bepPaketMinusPersen: Value(kurang),
          updatedAt: Value(DateTime.now()),
          isSynced: const Value(false),
        ),
      );
      // Resep disimpan + HPP baris paket disinkronkan ke HPP resep.
      await _db.paketRakitDao
          .simpanResep(id, [for (final b in _bahan) (b.produk.id, _qty(b.qtyC))]);
      await _db.auditLogDao.catat(userId: 'owner-01', aksi: 'BEP_PAKET', judul: 'Paket $nama BEP -$kurang%', deskripsi: 'Harga umum $umum', referensi: id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text('Paket $nama tersimpan'),
        backgroundColor: const Color(0xFF00A65A),
      ));
    } catch (e) {
      _pesan('Gagal: $e', error: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _hapusResep() async {
    final e = widget.edit;
    if (e == null) return;
    await _db.paketRakitDao.hapusResep(e.id);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(SnackBar(
      content: Text('${e.name} kembali jadi barang biasa'),
      backgroundColor: const Color(0xFF00A65A),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final bahan = _bahanPaket;
    final hpp = hppResepPaket(bahan);
    final bisa = bisaBerapaPaket(bahan);
    final teksPembatas = teksBahanPembatasPaket(bahan);
    final umum = parseRupiah(_umumC.text);
    String persen(double jual) =>
        jual > 0 && hpp > 0 ? teksPersen(marginPersen(jual, hpp)) : '-';
    double tierAtauUmum(TextEditingController c) {
      final v = parseRupiah(c.text);
      return v > 0 ? v : umum;
    }

    return Scaffold(
      appBar: AppBar(
          title: Text(widget.edit == null ? 'Paket Baru' : 'Edit Paket'),
          backgroundColor: Colors.purple.shade700,
          foregroundColor: Colors.white),
      body: !_dimuat
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              _fieldTeks(_namaC, 'Nama Paket *', hint: 'mis. Paket Kanal'),
              _fieldTeks(_kodeC, 'Kode Paket', hint: 'disarankan awalan PKT-'),
              _fieldTeks(_kategoriC, 'Kategori'),
              _fieldUang(_umumC, 'Harga TB Level 3'),
              _fieldUang(_t1C, 'Harga TB Level 2 (kosong = ikut TB Level 3)'),
              _fieldUang(_t2C, 'Harga TB Level 1 (kosong = ikut TB Level 3)'),
              _fieldUang(_t3C, 'Harga TB Top Level (kosong = ikut TB Level 3)'),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(
                  controller: _kurangC,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(_terapkanSaran),
                  decoration: const InputDecoration(
                      labelText: 'BEP -?% (0-10)',
                      suffixText: '%',
                      border: OutlineInputBorder(),
                      isDense: true),
                ),
              ),
              const Divider(height: 28),
              const Text('Resep Item Isi (per 1 paket)',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Autocomplete<ProductData>(
                displayStringForOption: (p) => '${p.name} (${p.code ?? '-'})',
                optionsBuilder: (v) {
                  final q = v.text.trim().toLowerCase();
                  if (q.isEmpty) return const Iterable<ProductData>.empty();
                  return _semuaProduk.where((p) =>
                      p.id != widget.edit?.id &&
                      !_idPaketLain.contains(p.id) &&
                      !_bahan.any((b) => b.produk.id == p.id) &&
                      (p.name.toLowerCase().contains(q) ||
                          (p.code ?? '').toLowerCase().contains(q)));
                },
                onSelected: (p) {
                  // [STOK-NIPIS] Barang nipis tidak bisa jadi bahan
                  // paket baru; bahan lama di resep tidak dibuang.
                  if (p.stock <= p.minStock) {
                    _pesan(
                        '${p.name} stok nipis, sisa ${teksAngkaPaket(p.stock)} ${p.unit} (minimum ${teksAngkaPaket(p.minStock)} ${p.unit}), tidak bisa jadi bahan paket',
                        error: true);
                    return;
                  }
                  setState(() {
                    _bahan.add(_BarisBahan(p, 1));
                    _terapkanSaran();
                  });
                },
                optionsViewBuilder: (ctx, onSelected, options) => Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: 260,
                        maxWidth: MediaQuery.of(ctx).size.width - 32,
                      ),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        itemCount: options.length,
                        itemBuilder: (c, i) {
                          final p = options.elementAt(i);
                          return ListTile(
                            dense: true,
                            title: Text('${p.name} (${p.code ?? '-'})'),
                            subtitle: Text(
                                'Stok ${teksAngkaPaket(p.stock)} ${p.unit}${p.stock <= p.minStock ? ' • Stok Nipis' : ''} • '
                                'HPP ${formatRupiah(p.buyPrice)}',
                                style: p.stock <= p.minStock
                                    ? TextStyle(
                                        color: Colors.red.shade700,
                                        fontWeight: FontWeight.bold)
                                    : null),
                            onTap: () => onSelected(p),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                fieldViewBuilder: (ctx, ctrl, fokus, onSubmit) => TextField(
                  controller: ctrl,
                  focusNode: fokus,
                  decoration: const InputDecoration(
                    labelText: 'Tambah bahan: ketik nama / kode barang',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_bahan.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Belum ada bahan. Cari barang di atas.',
                      style: TextStyle(color: Colors.grey)),
                )
              else
                for (var i = 0; i < _bahan.length; i++)
                  Card(
                    child: ListTile(
                      title: Text(_bahan[i].produk.name,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                          'Stok ${teksAngkaPaket(_bahan[i].produk.stock)} ${_bahan[i].produk.unit}${_bahan[i].produk.stock <= _bahan[i].produk.minStock ? ' • Stok Nipis' : ''} • '
                          'HPP ${formatRupiah(_bahan[i].produk.buyPrice)}',
                          style: _bahan[i].produk.stock <=
                                  _bahan[i].produk.minStock
                              ? TextStyle(
                                  color: Colors.red.shade700,
                                  fontWeight: FontWeight.bold)
                              : null),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(
                          width: 76,
                          child: TextField(
                            controller: _bahan[i].qtyC,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                    decimal: true),
                            onChanged: (_) => setState(_terapkanSaran),
                            decoration: InputDecoration(
                                labelText: 'Qty/${_bahan[i].produk.unit}',
                                isDense: true,
                                border: const OutlineInputBorder()),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.red),
                          onPressed: () => setState(() {
                            _bahan[i].qtyC.dispose();
                            _bahan.removeAt(i);
                            _terapkanSaran();
                          }),
                        ),
                      ]),
                    ),
                  ),
              const SizedBox(height: 12),
              Card(
                color: Colors.purple.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('HPP resep: ${formatRupiah(hpp)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 15)),
                        Text('Bisa $bisa paket dari stok bahan sekarang${teksPembatas.isEmpty ? '' : ', $teksPembatas'}'),
                        if (hpp > 0) ...[
                          Text(
                            'BEP paket ${formatRupiah(_bepKini)} • '
                            'Total beli satuan ${formatRupiah(totalSatuanPaket(bahan))}'
                            '${totalSatuanPaket(bahan) > umum && umum > 0 ? ' • Hemat ${formatRupiah(totalSatuanPaket(bahan) - umum)}' : ''}',
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Margin TB Level 3 ${persen(umum)} • TB Level 2 ${persen(tierAtauUmum(_t1C))} • '
                            'TB Level 1 ${persen(tierAtauUmum(_t2C))} • '
                            'TB Top Level ${persen(tierAtauUmum(_t3C))}',
                            style: TextStyle(
                                fontSize: 12,
                                color: umum > 0 && umum < _bepKini
                                    ? Colors.red.shade700
                                    : Colors.grey.shade700,
                                fontWeight: umum > 0 && umum < _bepKini
                                    ? FontWeight.bold
                                    : FontWeight.normal),
                          ),
                        ],
                      ]),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purple.shade700,
                      foregroundColor: Colors.white),
                  onPressed: _sibuk ? null : _simpan,
                  child: Text(_sibuk ? 'MENYIMPAN...' : 'SIMPAN PAKET',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              if (widget.edit != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.link_off_rounded, color: Colors.red),
                  label: const Text('Hapus Resep (jadi barang biasa)',
                      style: TextStyle(color: Colors.red)),
                  onPressed: _sibuk ? null : _hapusResep,
                ),
              ],
            ]),
    );
  }
}

/// Rakit manual lama: sekali rakit, bahan keluar, barang jadi masuk.
/// Dipertahankan apa adanya; paket tidak boleh jadi barang jadi/bahan
/// di sini karena stok paket hidup di item isinya.
class _RakitManualPage extends ConsumerStatefulWidget {
  const _RakitManualPage();
  @override
  ConsumerState<_RakitManualPage> createState() => _RakitManualState();
}

class _RakitManualState extends ConsumerState<_RakitManualPage> {
  String? jadiId;
  String? jadiName;
  ProductData? jadiProduk;
  final jadiQtyC = TextEditingController(text: '1');
  List<Map<String, dynamic>> bahan = [];

  @override
  void dispose() {
    jadiQtyC.dispose();
    super.dispose();
  }

  Future<ProductData?> _getProduct(String id) async {
    return await ref.read(localDatabaseProvider).productDao.getProductById(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Perakitan - HPP Otomatis')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ElevatedButton(
            onPressed: () async {
              final id = await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          const PersediaanStockBarangPage(isPickMode: true)));
              if (id != null) {
                final p = await _getProduct(id);
                if (mounted) {
                  setState(() {
                    jadiId = id;
                    jadiName = p?.name;
                    jadiProduk = p;
                  });
                }
              }
            },
            child: Text(jadiName == null
                ? 'Pilih Barang Jadi'
                : 'Jadi: $jadiName • Stok ${teksAngkaPaket(jadiProduk?.stock ?? 0)} ${jadiProduk?.unit ?? ''}')),
        const SizedBox(height: 12),
        TextField(
            controller: jadiQtyC,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
                labelText: 'Qty Jadi', border: OutlineInputBorder()),
            keyboardType: TextInputType.number),
        const Divider(height: 30),
        Row(children: [
          const Text('Bahan Baku',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const Spacer(),
          IconButton(
              icon: const Icon(Icons.add_circle, color: Colors.green),
              onPressed: () async {
                final id = await Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            const PersediaanStockBarangPage(isPickMode: true)));
                if (id != null) {
                  final p = await _getProduct(id);
                  final qtyC = TextEditingController(text: '1');
                  if (!mounted) return;
                  final ok = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                            title: Text('Qty Bahan ${p?.name}'),
                            content: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                      'Stok saat ini: ${teksAngkaPaket(p?.stock ?? 0)} ${p?.unit ?? ''}'),
                                  const SizedBox(height: 12),
                                  TextField(
                                      controller: qtyC,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                          labelText: 'Qty per 1 jadi',
                                          border: OutlineInputBorder())),
                                ]),
                            actions: [
                              TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Batal')),
                              ElevatedButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Tambah'))
                            ],
                          ));
                  if (ok == true && mounted) {
                    setState(() => bahan.add({
                          'productId': id,
                          'name': p?.name,
                          'qty': double.tryParse(qtyC.text) ?? 1,
                          'stock': p?.stock ?? 0,
                          'unit': p?.unit ?? '',
                          'allowMinus': p?.allowMinusStock ?? false,
                        }));
                  }
                }
              })
        ]),
        ...bahan.map((b) {
          final qtyPerJadi = (b['qty'] as num?)?.toDouble() ?? 0;
          final qtyJadi = double.tryParse(jadiQtyC.text) ?? 0;
          final butuh = qtyPerJadi * qtyJadi;
          final stok = (b['stock'] as num?)?.toDouble() ?? 0;
          final satuan = (b['unit'] as String?) ?? '';
          final kurang = butuh > stok && b['allowMinus'] != true;
          return Card(
            child: ListTile(
              title: Text(b['name'] ?? ''),
              subtitle: Text(
                'Qty: ${teksAngkaPaket(qtyPerJadi)} per jadi • '
                'Stok ${teksAngkaPaket(stok)} $satuan • '
                'Butuh ${teksAngkaPaket(butuh)} $satuan'
                '${kurang ? ' • stok kurang' : ''}',
                style: kurang
                    ? TextStyle(
                        color: Colors.red.shade700,
                        fontWeight: FontWeight.bold)
                    : null,
              ),
              trailing: IconButton(
                  icon: const Icon(Icons.delete, color: Colors.red),
                  onPressed: () => setState(() => bahan.remove(b))),
            ),
          );
        }),
        const SizedBox(height: 20),
        SizedBox(
            height: 50,
            child: ElevatedButton(
                style:
                    ElevatedButton.styleFrom(backgroundColor: Colors.purple),
                onPressed: () async {
                  if (jadiId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Pilih barang jadi dulu')));
                    return;
                  }
                  if (bahan.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Bahan masih kosong')));
                    return;
                  }
                  final qtyJadi = double.tryParse(jadiQtyC.text) ?? 0;
                  if (qtyJadi <= 0) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Qty jadi harus >0')));
                    return;
                  }
                  try {
                    // [PAKET-RAKIT] Paket tidak dirakit manual: stoknya
                    // hidup di item isi, bergerak lewat jual/kulak faktur.
                    final db = ref.read(localDatabaseProvider);
                    final adaPaket = await db.paketRakitDao.apakahPaket(jadiId!) ||
                        (await Future.wait(bahan.map((e) => db.paketRakitDao
                                .apakahPaket(e['productId'] as String))))
                            .any((x) => x);
                    if (adaPaket) {
                      throw Exception(
                          'Ada paket di pilihan; paket tidak dirakit manual, jual/kulak lewat faktur');
                    }
                    await db.stockMutationDao.eksekusiPerakitanProduk(
                        finishedProductId: jadiId!,
                        finishedQtyToProduce: qtyJadi,
                        materials: bahan
                            .map((e) => AssemblyMaterialItem(
                                rawProductId: e['productId'] as String,
                                quantityRequiredPerUnit: (e['qty'] as double)))
                            .toList(),
                        userId: 'owner-01',
                        notes: 'Rakit ${bahan.length} bahan');
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content:
                              Text('Rakit OK - HPP jadi = total HPP bahan')));
                      Navigator.pop(context);
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('Gagal: $e')));
                    }
                  }
                },
                child: const Text('RAKIT SEKARANG',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold)))),
      ]),
    );
  }
}
