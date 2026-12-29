// [DRAFT-KILAT] Kartu Draft Kilat di Katalog Barang Putra Surabaya.
// Tambahan cara mengetik cepat saja: logika/alur lama tidak diubah.
// Simpan memakai jalur yang sama dengan form manual Kasir Terpadu
// (createProductQuick stok 0 + update harga/satuan/minStok di baris
// yang sama, kode dobel ditolak, tier kosong ikut Jual Umum).
// Edit: data barang lama ditulis balik jadi teks draft, simpan
// memperbarui baris barang yang sama (bukan barang baru).
import 'package:flutter/material.dart';
import 'package:drift/drift.dart' hide Column;
import '../../../../core/database/local_database.dart';
import '../../../../core/utils/auto_persen.dart';
import '../../../../core/utils/format_rupiah.dart';
import 'draft_kilat.dart';

/// Daftar kategori sama persis dengan form manual Kasir Terpadu
/// (_kategoriList di form_satu_pintu_page.dart).
const kategoriBarangKilat = [
  'Perkakas Tangan',
  'Perkakas Listrik & Mesin',
  'Alat Ukur, Waterpass & Marking',
  'Alat Pengaman & Safety Industri',
  'Perlengkapan Pendukung Kerja',
  'Aksesoris Perkakas',
  'Alat Instalasi Umum',
  'Alat Las & Perlengkapan Las',
  'Alat Angkat & Angkut',
  'Troli & Gerobak Industri',
  'Genset & Generator',
  'Kompresor & Air Tools',
  'Umum',
];

/// Buka kartu Draft Kilat. [edit] terisi = edit barang yang sudah ada.
Future<void> bukaDraftKilat(BuildContext context, LocalDatabase db,
    {ProductData? edit}) async {
  var teksAwal = '';
  var kodeAwal = '';
  var kategoriAwal = 'Perkakas Tangan';
  if (edit != null) {
    final variants = await (db.select(db.productVariants)
          ..where((t) => t.productId.equals(edit.id)))
        .get();
    final units = await (db.select(db.productUnits)
          ..where((t) => t.productId.equals(edit.id)))
        .get();
    teksAwal = draftKilatKeTeks(_draftDariProduk(edit, variants, units));
    kodeAwal = edit.code ?? '';
    kategoriAwal = edit.categoryId;
  }
  if (!context.mounted) return;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.92,
      child: _DraftKilatSheet(
        db: db,
        edit: edit,
        teksAwal: teksAwal,
        kodeAwal: kodeAwal,
        kategoriAwal: kategoriAwal,
      ),
    ),
  );
}

/// Barang lama -> draft teks. HPP & tier hanya ada satu set per barang,
/// jadi ditulis di varian pertama. Satuan barang menempel di varian
/// pertama juga (di tabel satuan memang milik barang, bukan varian).
DraftKilat _draftDariProduk(ProductData p, List<ProductVariantData> variants,
    List<ProductUnitData> units) {
  final umum = p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice;
  double? tierAtauNull(double t) => (t > 0 && t != umum) ? t : null;
  final daftarVarian = <DraftVarianKilat>[];
  if (variants.isEmpty) {
    daftarVarian.add(DraftVarianKilat(
      nama: 'Umum',
      harga: umum,
      satuanDasar: p.unit,
      hpp: p.buyPrice > 0 ? p.buyPrice : null,
      tier1: tierAtauNull(p.sellPriceTier1),
      tier2: tierAtauNull(p.sellPriceTier2),
      tier3: tierAtauNull(p.sellPriceTier3),
    ));
  } else {
    for (var i = 0; i < variants.length; i++) {
      final v = variants[i];
      daftarVarian.add(DraftVarianKilat(
        nama: v.variantName,
        harga: v.sellPrice,
        satuanDasar: p.unit,
        hpp: i == 0 && p.buyPrice > 0 ? p.buyPrice : null,
        tier1: i == 0 ? tierAtauNull(p.sellPriceTier1) : null,
        tier2: i == 0 ? tierAtauNull(p.sellPriceTier2) : null,
        tier3: i == 0 ? tierAtauNull(p.sellPriceTier3) : null,
      ));
    }
  }
  for (final u in units) {
    if (u.unitName.toLowerCase() == p.unit.toLowerCase()) continue;
    final otomatis = umum * u.conversion;
    daftarVarian.first.satuan.add(DraftSatuanKilat(
      nama: u.unitName,
      op: 'x',
      isi: u.conversion.toDouble(),
      unit: p.unit,
      // Harga manual hanya ditulis bila beda dari hitungan otomatis.
      nominalManual: (u.sellPriceUnit > 0 &&
              (u.sellPriceUnit - otomatis).abs() > 0.5)
          ? u.sellPriceUnit
          : null,
    ));
  }
  return DraftKilat(nama: p.name, varian: daftarVarian);
}

class _DraftKilatSheet extends StatefulWidget {
  final LocalDatabase db;
  final ProductData? edit;
  final String teksAwal;
  final String kodeAwal;
  final String kategoriAwal;
  const _DraftKilatSheet({
    required this.db,
    required this.edit,
    required this.teksAwal,
    required this.kodeAwal,
    required this.kategoriAwal,
  });
  @override
  State<_DraftKilatSheet> createState() => _DraftKilatSheetState();
}

class _DraftKilatSheetState extends State<_DraftKilatSheet> {
  late final TextEditingController _kodeCtrl;
  late final TextEditingController _draftCtrl;
  late String _kategori;
  bool _sibuk = false;

  // Editor di atas baris yang di-tap.
  String? _editBaris; // 'nama' | 'v<i>' | 's<i>-<j>'
  final _eNama = TextEditingController();
  final _eHarga = TextEditingController();
  final _eDasar = TextEditingController();
  final _eHpp = TextEditingController();
  final _eT1 = TextEditingController();
  final _eT2 = TextEditingController();
  final _eT3 = TextEditingController();
  final _eIsi = TextEditingController();
  final _eUnit = TextEditingController();
  final _eManual = TextEditingController();
  String _eOp = 'x';

  @override
  void initState() {
    super.initState();
    _kodeCtrl = TextEditingController(text: widget.kodeAwal);
    _draftCtrl = TextEditingController(text: widget.teksAwal);
    _kategori = widget.kategoriAwal;
  }

  @override
  void dispose() {
    for (final c in [
      _kodeCtrl, _draftCtrl, _eNama, _eHarga, _eDasar, _eHpp,
      _eT1, _eT2, _eT3, _eIsi, _eUnit, _eManual,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  DraftKilat get _draft => parseDraftKilat(_draftCtrl.text);

  void _pesan(String teks, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(teks),
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF00A65A),
    ));
  }

  void _tambahBaris(String baris) {
    final lama = _draftCtrl.text.trimRight();
    _draftCtrl.text = lama.isEmpty ? baris : '$lama\n$baris';
    setState(() {});
  }

  void _salinVarianTerakhir() {
    final d = _draft;
    if (d.varian.isEmpty) return;
    final v = d.varian.last;
    d.varian.add(DraftVarianKilat(
      nama: v.nama.isEmpty ? 'VarianBaru' : '${v.nama}2',
      harga: v.harga,
      satuanDasar: v.satuanDasar,
      hpp: v.hpp,
      tier1: v.tier1,
      tier2: v.tier2,
      tier3: v.tier3,
      satuan: v.satuan
          .map((s) => DraftSatuanKilat(
              nama: s.nama,
              op: s.op,
              isi: s.isi,
              unit: s.unit,
              nominalManual: s.nominalManual))
          .toList(),
    ));
    _draftCtrl.text = draftKilatKeTeks(d);
    setState(() {});
  }

  // ---------- editor di atas baris ----------
  void _bukaEditorNama(DraftKilat d) {
    setState(() {
      _editBaris = _editBaris == 'nama' ? null : 'nama';
      _eNama.text = d.nama;
    });
  }

  void _bukaEditorVarian(DraftKilat d, int i) {
    final v = d.varian[i];
    setState(() {
      _editBaris = _editBaris == 'v$i' ? null : 'v$i';
      _eNama.text = v.nama;
      _eHarga.text = teksRupiahInput(v.harga);
      _eDasar.text = v.satuanDasar;
      _eHpp.text = teksRupiahInput(v.hpp ?? 0);
      _eT1.text = teksRupiahInput(v.tier1 ?? 0);
      _eT2.text = teksRupiahInput(v.tier2 ?? 0);
      _eT3.text = teksRupiahInput(v.tier3 ?? 0);
    });
  }

  void _bukaEditorSatuan(DraftKilat d, int i, int j) {
    final s = d.varian[i].satuan[j];
    setState(() {
      _editBaris = _editBaris == 's$i-$j' ? null : 's$i-$j';
      _eNama.text = s.nama;
      _eIsi.text = s.isi == s.isi.roundToDouble()
          ? '${s.isi.round()}'
          : '${s.isi}'.replaceAll('.', ',');
      _eOp = s.op;
      _eUnit.text = s.unit;
      _eManual.text = teksRupiahInput(s.nominalManual ?? 0);
    });
  }

  double? _uangAtauNull(TextEditingController c) {
    final v = parseRupiah(c.text);
    return v > 0 ? v : null;
  }

  void _terapkanEditor() {
    final d = _draft;
    final kunci = _editBaris;
    if (kunci == null) return;
    if (kunci == 'nama') {
      d.nama = _eNama.text.trim();
    } else if (kunci.startsWith('v')) {
      final i = int.parse(kunci.substring(1));
      if (i >= d.varian.length) return;
      final v = d.varian[i];
      v.nama = _eNama.text.trim();
      v.harga = parseRupiah(_eHarga.text);
      v.satuanDasar =
          _eDasar.text.trim().isEmpty ? 'pcs' : _eDasar.text.trim();
      v.hpp = _uangAtauNull(_eHpp);
      v.tier1 = _uangAtauNull(_eT1);
      v.tier2 = _uangAtauNull(_eT2);
      v.tier3 = _uangAtauNull(_eT3);
    } else if (kunci.startsWith('s')) {
      final bagian = kunci.substring(1).split('-');
      final i = int.parse(bagian[0]);
      final j = int.parse(bagian[1]);
      if (i >= d.varian.length || j >= d.varian[i].satuan.length) return;
      final s = d.varian[i].satuan[j];
      s.nama = _eNama.text.trim();
      s.isi = double.tryParse(_eIsi.text.replaceAll(',', '.')) ?? 1;
      s.op = _eOp;
      s.unit = _eUnit.text.trim().isEmpty
          ? d.varian[i].satuanDasar
          : _eUnit.text.trim();
      s.nominalManual = _uangAtauNull(_eManual);
    }
    _draftCtrl.text = draftKilatKeTeks(d);
    setState(() => _editBaris = null);
  }

  Widget _field(TextEditingController c, String label,
      {bool uang = false, String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: c,
        keyboardType: uang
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
      ),
    );
  }

  Widget _editorKotak(List<Widget> isi) {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF00897B)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ...isi,
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00897B)),
            onPressed: _terapkanEditor,
            child: const Text('Terapkan ke Draft',
                style: TextStyle(color: Colors.white)),
          ),
        ),
      ]),
    );
  }

  Widget _editorNama() => _editorKotak([_field(_eNama, 'Nama Barang')]);

  Widget _editorVarian() => _editorKotak([
        _field(_eNama, 'Nama Varian'),
        Row(children: [
          Expanded(child: _field(_eHarga, 'Jual TB Level 3', uang: true)),
          const SizedBox(width: 8),
          Expanded(child: _field(_eDasar, 'Satuan Dasar')),
        ]),
        _field(_eHpp, 'HPP', uang: true),
        Row(children: [
          Expanded(
              child: _field(_eT1, 'TB Level 2',
                  uang: true, hint: 'Kosong = ikut TB Level 3')),
          const SizedBox(width: 8),
          Expanded(
              child: _field(_eT2, 'TB Level 1',
                  uang: true, hint: 'Kosong = ikut TB Level 3')),
          const SizedBox(width: 8),
          Expanded(
              child: _field(_eT3, 'TB Top Level',
                  uang: true, hint: 'Kosong = ikut TB Level 3')),
        ]),
      ]);

  Widget _editorSatuan() => _editorKotak([
        _field(_eNama, 'Nama Satuan'),
        Row(children: [
          Expanded(child: _field(_eIsi, 'Isi')),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('x'),
            selected: _eOp == 'x',
            onSelected: (_) => setState(() => _eOp = 'x'),
          ),
          const SizedBox(width: 6),
          ChoiceChip(
            label: const Text('÷'),
            selected: _eOp == '÷',
            onSelected: (_) => setState(() => _eOp = '÷'),
          ),
          const SizedBox(width: 8),
          Expanded(child: _field(_eUnit, 'Unit')),
        ]),
        _field(_eManual, 'Harga Manual',
            uang: true, hint: 'Kosong = otomatis'),
      ]);

  // ---------- auto% di samping harga ----------
  Widget _persen(double jual, double hpp, {bool tampilBep = false}) {
    if (hpp <= 0 || jual <= 0) return const SizedBox.shrink();
    final bawah = diBawahBep(jual, hpp);
    final teks = StringBuffer('margin ${teksPersen(marginPersen(jual, hpp))}');
    if (tampilBep) teks.write(' • BEP ${formatRupiah(bepDariHpp(hpp))}');
    if (bawah) teks.write(' • di bawah BEP');
    return Text(teks.toString(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: bawah ? FontWeight.bold : FontWeight.normal,
          color: bawah ? Colors.red.shade700 : Colors.grey.shade700,
        ));
  }

  Widget _hargaKanan(double harga, double hpp,
      {String? akhiran, bool tampilBep = false}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text('${formatRupiah(harga)}${akhiran ?? ''}',
          style: const TextStyle(
              fontWeight: FontWeight.bold, color: Color(0xFF2E7D32))),
      _persen(harga, hpp, tampilBep: tampilBep),
    ]);
  }

  // ---------- simpan lewat jalur lama ----------
  Future<void> _tulisVarianSatuan(
      String productId, DraftKilat d, String kode) async {
    final db = widget.db;
    // Sinkron dua arah: varian & satuan lama diganti isi draft terbaru.
    await (db.delete(db.productVariants)
          ..where((t) => t.productId.equals(productId)))
        .go();
    await (db.delete(db.productUnits)
          ..where((t) => t.productId.equals(productId)))
        .go();
    final cap = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < d.varian.length; i++) {
      final v = d.varian[i];
      final namaVarian = v.nama.isEmpty ? 'Umum' : v.nama;
      await db.into(db.productVariants).insert(ProductVariantsCompanion.insert(
            id: 'VAR-$cap-$i',
            productId: productId,
            skuVariant: '${kode.isEmpty ? productId : kode}-$namaVarian',
            variantName: namaVarian,
            stock: const Value(0),
            sellPrice: Value(v.harga),
          ));
    }
    final dasar = d.varian.first.satuanDasar.toLowerCase();
    final sudah = <String>{};
    var nomor = 0;
    for (final v in d.varian) {
      for (final s in v.satuan) {
        final kunci = s.nama.toLowerCase();
        // Nama satuan sama: pakai yang pertama. Satuan dasar tidak
        // didobelkan jadi satuan tambahan.
        if (kunci.isEmpty || kunci == dasar || sudah.contains(kunci)) {
          continue;
        }
        sudah.add(kunci);
        var conversion = s.faktor.round();
        if (conversion < 1) conversion = 1;
        await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
              id: 'UNT-$cap-${nomor++}',
              productId: productId,
              unitName: s.nama,
              conversion: Value(conversion),
              buyPriceUnit:
                  Value((v.hpp ?? d.varian.first.hpp ?? 0) * s.faktor),
              sellPriceUnit: Value(s.nominalManual ?? v.harga * s.faktor),
            ));
      }
    }
  }

  Future<void> _simpan() async {
    final d = _draft;
    final nama = d.nama.trim();
    if (nama.isEmpty) {
      _pesan('Baris pertama isi nama barang dulu', error: true);
      return;
    }
    if (d.varian.isEmpty) {
      _pesan('Tambah baris @varian harga satuan, mis. @Putih 12166 btg',
          error: true);
      return;
    }
    final kode = _kodeCtrl.text.trim();
    final db = widget.db;
    final edit = widget.edit;
    if (kode.isNotEmpty) {
      final sama = await db.productDao.getByCode(kode);
      if (sama != null && sama.id != edit?.id) {
        _pesan('Kode $kode sudah dipakai barang lain', error: true);
        return;
      }
    }
    final pertama = d.varian.first;
    final umum = pertama.harga;
    final hpp = pertama.hpp ?? 0;
    double tier(double? t) => (t != null && t > 0) ? t : umum;
    setState(() => _sibuk = true);
    try {
      final String id;
      if (edit == null) {
        // Jalur lama persis form manual: master stok 0 dulu...
        id = await db.productDao.createProductQuick(
          name: nama,
          code: kode.isEmpty ? null : kode,
          stock: 0,
          buyPrice: hpp,
          categoryId: _kategori,
        );
        // ...harga jual + satuan + min stok dilengkapi di baris yang sama.
        await (db.update(db.products)..where((t) => t.id.equals(id))).write(
          ProductsCompanion(
            sellPriceGeneral: Value(umum),
            sellPrice: Value(umum),
            sellPriceTier1: Value(tier(pertama.tier1)),
            sellPriceTier2: Value(tier(pertama.tier2)),
            sellPriceTier3: Value(tier(pertama.tier3)),
            unit: Value(pertama.satuanDasar),
            minStock: const Value(5),
            updatedAt: Value(DateTime.now()),
            isSynced: const Value(false),
          ),
        );
      } else {
        id = edit.id;
        // Edit: baris yang sama diperbarui. Stok, min stok, dan rak
        // tidak disentuh.
        await (db.update(db.products)..where((t) => t.id.equals(id))).write(
          ProductsCompanion(
            name: Value(nama),
            shortName: Value(nama),
            code: Value(kode.isEmpty ? edit.code : kode),
            categoryId: Value(_kategori),
            unit: Value(pertama.satuanDasar),
            buyPrice: Value(hpp),
            sellPriceGeneral: Value(umum),
            sellPrice: Value(umum),
            sellPriceTier1: Value(tier(pertama.tier1)),
            sellPriceTier2: Value(tier(pertama.tier2)),
            sellPriceTier3: Value(tier(pertama.tier3)),
            updatedAt: Value(DateTime.now()),
            isSynced: const Value(false),
          ),
        );
      }
      await _tulisVarianSatuan(id, d, kode);
      // [PAKET-RAKIT] Edit kilat paket tidak menyentuh resep; HPP baris
      // paket dikembalikan ke HPP resep (bukan angka # di draft).
      if (edit != null) await db.paketRakitDao.sinkronHppPaket(id);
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

  @override
  Widget build(BuildContext context) {
    final d = _draft;
    final kategoriItems = <String>[
      ...kategoriBarangKilat,
      if (!kategoriBarangKilat.contains(_kategori)) _kategori,
    ];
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
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF8E1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE3C878)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _kodeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Code',
                        hintText: 'Kosong = otomatis',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _kategori,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Kategori',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: kategoriItems
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e,
                                    style: const TextStyle(fontSize: 12),
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => _kategori = v ?? _kategori),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                TextField(
                  controller: _draftCtrl,
                  maxLines: 8,
                  minLines: 4,
                  style:
                      const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Kanal C7570\n'
                        '@Putih 12166 btg\n'
                        '#10000\n'
                        '+12000\n'
                        '++11800\n'
                        '+++11500\n'
                        '+ikat x10 btg\n'
                        '+dus x50 btg = 580000',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  ActionChip(
                    label: const Text('+ Varian'),
                    onPressed: () => _tambahBaris('@VarianBaru 10000 pcs'),
                  ),
                  ActionChip(
                    label: const Text('+ Satuan'),
                    onPressed: () => _tambahBaris(
                        '+dus x24 ${d.varian.isEmpty ? 'pcs' : d.varian.last.satuanDasar}'),
                  ),
                  ActionChip(
                    label: const Text('⧉ Salin varian terakhir'),
                    onPressed: _salinVarianTerakhir,
                  ),
                ]),
                const SizedBox(height: 10),
                if (_editBaris == 'nama') _editorNama(),
                InkWell(
                  onTap: () => _bukaEditorNama(d),
                  child: Text(
                    d.nama.isEmpty ? 'Nama barang ✏️' : '${d.nama} ✏️',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
                for (var i = 0; i < d.varian.length; i++) ...[
                  if (_editBaris == 'v$i') _editorVarian(),
                  InkWell(
                    onTap: () => _bukaEditorVarian(d, i),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  '${d.varian[i].nama.isEmpty ? 'Umum' : d.varian[i].nama} ✏️',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF00897B)),
                                ),
                              ),
                              _hargaKanan(d.varian[i].harga,
                                  d.varian[i].hpp ?? 0,
                                  akhiran: ' / ${d.varian[i].satuanDasar}',
                                  tampilBep: true),
                            ],
                          ),
                          if ((d.varian[i].hpp ?? 0) > 0)
                            Text('HPP ${formatRupiah(d.varian[i].hpp!)}',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade700)),
                          for (final t in [
                            ('TB Level 2', d.varian[i].tier1),
                            ('TB Level 1', d.varian[i].tier2),
                            ('TB Top Level', d.varian[i].tier3),
                          ])
                            if (t.$2 != null && t.$2! > 0)
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('  ${t.$1}',
                                      style: const TextStyle(fontSize: 12)),
                                  _hargaKanan(t.$2!, d.varian[i].hpp ?? 0),
                                ],
                              ),
                        ],
                      ),
                    ),
                  ),
                  for (var j = 0; j < d.varian[i].satuan.length; j++) ...[
                    if (_editBaris == 's$i-$j') _editorSatuan(),
                    InkWell(
                      onTap: () => _bukaEditorSatuan(d, i, j),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 14, top: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                '↳ 1 ${d.varian[i].satuan[j].nama} = '
                                '${d.varian[i].satuan[j].isi == d.varian[i].satuan[j].isi.roundToDouble() ? d.varian[i].satuan[j].isi.round() : d.varian[i].satuan[j].isi} '
                                '${d.varian[i].satuan[j].unit} • '
                                '${d.varian[i].satuan[j].nominalManual != null ? 'manual' : 'otomatis'} ✏️',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            _hargaKanan(
                              d.varian[i].satuan[j].nominalManual ??
                                  d.varian[i].harga *
                                      d.varian[i].satuan[j].faktor,
                              (d.varian[i].hpp ??
                                      d.varian.first.hpp ??
                                      0) *
                                  d.varian[i].satuan[j].faktor,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00A65A)),
              onPressed: _sibuk ? null : _simpan,
              child: Text(
                _sibuk
                    ? 'MENYIMPAN...'
                    : widget.edit == null
                        ? 'SIMPAN BARANG'
                        : 'UPDATE BARANG',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
