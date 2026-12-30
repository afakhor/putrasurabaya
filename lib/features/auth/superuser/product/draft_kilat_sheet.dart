// [DRAFT-KILAT] Draft Kilat Putra Surabaya: hanya dua mode, Barang dan
// Mutasi Stok. Faktur Customer dan Supplier tidak masuk Draft Kilat,
// tetap di Kasir Terpadu.
// Mode Barang bentuknya sama persis form Kasir Terpadu, bedanya
// auto-suggestion: nama dari katalog, kode dobel diperingatkan saat
// mengetik, satuan dan rak dari data yang sudah ada, ejaan disamakan,
// kategori satu daftar bersama. Simpan jalur lama persis form manual
// (createProductQuick stok 0 + harga/satuan/minStok di baris sama +
// stok awal lewat mutasi masuk). Edit memperbarui baris yang sama,
// varian/satuan/resep lama tidak disentuh.
// Mode Mutasi Stok koreksi manual owner: alasan wajib, tercatat audit
// lewat stockMutationDao lama, stok minus ditolak. Mutasi otomatis
// kulak/jual/retur opname tidak berubah.
import 'package:flutter/material.dart';
import 'package:drift/drift.dart' hide Column;
import '../../../../core/database/local_database.dart';
import '../../../../core/utils/auto_persen.dart';
import '../../../../core/utils/format_rupiah.dart';
import '../../../../core/utils/kategori_barang.dart';

/// Buka Draft Kilat. [edit] terisi = edit barang yang sudah ada.
Future<void> bukaDraftKilat(BuildContext context, LocalDatabase db,
    {ProductData? edit}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _DraftKilatSheet(db: db, edit: edit),
    ),
  );
}

enum _ModeKilat { barang, mutasi }

class _DraftKilatSheet extends StatefulWidget {
  final LocalDatabase db;
  final ProductData? edit;
  const _DraftKilatSheet({required this.db, this.edit});
  @override
  State<_DraftKilatSheet> createState() => _DraftKilatSheetState();
}

class _DraftKilatSheetState extends State<_DraftKilatSheet> {
  _ModeKilat _mode = _ModeKilat.barang;
  bool _sibuk = false;

  // Katalog untuk auto-suggestion, dimuat sekali saat sheet dibuka.
  List<ProductData> _katalog = const [];
  List<String> _satuanAda = const [];
  List<String> _rakAda = const [];

  // --- Mode Barang (sama persis form Kasir Terpadu) ---
  final _namaC = TextEditingController();
  final _kodeC = TextEditingController();
  final _satuanC = TextEditingController(text: 'Pcs');
  final _rakC = TextEditingController();
  final _hppC = TextEditingController();
  final _jualUmumC = TextEditingController();
  final _jualT1C = TextEditingController();
  final _jualT2C = TextEditingController();
  final _jualT3C = TextEditingController();
  final _stokAwalC = TextEditingController(text: '0');
  final _minStokC = TextEditingController(text: '5');
  String _kategori = 'Perkakas Tangan';

  // --- Mode Mutasi Stok ---
  final _cariMutasiC = TextEditingController();
  ProductData? _barangMutasi;
  String _jenisMutasi = 'keluar'; // masuk | keluar
  final _qtyMutasiC = TextEditingController();
  final _alasanC = TextEditingController();
  static const _alasanChip = [
    'Rusak',
    'Hilang',
    'Ketemu',
    'Dipakai toko',
    'Koreksi',
  ];

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _namaC.text = e.name;
      _kodeC.text = e.code ?? '';
      _satuanC.text = e.unit;
      _rakC.text = e.rackLocation ?? '';
      _kategori = e.categoryId;
      _hppC.text = teksRupiahInput(e.buyPrice);
      final umum = e.sellPriceGeneral > 0 ? e.sellPriceGeneral : e.sellPrice;
      _jualUmumC.text = teksRupiahInput(umum);
      String tier(double t) =>
          (t > 0 && t != umum) ? teksRupiahInput(t) : '';
      _jualT1C.text = tier(e.sellPriceTier1);
      _jualT2C.text = tier(e.sellPriceTier2);
      _jualT3C.text = tier(e.sellPriceTier3);
      _stokAwalC.text = _teksQty(e.stock);
      _minStokC.text = _teksQty(e.minStock);
    }
    _muatKatalog();
  }

  Future<void> _muatKatalog() async {
    final db = widget.db;
    final semua = await db.select(db.products).get();
    final units = await db.select(db.productUnits).get();
    if (!mounted) return;
    final satuan = <String>{};
    for (final p in semua) {
      if (p.unit.trim().isNotEmpty) satuan.add(p.unit.trim());
    }
    for (final u in units) {
      if (u.unitName.trim().isNotEmpty) satuan.add(u.unitName.trim());
    }
    final rak = <String>{};
    for (final p in semua) {
      final r = (p.rackLocation ?? '').trim();
      if (r.isNotEmpty) rak.add(r);
    }
    setState(() {
      _katalog = semua;
      _satuanAda = satuan.toList()..sort();
      _rakAda = rak.toList()..sort();
    });
  }

  @override
  void dispose() {
    for (final c in [
      _namaC, _kodeC, _satuanC, _rakC, _hppC, _jualUmumC, _jualT1C,
      _jualT2C, _jualT3C, _stokAwalC, _minStokC, _cariMutasiC,
      _qtyMutasiC, _alasanC,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _teksQty(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : '$v'.replaceAll('.', ',');

  double _qty(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll('.', '').replaceAll(',', '.')) ??
      0;

  void _pesan(String teks, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(teks),
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF00A65A),
    ));
  }

  /// Ejaan disamakan dengan data yang sudah ada (huruf besar/kecil
  /// mengikuti yang lama), supaya tidak lahir satuan/rak dobel ejaan.
  String _samakanEjaan(String teks, List<String> ada) {
    final t = teks.trim();
    for (final a in ada) {
      if (a.toLowerCase() == t.toLowerCase()) return a;
    }
    return t;
  }

  // ---------- auto-suggestion ----------
  List<ProductData> _saranNama(String ketik) {
    final k = ketik.trim().toLowerCase();
    if (k.isEmpty) return const [];
    return _katalog
        .where((p) =>
            p.id != widget.edit?.id && p.name.toLowerCase().contains(k))
        .take(8)
        .toList();
  }

  ProductData? get _kodeDobelan {
    final kode = _kodeC.text.trim().toLowerCase();
    if (kode.isEmpty) return null;
    for (final p in _katalog) {
      if (p.id != widget.edit?.id &&
          (p.code ?? '').trim().toLowerCase() == kode) {
        return p;
      }
    }
    return null;
  }

  bool get _namaPersisAda {
    final nama = _namaC.text.trim().toLowerCase();
    if (nama.isEmpty) return false;
    return _katalog.any(
        (p) => p.id != widget.edit?.id && p.name.trim().toLowerCase() == nama);
  }

  List<String> _saranTeks(String ketik, List<String> ada) {
    final k = ketik.trim().toLowerCase();
    if (k.isEmpty) return const [];
    return ada
        .where((a) => a.toLowerCase().contains(k) && a.toLowerCase() != k)
        .take(8)
        .toList();
  }

  Widget _stripSaran(List<Widget> chip) {
    if (chip.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(spacing: 6, runSpacing: 6, children: chip),
    );
  }

  Widget _chipSaran(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onPressed: onTap,
    );
  }

  Widget _chipPeringatan(String label) {
    return Chip(
      label: Text(label,
          style: TextStyle(fontSize: 12, color: Colors.red.shade700)),
      backgroundColor: Colors.red.shade50,
      side: BorderSide(color: Colors.red.shade200),
    );
  }

  // ---------- field ----------
  Widget _input(TextEditingController c, String label,
      {bool uang = false,
      bool angka = false,
      bool aktif = true,
      String? hint,
      ValueChanged<String>? onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        enabled: aktif,
        keyboardType: (uang || angka)
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: uang ? [RupiahInputFormatter()] : null,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixText: uang ? 'Rp ' : null,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onChanged: onChanged ?? (_) => setState(() {}),
      ),
    );
  }

  Widget _tombolSimpan(String label, VoidCallback aksi, {Color? warna}) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
            backgroundColor: warna ?? const Color(0xFF00A65A)),
        onPressed: _sibuk ? null : aksi,
        child: Text(_sibuk ? 'MENYIMPAN...' : label,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _barisAutoPersen() {
    final hpp = parseRupiah(_hppC.text);
    if (hpp <= 0) return const SizedBox.shrink();
    final umum = parseRupiah(_jualUmumC.text);
    double tier(TextEditingController c) {
      final v = parseRupiah(c.text);
      return v > 0 ? v : umum;
    }

    Widget persen(String label, double jual) {
      if (jual <= 0) return const SizedBox.shrink();
      final bawah = diBawahBep(jual, hpp);
      return Padding(
        padding: const EdgeInsets.only(right: 12, bottom: 4),
        child: Text(
          '$label ${teksPersen(marginPersen(jual, hpp))}'
          '${bawah ? ' • di bawah BEP' : ''}',
          style: TextStyle(
            fontSize: 11,
            fontWeight: bawah ? FontWeight.bold : FontWeight.normal,
            color: bawah ? Colors.red.shade700 : Colors.grey.shade700,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(children: [
        Padding(
          padding: const EdgeInsets.only(right: 12, bottom: 4),
          child: Text('BEP ${formatRupiah(bepDariHpp(hpp))}',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
        ),
        persen('Umum', umum),
        persen('TB Level 2', tier(_jualT1C)),
        persen('TB Level 1', tier(_jualT2C)),
        persen('TB Top Level', tier(_jualT3C)),
      ]),
    );
  }

  // ---------- mode Barang ----------
  List<Widget> _formBarang() {
    final edit = widget.edit;
    final kategoriItems = <String>[
      ...kategoriBarang,
      if (!kategoriBarang.contains(_kategori)) _kategori,
    ];
    final dobel = _kodeDobelan;
    return [
      _input(_namaC, 'Nama Barang *'),
      _stripSaran([
        if (_namaPersisAda) _chipPeringatan('Nama ini sudah ada di katalog'),
        for (final p in _saranNama(_namaC.text))
          _chipSaran(
            '${p.name} • ${formatRupiah(p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice)}/${p.unit}',
            () => setState(() => _namaC.text = p.name),
          ),
      ]),
      Row(children: [
        Expanded(
            child: _input(_kodeC, 'Kode / SKU', hint: 'Kosong = otomatis')),
        const SizedBox(width: 8),
        Expanded(child: _input(_satuanC, 'Satuan')),
      ]),
      _stripSaran([
        if (dobel != null)
          _chipPeringatan('${_kodeC.text.trim()} sudah ada: ${dobel.name}'),
        for (final s in _saranTeks(_satuanC.text, _satuanAda))
          _chipSaran(s, () => setState(() => _satuanC.text = s)),
      ]),
      Row(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              value: _kategori,
              isExpanded: true,
              decoration: const InputDecoration(
                  labelText: 'Kategori',
                  border: OutlineInputBorder(),
                  isDense: true),
              items: kategoriItems
                  .map((e) => DropdownMenuItem(
                      value: e,
                      child: Text(e,
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() => _kategori = v ?? _kategori),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: _input(_rakC, 'Rak')),
      ]),
      _stripSaran([
        for (final r in _saranTeks(_rakC.text, _rakAda))
          _chipSaran(r, () => setState(() => _rakC.text = r)),
      ]),
      Row(children: [
        Expanded(child: _input(_hppC, 'Harga Beli / HPP', uang: true)),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualUmumC, 'Jual Umum', uang: true)),
      ]),
      Row(children: [
        Expanded(child: _input(_jualT1C, 'Jual TB Level 2', uang: true)),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualT2C, 'Jual TB Level 1', uang: true)),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualT3C, 'Jual TB Top Level', uang: true)),
      ]),
      _barisAutoPersen(),
      Row(children: [
        Expanded(
            child: _input(_stokAwalC, edit == null ? 'Stok Awal' : 'Stok Sekarang',
                angka: true, aktif: edit == null)),
        const SizedBox(width: 8),
        Expanded(child: _input(_minStokC, 'Min Stok', angka: true)),
      ]),
      _tombolSimpan(edit == null ? 'SIMPAN BARANG' : 'UPDATE BARANG',
          _simpanBarang),
    ];
  }

  Future<void> _simpanBarang() async {
    final nama = _namaC.text.trim();
    if (nama.isEmpty) {
      _pesan('Nama barang wajib diisi', error: true);
      return;
    }
    final kode = _kodeC.text.trim();
    final db = widget.db;
    final edit = widget.edit;
    if (kode.isNotEmpty) {
      final sama = await db.productDao.getByCode(kode);
      if (sama != null && sama.id != edit?.id) {
        _pesan('Kode $kode sudah dipakai barang lain', error: true);
        return;
      }
    }
    final hpp = parseRupiah(_hppC.text);
    final umum = parseRupiah(_jualUmumC.text);
    double tier(TextEditingController c) {
      final v = parseRupiah(c.text);
      return v > 0 ? v : umum;
    }

    final satuan = _satuanC.text.trim().isEmpty
        ? 'Pcs'
        : _samakanEjaan(_satuanC.text, _satuanAda);
    final rak = _rakC.text.trim().isEmpty
        ? null
        : _samakanEjaan(_rakC.text, _rakAda);
    setState(() => _sibuk = true);
    try {
      if (edit == null) {
        // Jalur lama persis form manual Kasir Terpadu.
        final id = await db.productDao.createProductQuick(
          name: nama,
          code: kode.isEmpty ? null : kode,
          stock: 0,
          buyPrice: hpp,
          rackLocation: rak,
          categoryId: _kategori,
        );
        await (db.update(db.products)..where((t) => t.id.equals(id))).write(
          ProductsCompanion(
            sellPriceGeneral: Value(umum),
            sellPrice: Value(umum),
            sellPriceTier1: Value(tier(_jualT1C)),
            sellPriceTier2: Value(tier(_jualT2C)),
            sellPriceTier3: Value(tier(_jualT3C)),
            unit: Value(satuan),
            minStock: Value(_qty(_minStokC)),
            updatedAt: Value(DateTime.now()),
            isSynced: const Value(false),
          ),
        );
        final stokAwal = _qty(_stokAwalC);
        if (stokAwal > 0) {
          await db.stockMutationDao.catatItemMasuk(
            productId: id,
            qty: stokAwal,
            hargaBeli: hpp,
            refNo: 'AWAL-${DateTime.now().millisecondsSinceEpoch}',
            userId: 'owner-01',
            notes: 'Stok awal master barang',
            newRack: rak,
          );
        }
      } else {
        // Edit: baris yang sama. Stok, varian, satuan tambahan, dan
        // resep lama tidak disentuh.
        await (db.update(db.products)..where((t) => t.id.equals(edit.id)))
            .write(
          ProductsCompanion(
            name: Value(nama),
            shortName: Value(nama),
            code: Value(kode.isEmpty ? edit.code : kode),
            categoryId: Value(_kategori),
            unit: Value(satuan),
            rackLocation: Value(rak),
            buyPrice: Value(hpp),
            sellPriceGeneral: Value(umum),
            sellPrice: Value(umum),
            sellPriceTier1: Value(tier(_jualT1C)),
            sellPriceTier2: Value(tier(_jualT2C)),
            sellPriceTier3: Value(tier(_jualT3C)),
            minStock: Value(_qty(_minStokC)),
            updatedAt: Value(DateTime.now()),
            isSynced: const Value(false),
          ),
        );

      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(edit == null
            ? 'Barang $nama tersimpan'
            : 'Barang $nama diperbarui'),
        backgroundColor: const Color(0xFF00A65A),
      ));
    } catch (e) {
      _pesan('Gagal: $e', error: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  // ---------- mode Mutasi Stok ----------
  List<Widget> _formMutasi() {
    final p = _barangMutasi;
    final qty = _qty(_qtyMutasiC);
    final sesudah = p == null
        ? null
        : (_jenisMutasi == 'masuk' ? p.stock + qty : p.stock - qty);
    final cari = _cariMutasiC.text.trim().toLowerCase();
    final saran = cari.isEmpty
        ? const <ProductData>[]
        : _katalog
            .where((e) =>
                e.name.toLowerCase().contains(cari) ||
                (e.code ?? '').toLowerCase().contains(cari))
            .take(8)
            .toList();
    return [
      _input(_cariMutasiC, 'Barang', hint: 'Ketik nama / kode'),
      _stripSaran([
        for (final e in saran)
          _chipSaran('${e.name} • Stok ${_teksQty(e.stock)} ${e.unit}', () {
            setState(() {
              _barangMutasi = e;
              _cariMutasiC.text = e.name;
            });
          }),
      ]),
      if (p != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text('${p.name} • Stok ${_teksQty(p.stock)} ${p.unit}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      Row(children: [
        Expanded(
          child: ChoiceChip(
            label: const Text('Keluar'),
            selected: _jenisMutasi == 'keluar',
            onSelected: (_) => setState(() => _jenisMutasi = 'keluar'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ChoiceChip(
            label: const Text('Masuk'),
            selected: _jenisMutasi == 'masuk',
            onSelected: (_) => setState(() => _jenisMutasi = 'masuk'),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: _input(_qtyMutasiC, 'Qty', angka: true)),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Stok sesudah',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              child: Text(
                sesudah == null || p == null
                    ? '-'
                    : '${_teksQty(sesudah)} ${p.unit}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: (sesudah != null && sesudah < 0)
                      ? Colors.red.shade700
                      : null,
                ),
              ),
            ),
          ),
        ),
      ]),
      _input(_alasanC, 'Alasan *'),
      _stripSaran([
        for (final a in _alasanChip)
          _chipSaran(a, () => setState(() => _alasanC.text = a)),
      ]),
      _tombolSimpan('SIMPAN MUTASI', _simpanMutasi),
    ];
  }

  Future<void> _simpanMutasi() async {
    final p = _barangMutasi;
    if (p == null) {
      _pesan('Pilih barang dulu dari saran', error: true);
      return;
    }
    final qty = _qty(_qtyMutasiC);
    if (qty <= 0) {
      _pesan('Qty harus lebih dari 0', error: true);
      return;
    }
    final alasan = _alasanC.text.trim();
    if (alasan.isEmpty) {
      _pesan('Alasan wajib diisi', error: true);
      return;
    }
    if (_jenisMutasi == 'keluar' && qty > p.stock) {
      _pesan(
          'Stok ${p.name} tidak cukup: sisa ${_teksQty(p.stock)} ${p.unit}, keluar ${_teksQty(qty)} ${p.unit}',
          error: true);
      return;
    }
    setState(() => _sibuk = true);
    try {
      final cap = DateTime.now().millisecondsSinceEpoch;
      // Jalur lama: tercatat kartu stok + audit atas nama owner,
      // stok minus ditolak di DAO juga.
      if (_jenisMutasi == 'masuk') {
        await widget.db.stockMutationDao.catatItemMasuk(
          productId: p.id,
          qty: qty,
          refNo: 'IN-$cap',
          userId: 'owner-01',
          notes: alasan,
        );
      } else {
        await widget.db.stockMutationDao.catatItemKeluar(
          productId: p.id,
          qty: qty,
          refNo: 'OUT-$cap',
          userId: 'owner-01',
          notes: alasan,
        );
      }
      final segar = await widget.db.productDao.getProductById(p.id);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(
        content: Text(
            'Mutasi ${p.name} tersimpan, stok sekarang ${_teksQty(segar?.stock ?? 0)} ${p.unit}'),
        backgroundColor: const Color(0xFF00A65A),
      ));
    } catch (e) {
      _pesan('$e'.replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text(widget.edit == null ? 'Draft Kilat ⚡' : 'Edit Kilat ⚡',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(
              avatar: const Icon(Icons.inventory_2_rounded, size: 18),
              label: const Text('Barang'),
              selected: _mode == _ModeKilat.barang,
              onSelected: (_) => setState(() => _mode = _ModeKilat.barang),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: const Text('Mutasi Stok'),
              selected: _mode == _ModeKilat.mutasi,
              onSelected: (_) => setState(() => _mode = _ModeKilat.mutasi),
            ),

          ]),
          const SizedBox(height: 16),
          if (_mode == _ModeKilat.barang) ..._formBarang(),
          if (_mode == _ModeKilat.mutasi) ..._formMutasi(),
        ],
      ),
    );
  }
}
