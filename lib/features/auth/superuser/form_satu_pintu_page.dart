// [FORM-SATU-PINTU] Satu form sederhana untuk 4 pekerjaan:
//   1. Master Barang baru
//   2. Faktur Customer (penjualan, bisa lunas / piutang)
//   3. Supplier (faktur kulak + supplier baru)
//   4. Mutasi Stok (masuk / keluar / opname)
//
// PENTING: file ini HANYA form (UI). Tidak ada logika/algoritma baru.
// Semua simpan memakai jalur lama yang sudah ada:
//   - Barang   : productDao.createProductQuick + stockMutationDao.catatItemMasuk
//   - Faktur   : db.prosesTransaksiPenyimpanan (mutasi penjualan + piutang otomatis)
//   - Kulak    : db.prosesPembelianPenyimpanan (mutasi pembelian + hutang otomatis)
//   - Mutasi   : stockMutationDao.catatItemMasuk / catatItemKeluar / catatOpname
//   - Customer : customerDao.createCustomerFull
//   - Supplier : supplierDao.createSupplierFull
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:drift/drift.dart' hide Column;
import '../../../core/database/local_database.dart';
import '../../../core/security/paten_guard.dart';
import '../../../core/utils/auto_persen.dart';
import '../../../core/utils/kategori_barang.dart'; // satu daftar kategori bersama Draft Kilat // [AUTO%] margin & BEP di samping harga
import '../../../core/utils/pembagian_customer.dart'; // [TB-LEVEL] label customer
import 'widgets/sheet_bayar_kalender.dart'; // [BAYAR-KALENDER] metode DP

enum _Mode { barang, fakturCustomer, supplier, mutasi }

/// Kategori bayar tetap untuk customer DAN supplier.
const _kategoriBayar = [
  'Cash',
  'Tempo 30 Hari',
  'Tempo 45 Hari',
  'Tempo 60 Hari',
  'Tempo 90 Hari',
  'Tempo >90 Hari',
];

/// Satu baris item di faktur (customer / supplier).
class _Baris {
  final ProductData produk;
  final double qty;
  final double harga;
  // [DRAFT-KILAT] satuan terpilih di dialog baris faktur. Kosong/1 =
  // satuan dasar, perilaku persis seperti sebelum ada pemilih satuan.
  final String satuanNama;
  final double faktor;
  // [HARGA-FAKTUR] HPP + BEP per satuan terpilih, patokan subsidi
  // silang di faktur ini saja. Harga di bawah BEP ditolak simpan.
  final double hpp;
  final double bep;
  const _Baris(this.produk, this.qty, this.harga,
      {this.satuanNama = '', this.faktor = 1, this.hpp = 0, this.bep = 0});
  String get namaSatuan => satuanNama.isEmpty ? produk.unit : satuanNama;
  double get subtotal => qty * harga;
  double get laba => qty * (harga - hpp);
  bool get diBawahBepBaris => bep > 0 && harga < bep - 0.01;
}

class FormSatuPintuPage extends ConsumerStatefulWidget {
  /// 0=Barang, 1=Faktur Customer, 2=Supplier, 3=Mutasi
  final int modeAwal;
  /// true = langsung buka dialog Customer Baru (dari Shortcut 7).
  final bool customerBaruAwal;
  /// true = langsung tampil form Supplier Baru (dari Shortcut 7).
  final bool supplierBaruAwal;
  const FormSatuPintuPage({super.key, this.modeAwal = 0, this.customerBaruAwal = false, this.supplierBaruAwal = false});
  @override
  ConsumerState<FormSatuPintuPage> createState() => _FormSatuPintuState();
}

class _FormSatuPintuState extends ConsumerState<FormSatuPintuPage> {
  late _Mode _mode;
  bool _sibuk = false;

  // --- Mode Barang ---
  final _namaBarangC = TextEditingController();
  final _kodeBarangC = TextEditingController();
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

  // --- Mode Faktur Customer ---
  CustomerData? _customer; // null = Umum / eceran
  final List<_Baris> _itemJual = [];
  final _dibayarJualC = TextEditingController();
  // Kategori bayar: 0=Cash, 30/45/60/90=tempo hari, -1=tempo >90 (isi sendiri).
  int _tempoJualHari = 0;
  String _metodeJual = 'TUNAI'; // [BAYAR-KALENDER]
  final _tempoJualCustomC = TextEditingController(text: '120');

  // --- Mode Supplier ---
  bool _supplierBaru = false; // false = faktur kulak, true = supplier baru
  SupplierData? _supplier;
  final _noFakturSupplierC = TextEditingController();
  final List<_Baris> _itemBeli = [];
  final _dibayarBeliC = TextEditingController();
  int _tempoBeliHari = 0; // sama seperti _tempoJualHari
  String _metodeBeli = 'TUNAI'; // [BAYAR-KALENDER]
  final _tempoBeliCustomC = TextEditingController(text: '120');
  final _namaSupplierC = TextEditingController();
  final _waSupplierC = TextEditingController();
  final _kotaSupplierC = TextEditingController();
  final _alamatSupplierC = TextEditingController();
  String _kategoriSupplierBaru = 'Cash';

  // --- Mode Mutasi ---
  ProductData? _barangMutasi;
  String _jenisMutasi = 'masuk'; // masuk | keluar | opname
  final _qtyMutasiC = TextEditingController();
  final _hargaMutasiC = TextEditingController();
  final _rakMutasiC = TextEditingController();
  final _catatanMutasiC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _mode = _Mode.values[widget.modeAwal.clamp(0, 3)];
    _supplierBaru = widget.supplierBaruAwal;
    if (patenAktif) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final boleh = await _patenBoleh(tampilkanDialog: true);
        if (!boleh && mounted) Navigator.of(context).maybePop();
      });
    }
    if (widget.customerBaruAwal) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final baru = await _dialogCustomerBaru();
        if (baru != null && mounted) {
          setState(() {
            _customer = baru;
            _tempoJualHari = _tempoDariTeks(baru.paymentType);
          });
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _namaBarangC,
      _kodeBarangC,
      _satuanC,
      _rakC,
      _hppC,
      _jualUmumC,
      _jualT1C,
      _jualT2C,
      _jualT3C,
      _stokAwalC,
      _minStokC,
      _dibayarJualC,
      _tempoJualCustomC,
      _noFakturSupplierC,
      _dibayarBeliC,
      _tempoBeliCustomC,
      _namaSupplierC,
      _waSupplierC,
      _kotaSupplierC,
      _alamatSupplierC,
      _qtyMutasiC,
      _hargaMutasiC,
      _rakMutasiC,
      _catatanMutasiC,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------- alat bantu kecil ----------
  LocalDatabase get _db => ref.read(localDatabaseProvider);

  /// Uang: "20.000" -> 20000, "20000" -> 20000.
  double _uang(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll('.', '').replaceAll(',', '.')) ??
      0;

  /// Qty: boleh desimal, "1,5" -> 1.5.
  double _qty(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

  /// Display rupiah lengkap: titik ribuan + koma desimal.
  /// Contoh: 1000000 -> "Rp 1.000.000,00", 1500.5 -> "Rp 1.500,50".
  String _rp(double v) {
    final sen = (v.abs() * 100).round();
    final s = (sen ~/ 100).toString();
    final buf = StringBuffer(v < 0 ? '-Rp ' : 'Rp ');
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    buf.write(',${(sen % 100).toString().padLeft(2, '0')}');
    return buf.toString();
  }

  /// Angka awal untuk kolom uang, sudah berformat titik/koma.
  String _teksRupiah(double v) =>
      v <= 0 ? '' : _rp(v).substring(3);

  String _cap() {
    final n = DateTime.now();
    String dua(int x) => x.toString().padLeft(2, '0');
    return '${n.year}${dua(n.month)}${dua(n.day)}${dua(n.hour)}${dua(n.minute)}${dua(n.second)}${n.millisecond.toString().padLeft(3, '0')}';
  }

  Future<bool> _patenBoleh({bool tampilkanDialog = false}) async {
    if (!patenAktif) return true;
    final hasil = await PatenGuard.cek();
    if (!hasil.terkunci) return true;
    if (!mounted) return false;
    final alasan = hasil.alasan.isEmpty
        ? 'Masa trial $batasJamTrial jam habis.'
        : hasil.alasan;
    if (tampilkanDialog) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('APLIKASI TERKUNCI'),
          content: Text(alasan),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('KELUAR'),
            ),
          ],
        ),
      );
    } else {
      _pesan(alasan, error: true);
    }
    return false;
  }

  void _pesan(String teks, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(teks),
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF00A65A),
    ));
  }

  Widget _input(TextEditingController c, String label,
      {bool angka = false,
      bool uang = false,
      String? hint,
      void Function(String)? onChanged}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        keyboardType: (angka || uang)
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        // [RUPIAH] kolom uang memformat sendiri saat diketik:
        // 1000000 tampil 1.000.000, desimal pakai koma (1.500,50).
        inputFormatters: uang ? [_FormatRupiah()] : null,
        onChanged: onChanged,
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

  Widget _tombolSimpan(String label, Future<void> Function() aksi) {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: ElevatedButton(
        style:
            ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00A65A)),
        onPressed: _sibuk
            ? null
            : () async {
                setState(() => _sibuk = true);
                try {
                  await aksi();
                } catch (e) {
                  _pesan('Gagal: ${'$e'.replaceFirst('Exception: ', '')}', error: true);
                } finally {
                  if (mounted) setState(() => _sibuk = false);
                }
              },
        child: Text(_sibuk ? 'MENYIMPAN...' : label,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }

  /// Pilihan kategori bayar: Cash | 30 | 45 | 60 | 90 | >90 hari.
  /// Nilai -1 artinya tempo di atas 90 hari, harinya diisi sendiri.
  Widget _chipsTempo(int nilai, void Function(int) onPilih) {
    const pilihan = <(int, String)>[
      (0, 'Cash'),
      (30, '30 hari'),
      (45, '45 hari'),
      (60, '60 hari'),
      (90, '90 hari'),
      (-1, '>90 hari'),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: pilihan
            .map((e) => ChoiceChip(
                  label: Text(e.$2),
                  selected: nilai == e.$1,
                  onSelected: (_) => onPilih(e.$1),
                ))
            .toList(),
      ),
    );
  }

  /// Hari tempo sebenarnya: -1 dibaca dari isian sendiri.
  int _hariTempo(int nilai, TextEditingController customC) =>
      nilai == -1 ? _qty(customC).round() : nilai;

  /// Baca kategori dari teks lama customer/supplier, mis. 'Tempo 30 Hari'.
  int _tempoDariTeks(String? teks) {
    final t = (teks ?? '').toLowerCase();
    if (t.contains('>90') || t.contains('lebih')) return -1;
    if (t.contains('90')) return 90;
    if (t.contains('60')) return 60;
    if (t.contains('45')) return 45;
    if (t.contains('30')) return 30;
    if (t.contains('tempo')) return 30; // tempo lama 7/14 hari -> kategori terdekat
    return 0; // Tunai / Cash / kosong
  }

  String _tgl(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Widget _pilihTombol(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: const Icon(Icons.search),
          label: Align(alignment: Alignment.centerLeft, child: Text(label)),
        ),
      ),
    );
  }

  // ---------- pemilih (dialog cari) ----------
  Future<ProductData?> _pilihBarang() async {
    String q = '';
    return showDialog<ProductData>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Pilih Barang', style: TextStyle(fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: 'Ketik nama / kode / rak',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setD(() => q = v.toLowerCase()),
              ),
              Expanded(
                child: StreamBuilder<List<ProductData>>(
                  stream: _db.productDao.watchActiveProducts(),
                  builder: (c, snap) {
                    final semua = snap.data ?? [];
                    final list = semua
                        .where((p) =>
                            q.isEmpty ||
                            p.name.toLowerCase().contains(q) ||
                            (p.code ?? '').toLowerCase().contains(q) ||
                            (p.rackLocation ?? '').toLowerCase().contains(q))
                        .take(50)
                        .toList();
                    if (list.isEmpty) {
                      return Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          const Text('Barang tidak ada.'),
                          TextButton(
                            onPressed: () {
                              Navigator.pop(ctx);
                              setState(() => _mode = _Mode.barang);
                            },
                            child: const Text('Input barang baru dulu'),
                          ),
                        ]),
                      );
                    }
                    return ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final p = list[i];
                        return ListTile(
                          dense: true,
                          title: Text(p.name,
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                              '${p.code ?? '-'} • Stok ${p.stock} ${p.unit} • HPP ${_rp(p.buyPrice)}',
                              style: const TextStyle(fontSize: 11)),
                          onTap: () => Navigator.pop(ctx, p),
                        );
                      },
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
          ],
        ),
      ),
    );
  }

  Future<CustomerData?> _pilihCustomer() async {
    String q = '';
    return showDialog<CustomerData>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Pilih Customer', style: TextStyle(fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: 'Ketik nama / WA',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setD(() => q = v.toLowerCase()),
              ),
              Expanded(
                child: StreamBuilder<List<CustomerData>>(
                  stream: _db.customerDao.watchAllCustomers(),
                  builder: (c, snap) {
                    final list = (snap.data ?? [])
                        .where((e) =>
                            q.isEmpty ||
                            e.name.toLowerCase().contains(q) ||
                            (e.wa ?? '').contains(q))
                        .take(50)
                        .toList();
                    if (list.isEmpty)
                      return const Center(child: Text('Customer tidak ada.'));
                    return ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final e = list[i];
                        return ListTile(
                          dense: true,
                          title: Text(e.name,
                              style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                              '${labelTierTb(e.tierHarga)} • ${e.paymentType} • Piutang ${_rp(e.sisaHutang)}',
                              style: const TextStyle(fontSize: 11)),
                          onTap: () => Navigator.pop(ctx, e),
                        );
                      },
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final baru = await _dialogCustomerBaru();
                if (baru != null && ctx.mounted) Navigator.pop(ctx, baru);
              },
              child: const Text('+ Customer Baru'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
          ],
        ),
      ),
    );
  }

  Future<CustomerData?> _dialogCustomerBaru() async {
    final namaC = TextEditingController();
    final waC = TextEditingController();
    final kotaC = TextEditingController();
    String tier = 'Umum';
    String kategori = 'Cash';
    String? keSales;
    final daftarSales = await _db.userDao.watchAllSalesmen().first;
    if (!mounted) return null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface,
          title: const Text('Customer Baru', style: TextStyle(fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: namaC,
                  autofocus: true,
                  decoration:
                      const InputDecoration(labelText: 'Nama Customer *')),
              TextField(
                  controller: waC,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'No WA')),
              TextField(
                  controller: kotaC,
                  decoration: const InputDecoration(labelText: 'Kota')),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: tier,
                decoration: const InputDecoration(labelText: 'TB Level'),
                // [TB-LEVEL] Nilai tersimpan tetap lama (pemilihan
                // harga membacanya), tampilan TB Level.
                items: [
                  'Umum',
                  'Tier1 - Member',
                  'Tier2 - Grosir',
                  'Tier3 - Distributor'
                ]
                    .map((e) => DropdownMenuItem(
                        value: e, child: Text(labelTierTb(e))))
                    .toList(),
                onChanged: (v) => setD(() => tier = v ?? 'Umum'),
              ),
              DropdownButtonFormField<String>(
                value: kategori,
                decoration: const InputDecoration(labelText: 'Kategori Bayar'),
                items: _kategoriBayar
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setD(() => kategori = v ?? 'Cash'),
              ),
              // [PEMBAGIAN-CUSTOMER] Owner bebas memberi ke Sales siapa
              // atau Belum Dibagi; tambahan Owner langsung aktif.
              DropdownButtonFormField<String?>(
                value: keSales,
                decoration:
                    const InputDecoration(labelText: 'Berikan ke Sales'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Belum Dibagi')),
                  for (final u in daftarSales)
                    DropdownMenuItem<String?>(
                        value: u.id, child: Text(u.name)),
                ],
                onChanged: (v) => setD(() => keSales = v),
              ),
            ]),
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
      ),
    );
    if (ok != true || namaC.text.trim().isEmpty) return null;
    final id = await _db.customerDao.createCustomerFull(
      name: namaC.text.trim(),
      wa: waC.text.trim().isEmpty ? null : waC.text.trim(),
      kota: kotaC.text.trim().isEmpty ? null : kotaC.text.trim(),
      tierHarga: tier,
      paymentType: kategori,
      assignedSalesId: keSales,
    );
    return _db.customerDao.getCustomerById(id);
  }

  Future<SupplierData?> _pilihSupplier() async {
    String q = '';
    return showDialog<SupplierData>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Pilih Supplier', style: TextStyle(fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                    hintText: 'Ketik nama / WA',
                    prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setD(() => q = v.toLowerCase()),
              ),
              Expanded(
                child: StreamBuilder<List<SupplierData>>(
                  stream: _db.supplierDao.watchAll(),
                  builder: (c, snap) {
                    final list = (snap.data ?? [])
                        .where((e) =>
                            q.isEmpty ||
                            e.name.toLowerCase().contains(q) ||
                            (e.wa ?? '').contains(q))
                        .take(50)
                        .toList();
                    if (list.isEmpty)
                      return const Center(child: Text('Supplier tidak ada.'));
                    return ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (c, i) {
                        final e = list[i];
                        return ListTile(
                          dense: true,
                          title: Text(e.name,
                              style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                              '${e.kota ?? '-'} • ${e.paymentTerm} • ${e.wa ?? '-'}',
                              style: const TextStyle(fontSize: 11)),
                          onTap: () => Navigator.pop(ctx, e),
                        );
                      },
                    );
                  },
                ),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                setState(() => _supplierBaru = true);
              },
              child: const Text('+ Supplier Baru'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal')),
          ],
        ),
      ),
    );
  }

  /// Dialog qty + harga untuk satu baris faktur.
  /// [DRAFT-KILAT] Bila barang punya satuan tambahan (ikat/dus dari
  /// draft), muncul pemilih satuan: harga baris mengikuti satuan itu
  /// dan stok bergerak sebesar qty x isi satuan. Barang tanpa satuan
  /// tambahan: dialog persis seperti dulu.
  Future<_Baris?> _dialogBaris(
      ProductData p, double hargaAwal, String labelHarga,
      {bool jual = true, _Baris? awal}) async {
    final hargaMulai = hargaAwal;
    final satuanTambahan = await (_db.select(_db.productUnits)
          ..where((t) => t.productId.equals(p.id)))
        .get();
    // Pilihan: satuan dasar dulu, lalu satuan tambahan.
    // (nama, faktor isi, harga awal per satuan itu)
    final umum = p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice;
    final pilihan = <(String, double, double)>[
      (p.unit, 1, hargaMulai),
      for (final u in satuanTambahan)
        if (u.unitName.toLowerCase() != p.unit.toLowerCase())
          (
            u.unitName,
            u.conversion.toDouble(),
            jual
                // Harga jual satuan disesuaikan tier customer secara
                // proporsional dari harga dasar tier yang sedang aktif.
                ? (u.sellPriceUnit > 0
                    ? (umum > 0
                        ? u.sellPriceUnit * hargaAwal / umum
                        : u.sellPriceUnit)
                    : hargaAwal * u.conversion)
                // Kulak: harga beli satuan itu.
                : (u.buyPriceUnit > 0
                    ? u.buyPriceUnit
                    : p.buyPrice * u.conversion),
          ),
    ];
    var terpilih = 0;
    if (awal != null) {
      final idx = pilihan.indexWhere((e) => e.$1 == awal.namaSatuan);
      if (idx >= 0) terpilih = idx;
    }
    final qtyC = TextEditingController(
        text: awal == null ? '1' : awal.qty == awal.qty.roundToDouble() ? awal.qty.toInt().toString() : awal.qty.toString().replaceAll('.', ','));
    final hargaC = TextEditingController(
        text: _teksRupiah(awal?.harga ?? hargaMulai));
    // [HARGA-FAKTUR] Harga level hanya saran awal per faktur:
    // Umum/TB Level 2/1/TOP bisa dipilih, atau ketik bebas.
    // Kosong di master = ikut Umum, seperti jalur lama.
    double tierAtauUmum(double v) => v > 0 ? v : umum;
    final opsiLevel = <(String, double)>[
      ('Umum', umum),
      ('TB Level 2', tierAtauUmum(p.sellPriceTier1)),
      ('TB Level 1', tierAtauUmum(p.sellPriceTier2)),
      ('TB TOP LEVEL', tierAtauUmum(p.sellPriceTier3)),
    ];
    final hppDasar = p.buyPrice;
    final bepDasar = bepDariHpp(hppDasar);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(p.name, style: const TextStyle(fontSize: 14)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Stok sekarang: ${p.stock} ${p.unit}',
                style: const TextStyle(fontSize: 12, color: Colors.grey)),
            const SizedBox(height: 10),
            if (pilihan.length > 1) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 6, children: [
                  for (var i = 0; i < pilihan.length; i++)
                    ChoiceChip(
                      label: Text(pilihan[i].$2 == 1
                          ? pilihan[i].$1
                          : '${pilihan[i].$1} (isi ${pilihan[i].$2.round()})'),
                      selected: terpilih == i,
                      onSelected: (_) => setD(() {
                        terpilih = i;
                        hargaC.text = _teksRupiah(pilihan[i].$3);
                      }),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
                controller: qtyC,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                autofocus: true,
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(
                    labelText: pilihan.length > 1
                        ? 'Qty (${pilihan[terpilih].$1})'
                        : 'Qty')),
            if (jual) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final opsi in opsiLevel)
                    Builder(builder: (_) {
                      final skala = hargaAwal > 0
                          ? pilihan[terpilih].$3 / hargaAwal
                          : pilihan[terpilih].$2;
                      final hargaOpsi = opsi.$2 * skala;
                      final hargaKini = double.tryParse(hargaC.text
                              .replaceAll('.', '')
                              .replaceAll(',', '.')) ??
                          0;
                      return ChoiceChip(
                        label: Text('${opsi.$1} ${_rp(hargaOpsi)}',
                            style: const TextStyle(fontSize: 11)),
                        selected: (hargaKini - hargaOpsi).abs() < 0.5,
                        onSelected: (_) => setD(
                            () => hargaC.text = _teksRupiah(hargaOpsi)),
                      );
                    }),
                ]),
              ),
            ],
            TextField(
                controller: hargaC,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_FormatRupiah()],
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(
                    labelText: labelHarga, prefixText: 'Rp ')),
            if (jual)
              Builder(builder: (_) {
                final faktor = pilihan[terpilih].$2;
                final bepSatuan = bepDasar * faktor;
                final hargaKini = double.tryParse(hargaC.text
                        .replaceAll('.', '')
                        .replaceAll(',', '.')) ??
                    0;
                final qtyKini =
                    double.tryParse(qtyC.text.replaceAll(',', '.')) ?? 0;
                final bawah = bepSatuan > 0 && hargaKini < bepSatuan - 0.01;
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'HPP ${_rp(hppDasar * faktor)} · BEP ${_rp(bepSatuan)}'
                      '${bawah ? ' · di bawah BEP, simpan ditolak' : ' · laba baris ${_rp(qtyKini * (hargaKini - hppDasar * faktor))}'}',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              bawah ? FontWeight.bold : FontWeight.normal,
                          color: bawah
                              ? Colors.red.shade700
                              : Colors.grey.shade700),
                    ),
                  ),
                );
              }),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            ElevatedButton(
                onPressed: () {
                  if (jual) {
                    final hargaKini = double.tryParse(hargaC.text
                            .replaceAll('.', '')
                            .replaceAll(',', '.')) ??
                        0;
                    final bepSatuan = bepDasar * pilihan[terpilih].$2;
                    if (bepSatuan > 0 && hargaKini < bepSatuan - 0.01) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                          content: Text(
                              'Harga ${p.name} di bawah BEP ${_rp(bepSatuan)}, simpan ditolak')));
                      return;
                    }
                  }
                  Navigator.pop(ctx, true);
                },
                child: Text(awal == null ? 'Tambah' : 'Simpan')),
          ],
        ),
      ),
    );
    if (ok != true) return null;
    final qty = double.tryParse(qtyC.text.replaceAll(',', '.')) ?? 0;
    final harga =
        double.tryParse(hargaC.text.replaceAll('.', '').replaceAll(',', '.')) ??
            0;
    if (qty <= 0 || harga <= 0) {
      _pesan('Qty dan harga harus lebih dari 0', error: true);
      return null;
    }
    final bepSatuan = bepDasar * pilihan[terpilih].$2;
    if (jual && bepSatuan > 0 && harga < bepSatuan - 0.01) {
      _pesan('Harga ${p.name} di bawah BEP ${_rp(bepSatuan)}, simpan ditolak',
          error: true);
      return null;
    }
    return _Baris(p, qty, harga,
        satuanNama: pilihan[terpilih].$1,
        faktor: pilihan[terpilih].$2,
        hpp: hppDasar * pilihan[terpilih].$2,
        bep: bepSatuan);
  }

  List<Widget> _daftarBaris(List<_Baris> items, {bool jual = false}) {
    if (items.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('Belum ada item. Tekan Tambah Barang.',
              style: TextStyle(color: Colors.grey, fontSize: 12)),
        ),
      ];
    }
    return items.asMap().entries.map((e) {
      final b = e.value;
      return Card(
        child: ListTile(
          dense: true,
          // [HARGA-FAKTUR] Tap baris jual = edit qty/harga faktur ini.
          onTap: jual
              ? () async {
                  final baru = await _dialogBaris(
                      b.produk, _hargaTier(b.produk), 'Harga Jual',
                      awal: b);
                  if (baru != null) {
                    setState(() => items[e.key] = baru);
                  }
                }
              : null,
          title: Text(
              '${b.produk.name}  x${b.qty}${b.faktor != 1 ? ' ${b.namaSatuan}' : ''}',
              style: const TextStyle(fontSize: 13)),
          subtitle: Text(
              jual
                  ? '${_rp(b.harga)} / ${b.namaSatuan} · BEP ${_rp(b.bep)}${b.diBawahBepBaris ? ' · di bawah BEP' : ''} · laba ${_rp(b.laba)}'
                  : '${_rp(b.harga)} / ${b.namaSatuan}',
              style: TextStyle(
                  fontSize: 11,
                  color: b.diBawahBepBaris ? Colors.red.shade700 : null,
                  fontWeight:
                      b.diBawahBepBaris ? FontWeight.bold : FontWeight.normal)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(_rp(b.subtotal),
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: b.diBawahBepBaris ? Colors.red.shade700 : null)),
            IconButton(
              icon: const Icon(Icons.delete, color: Colors.red, size: 20),
              onPressed: () => setState(() => items.remove(b)),
            ),
          ]),
        ),
      );
    }).toList();
  }

  Widget _kotakTotal(String label, double nilai, {Color? warna}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(fontSize: 13)),
        Text(_rp(nilai),
            style: TextStyle(
                fontSize: 15, fontWeight: FontWeight.bold, color: warna)),
      ]),
    );
  }

  // ---------- 1. MASTER BARANG ----------
  List<Widget> _formBarang() {
    return [
      const Text(
        'Barang baru. Stok awal dicatat sebagai mutasi masuk, jadi kartu stok langsung nyambung. Harga TB Level kosong = ikut TB Level 3.',
        style: TextStyle(fontSize: 12, color: Colors.grey),
      ),
      const SizedBox(height: 12),
      _input(_namaBarangC, 'Nama Barang *'),
      Row(children: [
        Expanded(
            child:
                _input(_kodeBarangC, 'Kode / SKU', hint: 'Kosong = otomatis')),
        const SizedBox(width: 8),
        Expanded(child: _input(_satuanC, 'Satuan')),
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
              items: kategoriBarang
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
      Row(children: [
        Expanded(child: _input(_hppC, 'Harga Beli / HPP',
            uang: true, onChanged: (_) => setState(() {}))),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualUmumC, 'Jual TB Level 3',
            uang: true, onChanged: (_) => setState(() {}))),
      ]),
      Row(children: [
        Expanded(child: _input(_jualT1C, 'Jual TB Level 2',
            uang: true, onChanged: (_) => setState(() {}))),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualT2C, 'Jual TB Level 1',
            uang: true, onChanged: (_) => setState(() {}))),
        const SizedBox(width: 8),
        Expanded(child: _input(_jualT3C, 'Jual TB Top Level',
            uang: true, onChanged: (_) => setState(() {}))),
      ]),
      _barisAutoPersen(),
      Row(children: [
        Expanded(child: _input(_stokAwalC, 'Stok Awal', angka: true)),
        const SizedBox(width: 8),
        Expanded(child: _input(_minStokC, 'Min Stok', angka: true)),
      ]),
      _tombolSimpan('SIMPAN BARANG', _simpanBarang),
    ];
  }

  /// [AUTO%] Persen margin di samping harga form manual. Hanya
  /// menampilkan persen + penanda BEP (HPP x 110%), tidak mengisi
  /// harga otomatis. Tier kosong ikut Jual Umum seperti simpan lama.
  Widget _barisAutoPersen() {
    final hpp = _uang(_hppC);
    if (hpp <= 0) return const SizedBox.shrink();
    final umum = _uang(_jualUmumC);
    double tier(TextEditingController c) {
      final v = _uang(c);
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
          child: Text('BEP ${_rp(bepDariHpp(hpp))}',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
        ),
        persen('TB Level 3', umum),
        persen('TB Level 2', tier(_jualT1C)),
        persen('TB Level 1', tier(_jualT2C)),
        persen('TB Top Level', tier(_jualT3C)),
      ]),
    );
  }

  Future<void> _simpanBarang() async {
    final nama = _namaBarangC.text.trim();
    if (nama.isEmpty) {
      _pesan('Nama barang wajib diisi', error: true);
      return;
    }
    final kode = _kodeBarangC.text.trim();
    if (kode.isNotEmpty && await _db.productDao.getByCode(kode) != null) {
      _pesan('Kode $kode sudah dipakai barang lain', error: true);
      return;
    }
    final hpp = _uang(_hppC);
    final umum = _uang(_jualUmumC);
    double tier(TextEditingController c) {
      final v = _uang(c);
      return v > 0 ? v : umum;
    }

    // Jalur lama: buat master dengan stok 0 dulu...
    final id = await _db.productDao.createProductQuick(
      name: nama,
      code: kode.isEmpty ? null : kode,
      stock: 0,
      buyPrice: hpp,
      rackLocation: _rakC.text.trim().isEmpty ? null : _rakC.text.trim(),
      categoryId: _kategori,
    );
    // ...harga jual + satuan + min stok dilengkapi di baris yang sama.
    await (_db.update(_db.products)..where((t) => t.id.equals(id))).write(
      ProductsCompanion(
        sellPriceGeneral: Value(umum),
        sellPrice: Value(umum),
        sellPriceTier1: Value(tier(_jualT1C)),
        sellPriceTier2: Value(tier(_jualT2C)),
        sellPriceTier3: Value(tier(_jualT3C)),
        unit:
            Value(_satuanC.text.trim().isEmpty ? 'Pcs' : _satuanC.text.trim()),
        minStock: Value(_qty(_minStokC)),
        updatedAt: Value(DateTime.now()),
        isSynced: const Value(false),
      ),
    );
    // Stok awal lewat mutasi lama, bukan ditulis langsung ke kolom stok.
    final stokAwal = _qty(_stokAwalC);
    if (stokAwal > 0) {
      await _db.stockMutationDao.catatItemMasuk(
        productId: id,
        qty: stokAwal,
        hargaBeli: hpp,
        refNo: 'AWAL-${_cap()}',
        userId: 'owner-01',
        notes: 'Stok awal master barang',
        newRack: _rakC.text.trim().isEmpty ? null : _rakC.text.trim(),
      );
    }
    _pesan(
        'Barang $nama tersimpan${stokAwal > 0 ? ', stok awal $stokAwal masuk mutasi' : ''}');
    setState(() {
      _namaBarangC.clear();
      _kodeBarangC.clear();
      _hppC.clear();
      _jualUmumC.clear();
      _jualT1C.clear();
      _jualT2C.clear();
      _jualT3C.clear();
      _stokAwalC.text = '0';
    });
  }

  // ---------- 2. FAKTUR CUSTOMER ----------
  int get _tierCustomer {
    final t = _customer?.tierHarga ?? '';
    if (t.contains('Tier3')) return 3;
    if (t.contains('Tier2')) return 2;
    return 1;
  }

  double _hargaTier(ProductData p) {
    final umum = p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice;
    final v = _tierCustomer == 3
        ? p.sellPriceTier3
        : _tierCustomer == 2
            ? p.sellPriceTier2
            : p.sellPriceTier1;
    return v > 0 ? v : umum;
  }

  List<Widget> _formFakturCustomer() {
    final total = _itemJual.fold(0.0, (s, b) => s + b.subtotal);
    final cash = _tempoJualHari == 0;
    final dibayar = cash
        ? total
        : (_dibayarJualC.text.trim().isEmpty ? 0.0 : _uang(_dibayarJualC));
    final sisa = total - dibayar > 0 ? total - dibayar : 0.0;
    final hariTempo = _hariTempo(_tempoJualHari, _tempoJualCustomC);
    return [
      const Text(
        'Penjualan ke customer. Stok berkurang dan piutang tercatat otomatis lewat jalur lama. Cash = lunas sekarang, tempo = sisa jadi piutang.',
        style: TextStyle(fontSize: 12, color: Colors.grey),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: _pilihTombol(
            _customer == null
                ? 'Customer: Umum (TB Level 3)'
                : 'Customer: ${_customer!.name} (${labelTierTb(_customer!.tierHarga)})',
            () async {
              final c = await _pilihCustomer();
              if (c != null) {
                setState(() {
                  _customer = c;
                  _tempoJualHari = _tempoDariTeks(c.paymentType);
                });
              }
            },
          ),
        ),
        if (_customer != null)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Jadi customer umum',
            onPressed: () => setState(() {
              _customer = null;
              _tempoJualHari = 0;
            }),
          ),
      ]),
      ..._daftarBaris(_itemJual, jual: true),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Tambah Barang'),
          onPressed: () async {
            final p = await _pilihBarang();
            if (p == null) return;
            final baris = await _dialogBaris(p, _hargaTier(p), 'Harga Jual');
            if (baris != null) setState(() => _itemJual.add(baris));
          },
        ),
      ),
      const SizedBox(height: 10),
      _kotakTotal('Total', total),
      if (_itemJual.isNotEmpty)
        _kotakTotal('Laba Total Faktur',
            _itemJual.fold(0.0, (s, b) => s + b.laba),
            warna: _itemJual.fold(0.0, (s, b) => s + b.laba) < 0
                ? Colors.red
                : Colors.green.shade700),
      const Text('Kategori Bayar',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      _chipsTempo(_tempoJualHari, (v) => setState(() => _tempoJualHari = v)),
      if (_tempoJualHari == -1)
        _input(_tempoJualCustomC, 'Tempo Berapa Hari? (di atas 90)',
            angka: true, onChanged: (_) => setState(() {})),
      if (!cash)
        _input(_dibayarJualC, 'DP / Dibayar Awal',
            uang: true,
            hint: 'Kosong = belum bayar sama sekali',
            onChanged: (_) => setState(() {})),
      if (dibayar > 0)
        PilihanMetodeBayar(
            metode: _metodeJual,
            onPilih: (m) => setState(() => _metodeJual = m)),
      if (sisa > 0) ...[
        _kotakTotal('Sisa Piutang', sisa, warna: Colors.red),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
              'Jatuh tempo: ${_tgl(DateTime.now().add(Duration(days: hariTempo)))} ($hariTempo hari)',
              style: const TextStyle(fontSize: 12)),
        ),
        if (_customer == null)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('Ada sisa piutang: pilih customer dulu.',
                style: TextStyle(color: Colors.red, fontSize: 12)),
          ),
      ],
      _tombolSimpan('SIMPAN FAKTUR CUSTOMER', _simpanFakturCustomer),
    ];
  }

  Future<void> _simpanFakturCustomer() async {
    if (!await _patenBoleh()) return;
    if (_itemJual.isEmpty) {
      _pesan('Item masih kosong', error: true);
      return;
    }
    // [HARGA-FAKTUR] BEP merah menolak simpan, subsidi silang
    // bermain di atas BEP.
    for (final b in _itemJual) {
      if (b.diBawahBepBaris) {
        _pesan(
            'Harga ${b.produk.name} di bawah BEP ${_rp(b.bep)}, simpan ditolak',
            error: true);
        return;
      }
    }
    final total = _itemJual.fold(0.0, (s, b) => s + b.subtotal);
    final cash = _tempoJualHari == 0;
    final hariTempo = _hariTempo(_tempoJualHari, _tempoJualCustomC);
    if (_tempoJualHari == -1 && hariTempo <= 90) {
      _pesan('Kategori >90 hari harus diisi di atas 90', error: true);
      return;
    }
    final dibayar = cash
        ? total
        : (_dibayarJualC.text.trim().isEmpty ? 0.0 : _uang(_dibayarJualC));
    final sisa = total - dibayar > 0 ? total - dibayar : 0.0;
    final kembali = dibayar - total > 0 ? dibayar - total : 0.0;
    if (sisa > 0 && _customer == null) {
      _pesan('Sisa piutang butuh customer, pilih customer dulu', error: true);
      return;
    }
    final invoice = 'TRX-${_cap()}';
    // Jalur lama: header + item + mutasi penjualan + piutang dalam 1 transaksi.
    try {
    await _db.prosesTransaksiPenyimpanan(
      dataTransaksi: TransactionsCompanion.insert(
        id: invoice,
        invoiceNo: invoice,
        customerId: Value(_customer?.id),
        salesId: const Value('owner-01'),
        subtotal: total,
        grandTotal: total,
        payAmount: Value(dibayar),
        remainingDebt: Value(sisa),
        changeAmount: Value(kembali),
        paymentMethod: Value(dibayar > 0 ? _metodeJual.toLowerCase() : 'credit'),
        status:
            Value(sisa <= 0 ? 'paid' : (dibayar > 0 ? 'partial' : 'unpaid')),
        dueDate: Value(
            sisa > 0 ? DateTime.now().add(Duration(days: hariTempo)) : null),
      ),
      itemTransaksi: _itemJual.asMap().entries
          .map((e) => TransactionItemsCompanion.insert(
                id: '$invoice-${e.key}-${e.value.produk.id}',
                transactionId: invoice,
                productId: e.value.produk.id,
                productName: e.value.produk.name,
                // [DRAFT-KILAT] satuan terpilih tercatat apa adanya.
                unit: e.value.namaSatuan,
                quantity: e.value.qty,
                // [FIX-NULL] jalur lama membaca conversionFactor.value;
                // tanpa diisi, nilainya null dan simpan gagal cast double.
                // [DRAFT-KILAT] faktor = isi satuan terpilih (1 = dasar),
                // stok berkurang qty x faktor lewat jalur lama.
                conversionFactor: Value(e.value.faktor),
                buyPriceAtTransaction: Value(e.value.produk.buyPrice),
                tier1Price: e.value.produk.sellPriceTier1,
                tier2Price: e.value.produk.sellPriceTier2,
                tier3Price: e.value.produk.sellPriceTier3,
                selectedTier: Value(_tierCustomer),
                appliedTierPrice: e.value.harga,
                subtotal: e.value.subtotal,
              ))
          .toList(),
    );
    } catch (e) {
      _pesan('Gagal: ${'$e'.replaceFirst('Exception: ', '')}', error: true);
      return;
    }
    _pesan('Faktur $invoice tersimpan, total ${_rp(total)}'
        '${sisa > 0 ? ', sisa piutang ${_rp(sisa)} tempo $hariTempo hari' : ', lunas'}');
    setState(() {
      _itemJual.clear();
      _dibayarJualC.clear();
      _tempoJualHari = 0;
    });
  }

  // ---------- 3. SUPPLIER ----------
  List<Widget> _formSupplier() {
    return [
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: const Text('Faktur Kulak'),
          selected: !_supplierBaru,
          onSelected: (_) => setState(() => _supplierBaru = false),
        ),
        ChoiceChip(
          label: const Text('Supplier Baru'),
          selected: _supplierBaru,
          onSelected: (_) => setState(() => _supplierBaru = true),
        ),
      ]),
      const SizedBox(height: 14),
      if (_supplierBaru) ..._formSupplierBaru() else ..._formFakturSupplier(),
    ];
  }

  List<Widget> _formSupplierBaru() {
    return [
      _input(_namaSupplierC, 'Nama Supplier *'),
      _input(_waSupplierC, 'No WA', angka: true),
      _input(_kotaSupplierC, 'Kota'),
      _input(_alamatSupplierC, 'Alamat'),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          value: _kategoriSupplierBaru,
          decoration: const InputDecoration(
              labelText: 'Kategori Bayar', border: OutlineInputBorder()),
          items: _kategoriBayar
              .map((e) => DropdownMenuItem(value: e, child: Text(e)))
              .toList(),
          onChanged: (v) =>
              setState(() => _kategoriSupplierBaru = v ?? 'Cash'),
        ),
      ),
      _tombolSimpan('SIMPAN SUPPLIER', () async {
        final nama = _namaSupplierC.text.trim();
        if (nama.isEmpty) {
          _pesan('Nama supplier wajib diisi', error: true);
          return;
        }
        final id = await _db.supplierDao.createSupplierFull(
          name: nama,
          wa: _waSupplierC.text.trim().isEmpty
              ? null
              : _waSupplierC.text.trim(),
          kota: _kotaSupplierC.text.trim().isEmpty
              ? null
              : _kotaSupplierC.text.trim(),
          address: _alamatSupplierC.text.trim().isEmpty
              ? null
              : _alamatSupplierC.text.trim(),
          paymentTerm: _kategoriSupplierBaru,
        );
        final baru = await (_db.select(_db.suppliers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        _pesan('Supplier $nama tersimpan');
        setState(() {
          _supplier = baru;
          _tempoBeliHari = _tempoDariTeks(_kategoriSupplierBaru);
          _kategoriSupplierBaru = 'Cash';
          _supplierBaru = false;
          _namaSupplierC.clear();
          _waSupplierC.clear();
          _kotaSupplierC.clear();
          _alamatSupplierC.clear();
        });
      }),
    ];
  }

  List<Widget> _formFakturSupplier() {
    final total = _itemBeli.fold(0.0, (s, b) => s + b.subtotal);
    final cash = _tempoBeliHari == 0;
    final dibayar = cash
        ? total
        : (_dibayarBeliC.text.trim().isEmpty ? 0.0 : _uang(_dibayarBeliC));
    final sisa = total - dibayar > 0 ? total - dibayar : 0.0;
    final hariTempo = _hariTempo(_tempoBeliHari, _tempoBeliCustomC);
    return [
      const Text(
        'Kulak dari supplier. Stok bertambah, HPP rata-rata dan hutang tercatat otomatis lewat jalur lama. Cash = lunas sekarang, tempo = sisa jadi hutang.',
        style: TextStyle(fontSize: 12, color: Colors.grey),
      ),
      const SizedBox(height: 12),
      _pilihTombol(
        _supplier == null ? 'Pilih Supplier *' : 'Supplier: ${_supplier!.name}',
        () async {
          final s = await _pilihSupplier();
          if (s != null) {
            setState(() {
              _supplier = s;
              _tempoBeliHari = _tempoDariTeks(s.paymentTerm);
            });
          }
        },
      ),
      _input(_noFakturSupplierC, 'No Faktur Supplier',
          hint: 'Kosong = otomatis'),
      ..._daftarBaris(_itemBeli),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.add),
          label: const Text('Tambah Barang'),
          onPressed: () async {
            final p = await _pilihBarang();
            if (p == null) return;
            final baris =
                await _dialogBaris(p, p.buyPrice, 'Harga Beli', jual: false);
            if (baris != null) setState(() => _itemBeli.add(baris));
          },
        ),
      ),
      const SizedBox(height: 10),
      _kotakTotal('Total', total),
      const Text('Kategori Bayar',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      _chipsTempo(_tempoBeliHari, (v) => setState(() => _tempoBeliHari = v)),
      if (_tempoBeliHari == -1)
        _input(_tempoBeliCustomC, 'Tempo Berapa Hari? (di atas 90)',
            angka: true, onChanged: (_) => setState(() {})),
      if (!cash)
        _input(_dibayarBeliC, 'DP / Dibayar Awal',
            uang: true,
            hint: 'Kosong = belum bayar sama sekali',
            onChanged: (_) => setState(() {})),
      if (dibayar > 0)
        PilihanMetodeBayar(
            metode: _metodeBeli,
            onPilih: (m) => setState(() => _metodeBeli = m)),
      if (sisa > 0) ...[
        _kotakTotal('Sisa Hutang', sisa, warna: Colors.red),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
              'Jatuh tempo: ${_tgl(DateTime.now().add(Duration(days: hariTempo)))} ($hariTempo hari)',
              style: const TextStyle(fontSize: 12)),
        ),
      ],
      _tombolSimpan('SIMPAN FAKTUR SUPPLIER', _simpanFakturSupplier),
    ];
  }

  Future<void> _simpanFakturSupplier() async {
    if (!await _patenBoleh()) return;
    if (_supplier == null) {
      _pesan('Pilih supplier dulu', error: true);
      return;
    }
    if (_itemBeli.isEmpty) {
      _pesan('Item masih kosong', error: true);
      return;
    }
    final total = _itemBeli.fold(0.0, (s, b) => s + b.subtotal);
    final hariTempo = _hariTempo(_tempoBeliHari, _tempoBeliCustomC);
    if (_tempoBeliHari == -1 && hariTempo <= 90) {
      _pesan('Kategori >90 hari harus diisi di atas 90', error: true);
      return;
    }
    var dibayar = _tempoBeliHari == 0
        ? total
        : (_dibayarBeliC.text.trim().isEmpty ? 0.0 : _uang(_dibayarBeliC));
    if (dibayar > total) dibayar = total;
    final sisa = total - dibayar;
    final invoice = _noFakturSupplierC.text.trim().isEmpty
        ? 'KULAK-${_cap()}'
        : _noFakturSupplierC.text.trim();
    final dup = await (_db.select(_db.purchases)
          ..where((t) => t.invoiceNo.equals(invoice)))
        .getSingleOrNull();
    if (dup != null) {
      _pesan('Faktur $invoice sudah ada, jangan dobel', error: true);
      return;
    }
    // Jalur lama saja. DP cukup lewat paidAmount/debtAmount di sini,
    // jangan bayar angsuran lagi sesudahnya (nanti hutang terpotong dua kali).
    await _db.prosesPembelianPenyimpanan(
      dataPembelian: PurchasesCompanion.insert(
        id: invoice,
        invoiceNo: invoice,
        supplierId: _supplier!.id,
        userId: 'owner-01',
        totalAmount: total,
        paidAmount: Value(dibayar),
        debtAmount: Value(sisa),
        paymentMethod:
            Value(dibayar > 0 ? _metodeBeli.toLowerCase() : 'tempo'),
        dueDate: Value(
            sisa > 0 ? DateTime.now().add(Duration(days: hariTempo)) : null),
        status: Value(sisa > 0 ? 'belum_lunas' : 'lunas'),
      ),
      itemPembelian: _itemBeli.asMap().entries
          .map((e) => PurchaseItemsCompanion.insert(
                id: '$invoice-${e.key}-${e.value.produk.id}',
                purchaseId: invoice,
                productId: e.value.produk.id,
                quantity: e.value.qty,
                // [DRAFT-KILAT] satuan terpilih tercatat apa adanya.
                unitName: Value(e.value.namaSatuan),
                // [FIX-NULL] sama seperti faktur customer di atas.
                // [DRAFT-KILAT] faktor = isi satuan terpilih (1 = dasar),
                // stok bertambah qty x faktor lewat jalur lama.
                conversionFactor: Value(e.value.faktor),
                buyPrice: e.value.harga,
                subtotal: e.value.subtotal,
              ))
          .toList(),
    );
    _pesan('Faktur $invoice tersimpan, total ${_rp(total)}'
        '${sisa > 0 ? ', sisa hutang ${_rp(sisa)} tempo $hariTempo hari' : ', lunas'}');
    setState(() {
      _itemBeli.clear();
      _dibayarBeliC.clear();
      _noFakturSupplierC.clear();
      _tempoBeliHari = 0;
    });
  }

  // ---------- 4. MUTASI STOK ----------
  List<Widget> _formMutasi() {
    final p = _barangMutasi;
    final fisik = _qty(_qtyMutasiC);
    return [
      const Text(
        'Masuk, keluar, atau opname satu barang. Semua tercatat di kartu stok lewat jalur lama.',
        style: TextStyle(fontSize: 12, color: Colors.grey),
      ),
      const SizedBox(height: 12),
      _pilihTombol(
        p == null
            ? 'Pilih Barang *'
            : '${p.name} • Stok ${p.stock} ${p.unit} • HPP ${_rp(p.buyPrice)}',
        () async {
          final b = await _pilihBarang();
          if (b != null) {
            setState(() {
              _barangMutasi = b;
              _hargaMutasiC.text =
                  _teksRupiah(b.buyPrice);
              _rakMutasiC.text = b.rackLocation ?? '';
            });
          }
        },
      ),
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: const Text('Masuk (+)'),
          selected: _jenisMutasi == 'masuk',
          onSelected: (_) => setState(() => _jenisMutasi = 'masuk'),
        ),
        ChoiceChip(
          label: const Text('Keluar (-)'),
          selected: _jenisMutasi == 'keluar',
          onSelected: (_) => setState(() => _jenisMutasi = 'keluar'),
        ),
        ChoiceChip(
          label: const Text('Opname (fisik)'),
          selected: _jenisMutasi == 'opname',
          onSelected: (_) => setState(() => _jenisMutasi = 'opname'),
        ),
      ]),
      const SizedBox(height: 14),
      _input(
        _qtyMutasiC,
        _jenisMutasi == 'opname'
            ? 'Stok Fisik Sekarang'
            : _jenisMutasi == 'masuk'
                ? 'Qty Masuk'
                : 'Qty Keluar',
        angka: true,
        onChanged: (_) => setState(() {}),
      ),
      if (_jenisMutasi == 'opname' &&
          p != null &&
          _qtyMutasiC.text.trim().isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Stok program ${p.stock}, fisik $fisik, selisih ${fisik - p.stock}',
            style: TextStyle(
                fontSize: 12,
                color: fisik - p.stock == 0 ? Colors.green : Colors.red,
                fontWeight: FontWeight.bold),
          ),
        ),
      if (_jenisMutasi == 'masuk')
        _input(_hargaMutasiC, 'Harga Beli / HPP Masuk', uang: true),
      if (_jenisMutasi != 'keluar') _input(_rakMutasiC, 'Rak (opsional)'),
      _input(_catatanMutasiC, 'Catatan / Alasan',
          hint: _jenisMutasi == 'keluar' ? 'Rusak / Hilang / Sample' : null),
      _tombolSimpan('SIMPAN MUTASI', _simpanMutasi),
    ];
  }

  Future<void> _simpanMutasi() async {
    final p = _barangMutasi;
    if (p == null) {
      _pesan('Pilih barang dulu', error: true);
      return;
    }
    final qty = _qty(_qtyMutasiC);
    final catatan = _catatanMutasiC.text.trim().isEmpty
        ? null
        : _catatanMutasiC.text.trim();
    final rak =
        _rakMutasiC.text.trim().isEmpty ? null : _rakMutasiC.text.trim();
    if (_jenisMutasi == 'opname') {
      if (_qtyMutasiC.text.trim().isEmpty) {
        _pesan('Isi stok fisik dulu', error: true);
        return;
      }
      if (qty < 0) {
        _pesan('Stok fisik tidak boleh minus', error: true);
        return;
      }
      await _db.stockMutationDao.catatOpname(
        productId: p.id,
        stokFisik: qty,
        refNo: 'OPN-${_cap()}',
        userId: 'owner-01',
        notes: catatan,
        newRack: rak,
      );
    } else {
      if (qty <= 0) {
        _pesan('Qty harus lebih dari 0', error: true);
        return;
      }
      if (_jenisMutasi == 'masuk') {
        await _db.stockMutationDao.catatItemMasuk(
          productId: p.id,
          qty: qty,
          hargaBeli: _uang(_hargaMutasiC),
          refNo: 'IN-${_cap()}',
          userId: 'owner-01',
          notes: catatan,
          newRack: rak,
        );
      } else {
        await _db.stockMutationDao.catatItemKeluar(
          productId: p.id,
          qty: qty,
          refNo: 'OUT-${_cap()}',
          userId: 'owner-01',
          notes: catatan,
        );
      }
    }
    final segar = await _db.productDao.getProductById(p.id);
    _pesan(
        'Mutasi ${p.name} tersimpan, stok sekarang ${segar?.stock} ${p.unit}');
    setState(() {
      _barangMutasi = segar;
      _qtyMutasiC.clear();
      _catatanMutasiC.clear();
    });
  }

  // ---------- rangka halaman ----------
  @override
  Widget build(BuildContext context) {
    final chips = <(_Mode, String, IconData)>[
      (_Mode.barang, 'Barang', Icons.inventory_2_rounded),
      (_Mode.fakturCustomer, 'Faktur Customer', Icons.receipt_long_rounded),
      (_Mode.supplier, 'Supplier', Icons.local_shipping_rounded),
      (_Mode.mutasi, 'Mutasi Stok', Icons.swap_horiz_rounded),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kasir Terpadu',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF00A65A),
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: chips
                .map((c) => ChoiceChip(
                      avatar: Icon(c.$3, size: 18),
                      label: Text(c.$2),
                      selected: _mode == c.$1,
                      onSelected: (_) => setState(() => _mode = c.$1),
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),
          if (_mode == _Mode.barang) ..._formBarang(),
          if (_mode == _Mode.fakturCustomer) ..._formFakturCustomer(),
          if (_mode == _Mode.supplier) ..._formSupplier(),
          if (_mode == _Mode.mutasi) ..._formMutasi(),
        ],
      ),
    );
  }
}


/// [RUPIAH] Memformat kolom uang sambil diketik, gaya Indonesia:
/// titik untuk ribuan, koma untuk desimal (maksimal 2 angka sen).
/// Ketik 1000000 -> tampil 1.000.000; ketik 1500,5 -> 1.500,5.
/// Nilai bacanya tetap lewat _uang() yang membuang titik dan
/// mengubah koma jadi titik desimal, jadi logika tidak berubah.
class _FormatRupiah extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue lama, TextEditingValue baru) {
    var teks = baru.text.replaceAll(RegExp(r'[^0-9,]'), '');
    if (teks.isEmpty) return const TextEditingValue(text: '');
    final koma = teks.indexOf(',');
    String bulat;
    String? desimal;
    if (koma >= 0) {
      bulat = teks.substring(0, koma).replaceAll(',', '');
      desimal = teks.substring(koma + 1).replaceAll(',', '');
      if (desimal.length > 2) desimal = desimal.substring(0, 2);
    } else {
      bulat = teks;
    }
    bulat = bulat.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (bulat.isEmpty) bulat = '0';
    final buf = StringBuffer();
    for (var i = 0; i < bulat.length; i++) {
      if (i > 0 && (bulat.length - i) % 3 == 0) buf.write('.');
      buf.write(bulat[i]);
    }
    if (desimal != null) buf.write(',$desimal');
    final hasil = buf.toString();
    return TextEditingValue(
      text: hasil,
      selection: TextSelection.collapsed(offset: hasil.length),
    );
  }
}
