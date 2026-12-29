import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/database/local_database.dart';
import '../../../../core/utils/config.dart' as app_config;
import '../../../../core/utils/format_rupiah.dart';
import '../../../../core/utils/slowfast.dart';
import 'master_fab_perkakas.dart';
import 'draft_kilat_sheet.dart'; // [DRAFT-KILAT] input cepat di FAB katalog
import '../../../../core/utils/auto_persen.dart'; // [AUTO%] margin & BEP
import '../../../../core/database/daos/paket_rakit_dao.dart'; // [PAKET-RAKIT] badge katalog
import 'product_form_provider.dart';
import '../stock/kartu_stock_page.dart';

final searchQueryProvider = StateProvider<String>((ref) => '');

class ProductPage extends ConsumerStatefulWidget {
  // [KATALOG-SALESMAN] Halaman katalog yang sama persis seperti
  // login Owner, hanya tanpa FAB dan tanpa aksi/info Owner:
  // tidak ada HPP/margin/laba/supplier/mutasi/edit harga/Draft
  // Kilat/kamera untuk Salesman.
  final bool salesman;
  const ProductPage({super.key, this.salesman = false});
  @override
  ConsumerState<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends ConsumerState<ProductPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  // [KATALOG-FAB] mode log terpilih dari FAB; null = katalog saja.
  String? _mode;
  String? _terpilihId;
  String _filter = 'Semua';

  @override
  void dispose() {
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      ref.read(searchQueryProvider.notifier).state = q.toLowerCase().trim();
    });
  }

  String _sku5(String? code) {
    if (code == null || code.isEmpty) return '00000';
    final c = code.replaceAll(RegExp(r'[^0-9A-Z]'), '');
    if (c.length <= 5) return c;
    return c.substring(c.length - 5);
  }

  Future<Map<String, double>> _getStockSummary(String productId) async {
    final db = ref.read(localDatabaseProvider);
    final all = await (db.select(db.stockMutations)..where((t) => t.productId.equals(productId))).get();
    double masuk = 0;
    double keluar = 0;
    for (final m in all) {
      if (m.quantity > 0) masuk += m.quantity;
      else keluar += m.quantity.abs();
    }
    final prod = await db.productDao.getProductById(productId);
    return {'sisa': prod?.stock?? 0, 'masuk': masuk, 'keluar': keluar};
  }

  Future<void> _uploadImage(ProductData p) async {
    final picker = ImagePicker();
    final x = await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final imgDir = Directory('${dir.path}/product_images');
    if (!await imgDir.exists()) await imgDir.create(recursive: true);
    final newPath = '${imgDir.path}/${p.id}.jpg';
    await File(x.path).copy(newPath);
    final db = ref.read(localDatabaseProvider);
    final existing = await (db.select(db.productAssets)..where((t) => t.productId.equals(p.id) & t.isPrimary.equals(true))).getSingleOrNull();
    if (existing!= null) {
      await (db.update(db.productAssets)..where((t) => t.id.equals(existing.id))).write(ProductAssetsCompanion(imagePath: Value(newPath)));
    } else {
      await db.into(db.productAssets).insert(ProductAssetsCompanion.insert(
        id: 'AST-${DateTime.now().millisecondsSinceEpoch}',
        productId: p.id,
        imagePath: newPath,
        isPrimary: const Value(true),
        sortOrder: const Value(0),
      ));
    }
  }

  Widget _imageOrText(ProductData p, ProductAssetData? asset) {
    if (asset!= null && File(asset.imagePath).existsSync()) {
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        child: Image.file(File(asset.imagePath), width: double.infinity, height: 130, fit: BoxFit.cover),
      );
    }
    return Container(
      width: double.infinity,
      height: 130,
      decoration: BoxDecoration(
        color: Colors.primaries[p.name.hashCode % Colors.primaries.length].shade100,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Center(
        child: Text('${p.name}\n${_sku5(p.code)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ),
    );
  }

  Widget _stockBox(String label, String value, Color c, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: c.withOpacity(0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withOpacity(0.3))),
      child: Column(children: [
        Icon(icon, color: c, size: 20),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: c)),
        Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: c)),
      ]),
    );
  }

  void _showStockDetail(ProductData p) async {
    final summary = await _getStockSummary(p.id);
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 12),
          Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          Text('SKU: ${p.code} | Rak: ${p.rackLocation?? '-'}', style: const TextStyle(fontSize: 14, color: Colors.grey)),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _stockBox('SISA STOCK', '${summary['sisa']!.toInt()} ${p.unit}', Colors.green, Icons.inventory_2_rounded)),
            const SizedBox(width: 8),
            Expanded(child: _stockBox('MASUK', '+${summary['masuk']!.toInt()}', Colors.blue, Icons.arrow_downward_rounded)),
            const SizedBox(width: 8),
            Expanded(child: _stockBox('KELUAR', '-${summary['keluar']!.toInt()}', Colors.red, Icons.arrow_upward_rounded)),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: SizedBox(height: 48, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey), onPressed: () { Navigator.pop(context); _openForm(context, product: p); }, child: const Text('EDIT HARGA', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))))),
            const SizedBox(width: 8),
            Expanded(child: SizedBox(height: 48, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00A65A)), onPressed: () { Navigator.pop(context); Navigator.push(context, MaterialPageRoute(builder: (_) => KartuStockPage(productId: p.id))); }, child: const Text('KARTU STOCK', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold))))),
          ]),
          const SizedBox(height: 8),
          // [DRAFT-KILAT] edit barang lewat draft teks, jalur simpan sama.
          SizedBox(width: double.infinity, height: 44, child: OutlinedButton.icon(icon: const Icon(Icons.bolt, color: Color(0xFFF9A825)), label: const Text('EDIT KILAT', style: TextStyle(fontWeight: FontWeight.bold)), onPressed: () { Navigator.pop(context); bukaDraftKilat(context, ref.read(localDatabaseProvider), edit: p); })),
        ]),
      ),
    );
  }

  Future<void> _openForm(BuildContext context, {ProductData? product}) async {
    final notifier = ref.read(productFormProvider.notifier);
    final db = ref.read(localDatabaseProvider);
    if (product!= null) {
      // [PAKET-RAKIT] HPP paket = HPP resep terkini sebelum EDIT HARGA.
      await db.paketRakitDao.sinkronHppPaket(product.id);
      final segar = await db.productDao.getProductById(product.id) ?? product;
      final units = await (db.select(db.productUnits)..where((t) => t.productId.equals(segar.id))).get();
      final variants = await (db.select(db.productVariants)..where((t) => t.productId.equals(segar.id))).get();
      final assets = await (db.select(db.productAssets)..where((t) => t.productId.equals(segar.id))).get();
      notifier.setProduct(segar, units, variants, assets.map((e) => e.imagePath).toList());
    } else {
      notifier.resetForm();
    }
    if (context.mounted) {
      showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (ctx) => const FractionallySizedBox(heightFactor: 0.92, child: FormMasterBarangSheet()));
    }
  }

  String _umur(DateTime t) {
    final hari = DateTime.now().difference(DateTime(t.year, t.month, t.day)).inDays;
    return hari <= 0 ? 'hari ini' : '$hari hari lalu';
  }

  String _tgl(DateTime t) =>
      '${t.day}/${t.month}/${t.year} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  // [KATALOG-FAB] Semua log jenis terpilih dari data asli, urut
  // ascending nama lalu waktu. Barang terpilih menyaring log-nya.
  Future<List<(String, String, DateTime)>> _muatLog() async {
    final db = ref.read(localDatabaseProvider);
    final hasil = <(String, String, DateTime)>[];
    if (_mode == 'Customer') {
      final items = await (db.select(db.transactionItems)
            ..where((t) => _terpilihId == null
                ? const Constant(true)
                : t.productId.equals(_terpilihId!)))
          .get();
      for (final it in items) {
        final trx = await (db.select(db.transactions)
              ..where((t) => t.id.equals(it.transactionId)))
            .getSingleOrNull();
        if (trx == null) continue;
        var nama = 'Umum';
        if (trx.customerId != null) {
          final c = await (db.select(db.customers)
                ..where((t) => t.id.equals(trx.customerId!)))
              .getSingleOrNull();
          if (c != null) nama = c.name;
        }
        hasil.add((nama,
            '${it.productName} x${it.quantity} @ ${formatRupiah(it.appliedTierPrice)} = ${formatRupiah(it.subtotal)} • ${trx.invoiceNo}',
            trx.date));
      }
    } else if (_mode == 'Supplier') {
      final items = await (db.select(db.purchaseItems)
            ..where((t) => _terpilihId == null
                ? const Constant(true)
                : t.productId.equals(_terpilihId!)))
          .get();
      for (final it in items) {
        final pur = await (db.select(db.purchases)
              ..where((t) => t.id.equals(it.purchaseId)))
            .getSingleOrNull();
        if (pur == null) continue;
        final sup = await (db.select(db.suppliers)
              ..where((t) => t.id.equals(pur.supplierId)))
            .getSingleOrNull();
        final prod = await db.productDao.getProductById(it.productId);
        hasil.add((sup?.name ?? '-',
            '${prod?.name ?? it.productId} x${it.quantity} @ ${formatRupiah(it.buyPrice)} = ${formatRupiah(it.subtotal)} • ${pur.invoiceNo}',
            pur.date));
      }
    } else if (_mode == 'Mutasi') {
      final muts = await (db.select(db.stockMutations)
            ..where((t) => _terpilihId == null
                ? const Constant(true)
                : t.productId.equals(_terpilihId!)))
          .get();
      for (final m in muts) {
        final prod = await db.productDao.getProductById(m.productId);
        hasil.add(('${m.type} • ${m.referenceNo ?? '-'}',
            '${prod?.name ?? m.productId} ${m.quantity > 0 ? '+' : ''}${m.quantity} • stok ${m.stockBefore} -> ${m.stockAfter}',
            m.date));
      }
    }
    hasil.sort((a, b) {
      final n = a.$1.toLowerCase().compareTo(b.$1.toLowerCase());
      return n != 0 ? n : a.$3.compareTo(b.$3);
    });
    return hasil;
  }

  Widget _slowFast(ProductData p, [InfoPaket? info]) {
    final db = ref.read(localDatabaseProvider);
    // [SLOWFAST-PAKET] Paket: terjual dari baris faktur customer
    // (mutasi penjualan tercatat di bahan isi), stok kini =
    // bisa-berapa-paket. Barang biasa persis seperti sebelumnya.
    Future<SlowFast> muat() async {
      if (info != null) {
        final rows = await (db.select(db.transactionItems).join([
          innerJoin(db.transactions,
              db.transactions.id.equalsExp(db.transactionItems.transactionId)),
        ])..where(db.transactionItems.productId.equals(p.id))).get();
        return hitungSlowFastPaket(
          bisaPaket: info.bisaPaket.toDouble(),
          penjualan: [
            for (final r in rows)
              (
                qty: r.readTable(db.transactionItems).quantity *
                    r.readTable(db.transactionItems).conversionFactor,
                date: r.readTable(db.transactions).date,
                status: r.readTable(db.transactions).status,
              ),
          ],
        );
      }
      final muts = await (db.select(db.stockMutations)
            ..where((t) => t.productId.equals(p.id)))
          .get();
      return hitungSlowFast(stokKini: p.stock, mutasi: [
        for (final m in muts)
          (type: m.type, quantity: m.quantity, stockAfter: m.stockAfter, date: m.date)
      ]);
    }

    return FutureBuilder<SlowFast>(
      future: muat(),
      builder: (ctx, snap) {
        final sf = snap.data ??
            const SlowFast(0, 0, null, 'Tidur-Mati');
        final warna = sf.kelas == 'Fast Moving' ? Colors.green : sf.kelas == 'Slow Moving' ? Colors.orange : Colors.red;
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: warna, borderRadius: BorderRadius.circular(8)),
              child: Text(sf.kelas, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text('Terjual 30 hari ${sf.terjual30.toStringAsFixed(sf.terjual30 % 1 == 0 ? 0 : 1)} ${p.unit} • Turnover ${sf.turnover.toStringAsFixed(2)}x • Stok cukup ${sf.daysOfStock == null ? '-' : '${sf.daysOfStock!.toStringAsFixed(0)} hari'}', style: const TextStyle(fontSize: 12))),
          ]),
        );
      },
    );
  }

  Widget _kotakInfoLog(List<ProductData> semua, [Map<String, InfoPaket> infoPaket = const {}]) {
    final terpilih = semua.where((p) => p.id == _terpilihId).firstOrNull;
    if (_mode == null && terpilih == null) return const SizedBox.shrink();
    // [KATALOG-FAB] Info/log di panel bawah melayang (bisa digeser),
    // katalog di belakangnya tetap utuh dan bisa di-scroll.
    return DraggableScrollableSheet(
      initialChildSize: 0.42,
      minChildSize: 0.18,
      maxChildSize: 0.85,
      builder: (ctx, scrollCtrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 12)],
        ),
        child: ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 90),
          children: [
            Center(
                child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(3)))),
            const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_mode == null ? 'Info Barang' : 'Info $_mode',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              if (terpilih != null)
                Text(widget.salesman
                    // [KATALOG-SALESMAN] info tanpa HPP.
                    ? '${terpilih.name}${infoPaket[terpilih.id] != null ? ' [PAKET]' : ''} • SKU ${terpilih.code ?? '-'} • '
                        '${infoPaket[terpilih.id] != null ? infoPaket[terpilih.id]!.teksBisaPaket : 'Stok ${terpilih.stock} ${terpilih.unit}'} • '
                        'Jual ${formatRupiah(terpilih.sellPriceGeneral > 0 ? terpilih.sellPriceGeneral : terpilih.sellPrice)}'
                    : infoPaket[terpilih.id] != null
                    // [PAKET-RAKIT] info paket: bisa berapa + HPP resep.
                    ? '${terpilih.name} [PAKET] • SKU ${terpilih.code ?? '-'} • '
                        '${infoPaket[terpilih.id]!.teksBisaPaket} • '
                        'Jual ${formatRupiah(terpilih.sellPriceGeneral > 0 ? terpilih.sellPriceGeneral : terpilih.sellPrice)} • '
                        'HPP resep ${formatRupiah(infoPaket[terpilih.id]!.hppResep)}'
                    : '${terpilih.name} • SKU ${terpilih.code ?? '-'} • '
                        'Stok ${terpilih.stock} ${terpilih.unit} • '
                        'Jual ${formatRupiah(terpilih.sellPriceGeneral > 0 ? terpilih.sellPriceGeneral : terpilih.sellPrice)} • '
                        'HPP ${formatRupiah(terpilih.buyPrice)}')
              else
                const Text('Belum pilih barang — tap barang di katalog untuk menyaring log.'),
              if (terpilih != null) _slowFast(terpilih, infoPaket[terpilih.id]),
              if (terpilih != null && !widget.salesman)
                Row(children: [
                  TextButton(
                      onPressed: () => _openForm(context, product: terpilih),
                      child: const Text('EDIT HARGA')),
                  TextButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  KartuStockPage(productId: terpilih.id))),
                      child: const Text('KARTU STOCK')),
                  // [DRAFT-KILAT] edit barang terpilih lewat draft teks.
                  TextButton.icon(
                      onPressed: () => bukaDraftKilat(
                          context, ref.read(localDatabaseProvider),
                          edit: terpilih),
                      icon: const Icon(Icons.bolt,
                          size: 16, color: Color(0xFFF9A825)),
                      label: const Text('EDIT KILAT')),
                ]),
            ]),
          ),
        ),
        if (_mode != null && !widget.salesman)
          FutureBuilder<List<(String, String, DateTime)>>(
            future: _muatLog(),
            builder: (ctx, snap) {
              final logs = snap.data ?? const [];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'Semua Log $_mode${terpilih != null ? ' • ${terpilih.name}' : ''} (${logs.length})',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        if (snap.connectionState == ConnectionState.waiting)
                          const Padding(
                              padding: EdgeInsets.all(8),
                              child: CircularProgressIndicator())
                        else if (logs.isEmpty)
                          const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text('Belum ada log.'))
                        else
                          for (final l in logs)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(l.$1,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13)),
                              subtitle: Text(l.$2,
                                  style: const TextStyle(fontSize: 12)),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(_tgl(l.$3),
                                      style: const TextStyle(fontSize: 11)),
                                  Text(_umur(l.$3),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                      ]),
                ),
              );
            },
          ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final productsAsync = ref.watch(allProductsStreamProvider);
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F2),
      body: productsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: Color(0xFF00A65A))),
        error: (e, s) => Center(child: Text('Error DB: $e')),
        data: (raw) {
          // [PAKET-RAKIT] Info paket dimuat sekali untuk badge, stok
          // bisa-berapa-paket, HPP resep, dan filter stok katalog.
          return FutureBuilder<Map<String, InfoPaket>>(
            future: ref.read(localDatabaseProvider).paketRakitDao.infoSemuaPaket(raw),
            builder: (ctxInfo, snapInfo) {
          final infoPaket = snapInfo.data ?? const <String, InfoPaket>{};
          // [STOK-NIPIS] Nipis = sisa <= minimum. Paket nipis bila
          // bisa-paket <= minimum atau ada bahan isi yang nipis
          // (paket seperti itu tidak bisa dijual). Badge dan filter
          // memakai aturan yang sama persis.
          bool nipis(ProductData p) {
            final info = infoPaket[p.id];
            if (info == null) return p.stock <= p.minStock;
            return info.bisaPaket <= p.minStock ||
                info.bahan.any((b) => b.stokNipis);
          }

          var filtered = raw.where((p) {
            final bisa = infoPaket[p.id]?.bisaPaket;
            if (_filter == 'Stok Ada' && (bisa != null ? bisa <= 0 : p.stock <= 0)) return false;
            if (_filter == 'Stok Nipis' && !nipis(p)) return false;
            if (query.isEmpty) return true;
            return p.name.toLowerCase().contains(query) || (p.code?? '').toLowerCase().contains(query);
          }).toList();
          return Column(children: [
            Container(color: Colors.white, padding: const EdgeInsets.fromLTRB(12, 12, 12, 8), child: TextField(controller: _searchCtrl, onChanged: _onSearchChanged, decoration: InputDecoration(hintText: 'Cari Perkakas / SKU...', prefixIcon: const Icon(Icons.search, color: Color(0xFF00A65A)), border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), filled: true, fillColor: const Color(0xFFF5F5F5)))),
            Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 0), child: Wrap(spacing: 6, children: [
              for (final f in const ['Semua', 'Stok Ada', 'Stok Nipis'])
                ChoiceChip(label: Text(f), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
            ])),
            if (filtered.isEmpty) const Expanded(child: Center(child: Text('Belum ada produk')))
            else Expanded(child: Stack(children: [GridView.builder(padding: EdgeInsets.fromLTRB(10, 8, 10, (_mode != null || _terpilihId != null) ? 340 : 90), gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 0.60, crossAxisSpacing: 10, mainAxisSpacing: 10), itemCount: filtered.length, itemBuilder: (c, i) {
              final p = filtered[i];
              final db = ref.watch(localDatabaseProvider);
              return StreamBuilder<List<ProductAssetData>>(stream: (db.select(db.productAssets)..where((t) => t.productId.equals(p.id) & t.isPrimary.equals(true))).watch(), builder: (ctx, snapAsset) {
                final asset = (snapAsset.data!= null && snapAsset.data!.isNotEmpty)? snapAsset.data!.first : null;
                return app_config.GlassCard(padding: EdgeInsets.zero, radius: 16, onTap: () => setState(() => _terpilihId = _terpilihId == p.id ? null : p.id), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Stack(children: [
                    _imageOrText(p, asset),
                    if (!widget.salesman) Positioned(top: 6, right: 6, child: InkWell(onTap: () => _uploadImage(p), child: Container(padding: const EdgeInsets.all(5), decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle), child: const Icon(Icons.camera_alt, color: Colors.white, size: 14)))),
                    Positioned(top: 6, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: BoxDecoration(color: infoPaket[p.id] != null ? Colors.purple.shade700 : (p.stock <= p.minStock? Colors.red : Colors.green), borderRadius: BorderRadius.circular(6)), child: Text(infoPaket[p.id] != null ? 'PAKET • Bisa:${infoPaket[p.id]!.bisaPaket}' : 'Stok:${p.stock.toInt()}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))),
                    if (nipis(p)) Positioned(top: 30, left: 6, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: BoxDecoration(color: Colors.red.shade700, borderRadius: BorderRadius.circular(6)), child: const Text('Stok Nipis', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))),
                  ]),
                  Expanded(child: Padding(padding: const EdgeInsets.all(8), child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('SKU:\n${p.code?? '-'}', maxLines: 2, style: const TextStyle(fontSize: 11, color: Colors.grey))),
                      Text('Rak:${p.rackLocation?? '-'}', style: const TextStyle(fontSize: 12)),
                      const Divider(height: 8),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(infoPaket[p.id] != null ? 'Bisa:\n${infoPaket[p.id]!.bisaPaket} paket' : 'Sisa:\n${p.stock.toInt()} ${p.unit}', maxLines: 2, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: nipis(p) ? Colors.red : Colors.green))),
                    ])),
                    Container(width: 1, color: Colors.grey.shade300, margin: const EdgeInsets.symmetric(horizontal: 6)),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!widget.salesman) ...[
                        Text(infoPaket[p.id] != null ? 'HPP RESEP' : 'HPP', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(formatRupiah(infoPaket[p.id]?.hppResep ?? p.buyPrice), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.orange))),
                        const SizedBox(height: 4),
                      ],
                      const Text('JUAL', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(formatRupiah(p.sellPriceGeneral > 0? p.sellPriceGeneral : p.sellPrice), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green))),
                      const Divider(height: 6),
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('TB Top Level:\n${formatRupiah(p.sellPriceTier3)}', maxLines: 2, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.purple))),
                    ])),
                  ]))),
                ]));
              });
            }), _kotakInfoLog(raw, infoPaket)])),
          ]);
            },
          );
        },
      ),
      // [DRAFT-KILAT] tombol petir melayang di atas FAB katalog =
      // input cepat. Opsi & algoritma FAB lama tetap persis.
      // [KATALOG-SALESMAN] tanpa FAB untuk Salesman.
      floatingActionButton: widget.salesman ? null : Stack(
        alignment: Alignment.bottomRight,
        clipBehavior: Clip.none,
        children: [
          MasterFabPerkakas(onPilih: (mode) => setState(() {
            _mode = mode;
            if (mode == null) {
              _terpilihId = null;
              _filter = 'Semua';
            }
          })),
          Positioned(
            right: 8,
            bottom: 72,
            child: FloatingActionButton.small(
              heroTag: 'draft_kilat_fab',
              backgroundColor: const Color(0xFFF9A825),
              onPressed: () =>
                  bukaDraftKilat(context, ref.read(localDatabaseProvider)),
              child: const Icon(Icons.bolt, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class FormMasterBarangSheet extends ConsumerStatefulWidget {
  const FormMasterBarangSheet({super.key});
  @override
  ConsumerState<FormMasterBarangSheet> createState() => _FormMasterBarangSheetState();
}

class _FormMasterBarangSheetState extends ConsumerState<FormMasterBarangSheet> {
  Color _marginColor(double m) {
    if (m < 0) return Colors.red.shade700;
    if (m < 10) return Colors.red;
    if (m < 20) return Colors.orange;
    return const Color(0xFF00A65A);
  }

  Widget _buildHargaInput({required String label, required double harga, required double margin, required double laba, required Function(double) onChanged}) {
    final col = _marginColor(margin);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextFormField(initialValue: teksRupiahInput(harga), keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [RupiahInputFormatter()], decoration: InputDecoration(labelText: label, prefixText: 'Rp ', border: const OutlineInputBorder(), suffixIcon: Container(margin: const EdgeInsets.all(8), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: col.withOpacity(0.15), borderRadius: BorderRadius.circular(8)), child: Text('${margin.toStringAsFixed(1)}%', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: col)))), onChanged: (v) => onChanged(parseRupiah(v))),
      const SizedBox(height: 4),
      // [AUTO%] BEP = HPP x 110%; harga di bawah BEP ditandai merah.
      Builder(builder: (ctx) {
        final hpp = ref.read(productFormProvider).buyPrice;
        final bawah = diBawahBep(harga, hpp);
        return Text('Laba ${formatRupiah(laba)} • Margin ${margin.toStringAsFixed(1)}% • HPP ${formatRupiah(hpp)}${hpp > 0 ? ' • BEP ${formatRupiah(bepDariHpp(hpp))}' : ''}${bawah ? ' • di bawah BEP' : ''}', style: TextStyle(fontSize: 10, fontWeight: bawah ? FontWeight.bold : FontWeight.normal, color: bawah ? Colors.red.shade700 : col));
      }),
      const SizedBox(height: 12),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(productFormProvider);
    final notifier = ref.read(productFormProvider.notifier);
    final allProducts = ref.watch(allProductsStreamProvider);
    return Scaffold(backgroundColor: Colors.white, appBar: AppBar(backgroundColor: Colors.white, title: Text(state.isEditMode? 'Edit Harga Jual Barang' : 'Edit Harga Jual Barang', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)), actions: [IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context))]), body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Pilih Barang Master', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
      const SizedBox(height: 8),
      allProducts.when(data: (list) => DropdownButtonFormField<String>(value: state.id.isEmpty? null : list.any((e) => e.id == state.id)? state.id : null, decoration: const InputDecoration(labelText: 'Pilih Barang *', border: OutlineInputBorder(), prefixIcon: Icon(Icons.inventory)), items: list.map((p) => DropdownMenuItem<String>(value: p.id, child: Text('${p.code?? ''} - ${p.name}', style: const TextStyle(fontSize: 11)))).toList(), onChanged: (id) async { if (id == null) return; final db = ref.read(localDatabaseProvider); final prod = await db.productDao.getProductById(id); if (prod!= null) { final units = await (db.select(db.productUnits)..where((t) => t.productId.equals(prod.id))).get(); final variants = await (db.select(db.productVariants)..where((t) => t.productId.equals(prod.id))).get(); final assets = await (db.select(db.productAssets)..where((t) => t.productId.equals(prod.id))).get(); notifier.setProduct(prod, units, variants, assets.map((e) => e.imagePath).toList()); } },), loading: () => const LinearProgressIndicator(), error: (e, s) => Text('Error $e')),
      const SizedBox(height: 12),
      if (state.id.isNotEmpty)...[
        _buildHargaInput(label: 'Harga TB Level 3 *', harga: state.sellPriceGeneral, margin: state.marginGeneral, laba: state.labaGeneral, onChanged: (v) => notifier.updateField(sellPriceGeneral: v)),
        _buildHargaInput(label: 'Harga TB Level 2', harga: state.sellPriceTier1, margin: state.marginTier1, laba: state.labaTier1, onChanged: (v) => notifier.updateField(sellPriceTier1: v)),
        _buildHargaInput(label: 'Harga TB Level 1', harga: state.sellPriceTier2, margin: state.marginTier2, laba: state.labaTier2, onChanged: (v) => notifier.updateField(sellPriceTier2: v)),
        _buildHargaInput(label: 'Harga TB Top Level', harga: state.sellPriceTier3, margin: state.marginTier3, laba: state.labaTier3, onChanged: (v) => notifier.updateField(sellPriceTier3: v)),
        const SizedBox(height: 20),
        SizedBox(width: double.infinity, height: 48, child: ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00A65A)), onPressed: () async { final ok = await notifier.saveProduct(); if (ok && context.mounted) Navigator.pop(context); }, child: const Text('UPDATE HARGA JUAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)))),
      ]
    ]));
  }
}