import 'package:drift/drift.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/tables/bundle_table.dart';
import 'package:ud_putra_kasir/core/database/tables/product_table.dart';
import 'package:ud_putra_kasir/core/utils/paket_rakit.dart';

part 'paket_rakit_dao.g.dart';

/// [PAKET-RAKIT] Info ringkas satu paket untuk tampilan.
class InfoPaket {
  final double hppResep;
  final int bisaPaket;
  final List<BahanPaket> bahan;
  const InfoPaket(
      {required this.hppResep, required this.bisaPaket, required this.bahan});

  /// Bahan pembatas bisa-paket (bisa 2-3+ bila seri), urut nama.
  List<BahanPaket> get pembatas => bahanPembatasPaket(bahan);

  /// "dibatasi Baut sisa 100 pcs dan Kanal C7570 sisa 24 btg".
  String get teksPembatas => teksBahanPembatasPaket(bahan);

  /// "Bisa 12 paket, dibatasi ..." untuk info stok paket.
  String get teksBisaPaket => teksPembatas.isEmpty
      ? 'Bisa $bisaPaket paket'
      : 'Bisa $bisaPaket paket, $teksPembatas';
}

/// [PAKET-RAKIT] Resep paket: baca, simpan, sinkron HPP baris paket.
/// Mutasi stok bahan tetap lewat StockMutationDao jalur lama; DAO ini
/// hanya mengurus resep dan angka turunannya.
@DriftAccessor(tables: [Products, ProductBundleItems])
class PaketRakitDao extends DatabaseAccessor<LocalDatabase>
    with _$PaketRakitDaoMixin {
  PaketRakitDao(LocalDatabase db) : super(db);

  BahanPaket _keBahan(ProductBundleItemData r, ProductData p) => BahanPaket(
        productId: p.id,
        nama: p.name,
        satuan: p.unit,
        qtyPerPaket: r.qtyPerBundle,
        hppMa: p.buyPrice,
        stok: p.stock,
        minStock: p.minStock,
        hargaJualSatuan:
            p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice,
      );

  /// Resep satu paket; kosong = bukan paket.
  Future<List<BahanPaket>> resepPaket(String bundleProductId) async {
    final rows = await (select(productBundleItems)
          ..where((t) => t.bundleProductId.equals(bundleProductId)))
        .get();
    final hasil = <BahanPaket>[];
    for (final r in rows) {
      final p = await (select(products)
            ..where((t) => t.id.equals(r.componentProductId)))
          .getSingleOrNull();
      if (p != null) hasil.add(_keBahan(r, p));
    }
    hasil.sort((a, b) => a.nama.toLowerCase().compareTo(b.nama.toLowerCase()));
    return hasil;
  }

  Future<bool> apakahPaket(String productId) async {
    final r = await (select(productBundleItems)
          ..where((t) => t.bundleProductId.equals(productId))
          ..limit(1))
        .getSingleOrNull();
    return r != null;
  }

  /// Semua id barang yang adalah paket (punya resep).
  Future<Set<String>> semuaIdPaket() async {
    final rows = await select(productBundleItems).get();
    return rows.map((r) => r.bundleProductId).toSet();
  }

  /// Info semua paket sekaligus, dihitung dari daftar produk yang
  /// sudah dimuat pemanggil (katalog/pemilih) + baris resep.
  Future<Map<String, InfoPaket>> infoSemuaPaket(
      List<ProductData> semuaProduk) async {
    final rows = await select(productBundleItems).get();
    if (rows.isEmpty) return const {};
    final byId = {for (final p in semuaProduk) p.id: p};
    final perPaket = <String, List<BahanPaket>>{};
    for (final r in rows) {
      final p = byId[r.componentProductId] ??
          await (select(products)
                ..where((t) => t.id.equals(r.componentProductId)))
              .getSingleOrNull();
      if (p == null) continue;
      perPaket.putIfAbsent(r.bundleProductId, () => []).add(_keBahan(r, p));
    }
    return {
      for (final e in perPaket.entries)
        e.key: InfoPaket(
          hppResep: hppResepPaket(e.value),
          bisaPaket: bisaBerapaPaket(e.value),
          bahan: e.value,
        ),
    };
  }

  Future<InfoPaket?> infoPaket(String bundleProductId) async {
    final bahan = await resepPaket(bundleProductId);
    if (bahan.isEmpty) return null;
    return InfoPaket(
      hppResep: hppResepPaket(bahan),
      bisaPaket: bisaBerapaPaket(bahan),
      bahan: bahan,
    );
  }

  /// Jaga buyPrice baris paket = HPP resep terkini, supaya margin/BEP
  /// auto%, EDIT HARGA, dan laporan yang membaca buyPrice tetap benar.
  /// Bukan paket = tidak melakukan apa-apa. Mengembalikan HPP resep.
  Future<double> sinkronHppPaket(String bundleProductId) async {
    final bahan = await resepPaket(bundleProductId);
    if (bahan.isEmpty) {
      final p = await (select(products)
            ..where((t) => t.id.equals(bundleProductId)))
          .getSingleOrNull();
      return p?.buyPrice ?? 0;
    }
    final hpp = hppResepPaket(bahan);
    await (update(products)..where((t) => t.id.equals(bundleProductId)))
        .write(ProductsCompanion(
      buyPrice: Value(hpp),
      stock: const Value(0),
      updatedAt: Value(DateTime.now()),
      isSynced: const Value(false),
    ));
    return hpp;
  }

  /// Simpan resep paket (ganti total). Validasi: bahan tidak boleh
  /// paket itu sendiri, tidak boleh paket lain (hindari rekursi),
  /// qty per paket harus > 0. Bahan dobel digabung qty-nya.
  Future<void> simpanResep(
      String bundleProductId, List<(String, double)> bahan) async {
    final gabung = <String, double>{};
    for (final (id, qty) in bahan) {
      if (qty <= 0) throw Exception('Qty bahan per paket harus lebih dari 0');
      if (id == bundleProductId) {
        throw Exception('Paket tidak boleh berisi dirinya sendiri');
      }
      gabung[id] = (gabung[id] ?? 0) + qty;
    }
    if (gabung.isEmpty) throw Exception('Resep paket masih kosong');
    for (final id in gabung.keys) {
      if (await apakahPaket(id)) {
        final p = await (select(products)..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        throw Exception(
            '${p?.name ?? id} adalah paket juga; paket berisi paket belum didukung, isi dengan item bahannya langsung');
      }
    }
    await transaction(() async {
      await (delete(productBundleItems)
            ..where((t) => t.bundleProductId.equals(bundleProductId)))
          .go();
      for (final e in gabung.entries) {
        await into(productBundleItems).insert(ProductBundleItemsCompanion.insert(
          bundleProductId: bundleProductId,
          componentProductId: e.key,
          qtyPerBundle: Value(e.value),
          updatedAt: Value(DateTime.now()),
        ));
      }
    });
    await sinkronHppPaket(bundleProductId);
  }

  /// Hapus resep: barang kembali jadi barang biasa.
  Future<void> hapusResep(String bundleProductId) async {
    await (delete(productBundleItems)
          ..where((t) => t.bundleProductId.equals(bundleProductId)))
        .go();
  }
}
