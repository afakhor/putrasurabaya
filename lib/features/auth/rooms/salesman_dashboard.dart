import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/dashboard_salesman.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import 'package:ud_putra_kasir/core/utils/paket_rakit.dart';

/// [DASHBOARD-SALESMAN] Tile besar Omset, Stock Update, Customer.
/// Tap tile masuk sheet, tap × kanan atas tutup kembali Dashboard.
/// Data nyata lokal milik Salesman ini; tanpa HPP/margin/laba/supplier.
class SalesmanDashboard extends ConsumerStatefulWidget {
  final UserData user;
  final Widget bawah;
  final VoidCallback onTambahCustomer;
  const SalesmanDashboard({
    super.key,
    required this.user,
    required this.bawah,
    required this.onTambahCustomer,
  });

  @override
  ConsumerState<SalesmanDashboard> createState() => _State();
}

class _Data {
  final List<OmsetTx> omsetTx;
  final List<TransactionData> txSaya;
  final List<ProductData> produk;
  final Map<String, List<ProductBundleItemData>> resep;
  final Map<String, double> qtySaya30;
  final Map<String, double> qtyTeam30;
  final List<ReceivableData> piutangSaya;
  final List<CustomerData> customerSaya;
  final double target;
  const _Data(
      this.omsetTx,
      this.txSaya,
      this.produk,
      this.resep,
      this.qtySaya30,
      this.qtyTeam30,
      this.piutangSaya,
      this.customerSaya,
      this.target);
}

class _State extends ConsumerState<SalesmanDashboard> {
  bool _tahun = false;
  Future<_Data>? _future;
  // Planning kunjungan per hari 1=Senin..6=Sabtu, isi id customer.
  Map<int, List<String>> _planning = {for (var i = 1; i <= 6; i++) i: []};

  String get _planKey => 'planning_kunjungan_${widget.user.id}';
  int get _hariIni {
    final w = DateTime.now().weekday; // 1 Senin .. 7 Minggu
    return w > 6 ? 1 : w;
  }

  @override
  void initState() {
    super.initState();
    _future = _muat();
    _muatPlanning();
  }

  Future<void> _muatPlanning() async {
    final prefs = await SharedPreferences.getInstance();
    final teks = prefs.getString(_planKey);
    if (teks == null || teks.isEmpty) return;
    try {
      final map = jsonDecode(teks) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _planning = {
          for (var i = 1; i <= 6; i++)
            i: ((map['$i'] as List?) ?? const [])
                .map((e) => e.toString())
                .toList(),
        };
      });
    } catch (_) {
      // Planning rusak diabaikan, mulai kosong.
    }
  }

  Future<void> _simpanPlanning() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_planKey,
        jsonEncode({for (var i = 1; i <= 6; i++) '$i': _planning[i] ?? []}));
  }

  Future<_Data> _muat() async {
    final db = ref.read(localDatabaseProvider);
    final uid = widget.user.id;
    final semuaTx = await db.select(db.transactions).get();
    final items = await db.select(db.transactionItems).get();
    final produk = (await db.select(db.products).get())
        .where((p) => p.statusActive.toLowerCase() != 'nonaktif')
        .toList();
    final bundle = await db.select(db.productBundleItems).get();
    final piutang = await db.select(db.receivables).get();
    final customer = await db.select(db.customers).get();
    final saya = await db.userDao.getUserById(uid);

    final valid = semuaTx.where((t) => statusOmsetValid(t.status)).toList();
    final txSaya = valid.where((t) => t.salesId == uid).toList();
    final omsetTx = [
      for (final t in txSaya) (tanggal: t.date, total: t.grandTotal)
    ];

    final txById = {for (final t in valid) t.id: t};
    final batas30 = DateTime.now().subtract(const Duration(days: 30));
    final qtySaya = <String, double>{};
    final qtyTeam = <String, double>{};
    for (final item in items) {
      final tx = txById[item.transactionId];
      if (tx == null || tx.date.isBefore(batas30)) continue;
      final qty = item.quantity * item.conversionFactor;
      qtyTeam[item.productId] = (qtyTeam[item.productId] ?? 0) + qty;
      if (tx.salesId == uid) {
        qtySaya[item.productId] = (qtySaya[item.productId] ?? 0) + qty;
      }
    }

    final resep = <String, List<ProductBundleItemData>>{};
    for (final b in bundle) {
      resep.putIfAbsent(b.bundleProductId, () => []).add(b);
    }

    final piutangSaya =
        piutang.where((r) => r.salesId == uid || r.salesmanId == uid).toList();

    // Customer terkait Salesman ini saja (assignment schema belum ada):
    // dari faktur dan piutang miliknya. Customer Sales lain tidak tampil.
    final ids = <String>{
      for (final t in txSaya)
        if (t.customerId != null) t.customerId!,
      for (final r in piutangSaya) ...[
        if (r.customerId != null) r.customerId!,
        if (r.customerIdRef != null) r.customerIdRef!,
      ],
    };
    final customerSaya = customer.where((c) => ids.contains(c.id)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return _Data(omsetTx, txSaya, produk, resep, qtySaya, qtyTeam, piutangSaya,
        customerSaya, saya?.targetOmsetBulan ?? 0);
  }

  double _stokTampil(_Data d, ProductData p) {
    final resep = d.resep[p.id];
    if (resep == null || resep.isEmpty) return p.stock;
    final byId = {for (final x in d.produk) x.id: x};
    return bisaBerapaPaket([
      for (final r in resep)
        BahanPaket(
          productId: r.componentProductId,
          nama: byId[r.componentProductId]?.name ?? '',
          qtyPerPaket: r.qtyPerBundle,
          hppMa: 0,
          stok: byId[r.componentProductId]?.stock ?? 0,
        ),
    ]).toDouble();
  }

  void _sheet(String judul, Widget isi) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
            top: 48, bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(ctx).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(judul,
                            style: const TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 17,
                                fontWeight: FontWeight.w800)),
                      ),
                      IconButton(
                        tooltip: 'Tutup',
                        icon: const Icon(Icons.close_rounded, size: 28),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    child: isi,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Data>(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
          children: [
            const Text('Dashboard',
                style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 20,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Bulan Ini')),
                ButtonSegment(value: true, label: Text('Tahun Ini')),
              ],
              selected: {_tahun},
              onSelectionChanged: (s) => setState(() => _tahun = s.first),
            ),
            const SizedBox(height: 12),
            if (d == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _tileOmset(d),
              _tileStock(d),
              _tileCustomer(d),
            ],
            const SizedBox(height: 4),
            widget.bawah,
          ],
        );
      },
    );
  }

  Widget _tileOmset(_Data d) {
    final now = DateTime.now();
    final hariIni = omsetRentang(
        d.omsetTx,
        DateTime(now.year, now.month, now.day),
        DateTime(now.year, now.month, now.day + 1));
    final akumulasi = _tahun
        ? omsetRentang(d.omsetTx, DateTime(now.year),
            DateTime(now.year, now.month, now.day + 1))
        : omsetRentang(d.omsetTx, DateTime(now.year, now.month),
            DateTime(now.year, now.month, now.day + 1));
    final akumBulan = omsetRentang(d.omsetTx, DateTime(now.year, now.month),
        DateTime(now.year, now.month, now.day + 1));
    final persen = persenTarget(akumBulan, d.target);
    return _BigTile(
      icon: Icons.payments_rounded,
      judul: 'Omset',
      onTap: () => _sheet('Omset', _OmsetSheet(data: d)),
      children: [
        Row(children: [
          _Metric('Hari Ini', formatRupiah(hariIni)),
          _Metric(_tahun ? 'Akumulasi Tahun Ini' : 'Akumulasi s/d Hari Ini',
              formatRupiah(akumulasi)),
          _Metric('Target Bulan Ini', formatRupiah(d.target)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: d.target <= 0 ? 0 : math.min(1, persen / 100),
            minHeight: 9,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Target tercapai', style: _kecil),
            Text('${persen.toStringAsFixed(1).replaceAll('.', ',')}%',
                style: _kecilBold),
          ],
        ),
      ],
    );
  }

  List<ProductData> _topReady(_Data d) {
    final ready = d.produk.where((p) => _stokTampil(d, p) > 0).toList()
      ..sort((a, b) {
        final q = (d.qtyTeam30[b.id] ?? 0).compareTo(d.qtyTeam30[a.id] ?? 0);
        return q != 0 ? q : _stokTampil(d, b).compareTo(_stokTampil(d, a));
      });
    return ready.take(10).toList();
  }

  Widget _tileStock(_Data d) {
    final top = _topReady(d);
    final fastSaya =
        d.produk.where((p) => isFastMoving(d.qtySaya30[p.id] ?? 0)).length;
    final fastTeam =
        d.produk.where((p) => isFastMoving(d.qtyTeam30[p.id] ?? 0)).length;
    final menipis =
        d.produk.where((p) => _stokTampil(d, p) <= p.minStock).length;
    return _BigTile(
      icon: Icons.inventory_2_rounded,
      judul: 'Stock Update',
      onTap: () => _sheet(
          'Stock Update',
          _StockSheet(
              data: d, topReady: top, stokTampil: (p) => _stokTampil(d, p))),
      children: [
        _Baris('Top Ten Ready', '${top.length} barang'),
        for (var i = 0; i < top.length; i += 2)
          Row(children: [
            Expanded(
                child: Text('${i + 1}. ${top[i].name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _kecil)),
            if (i + 1 < top.length)
              Expanded(
                  child: Text('${i + 2}. ${top[i + 1].name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _kecil)),
          ]),
        _Baris('Fast Moving Salesman', '$fastSaya barang'),
        _Baris('Fast Moving Team', '$fastTeam barang'),
        _Baris('Menipis', '$menipis barang', merah: menipis > 0),
      ],
    );
  }

  ({double semua, double tempo, int tempoCount}) _tagihan(_Data d) {
    var semua = 0.0, tempo = 0.0;
    var count = 0;
    final akhirHariIni = DateTime.now().add(const Duration(days: 1));
    final batas =
        DateTime(akhirHariIni.year, akhirHariIni.month, akhirHariIni.day);
    for (final r in d.piutangSaya) {
      final sisa = sisaTagihan(r.remainingAmount, r.remaining);
      if (tagihanLunas(r.status, sisa)) continue;
      semua += sisa;
      if (r.dueDate != null && r.dueDate!.isBefore(batas)) {
        tempo += sisa;
        count++;
      }
    }
    return (semua: semua, tempo: tempo, tempoCount: count);
  }

  Widget _tileCustomer(_Data d) {
    final t = _tagihan(d);
    return _BigTile(
      icon: Icons.people_alt_rounded,
      judul: 'Customer',
      onTap: () => _sheet(
          'Customer',
          _CustomerSheet(
            data: d,
            planning: _planning,
            hariAwal: _hariIni,
            onPlanning: (p) {
              setState(() => _planning = p);
              _simpanPlanning();
            },
            onTambahCustomer: () {
              Navigator.pop(context);
              widget.onTambahCustomer();
            },
          )),
      children: [
        _Baris('Kunjungan Hari Ini',
            '${_planning[_hariIni]?.length ?? 0} customer'),
        _Baris('Semua Tagihan', formatRupiah(t.semua)),
        _Baris('Tagihan Tempo', '${formatRupiah(t.tempo)} · ${t.tempoCount}'),
      ],
    );
  }
}

const _kecil = TextStyle(fontFamily: 'Poppins', fontSize: 12);
const _kecilBold =
    TextStyle(fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w800);

class _BigTile extends StatelessWidget {
  final IconData icon;
  final String judul;
  final VoidCallback onTap;
  final List<Widget> children;
  const _BigTile(
      {required this.icon,
      required this.judul,
      required this.onTap,
      required this.children});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: Material(
        color:
            (isDark ? const Color(0xFF0F172A) : Colors.white).withOpacity(0.88),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(icon, size: 26),
                  const SizedBox(width: 10),
                  Text(judul,
                      style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                  const Spacer(),
                  const Icon(Icons.chevron_right_rounded),
                ]),
                const SizedBox(height: 12),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String label;
  final String nilai;
  const _Metric(this.label, this.nilai);
  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  maxLines: 2,
                  style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 10,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(nilai,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _kecilBold),
            ],
          ),
        ),
      );
}

class _Baris extends StatelessWidget {
  final String label;
  final String nilai;
  final bool merah;
  const _Baris(this.label, this.nilai, {this.merah = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: _kecil),
            Text(nilai,
                style: merah
                    ? _kecilBold.copyWith(color: Colors.red)
                    : _kecilBold),
          ],
        ),
      );
}

// ---------- Sheet Omset ----------
class _OmsetSheet extends StatefulWidget {
  final _Data data;
  const _OmsetSheet({required this.data});
  @override
  State<_OmsetSheet> createState() => _OmsetSheetState();
}

class _OmsetSheetState extends State<_OmsetSheet> {
  int _mode = 0;
  late DateTime _vs;
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _vs = DateTime(now.year, now.month - 1, now.day);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final now = DateTime.now();
    final modes = [
      'Hari Ini Bulan Ini vs Hari Ini Bulan Tertentu',
      'Bulan Ini vs Bulan Tertentu',
      'Target Bulan Ini vs Akumulasi Tahun Ini',
    ];
    late String labelA, labelB;
    late double nilaiA, nilaiB;
    late List<double> seriA, seriB;
    if (_mode == 0) {
      labelA = '${now.day}/${now.month}/${now.year}';
      labelB = '${_vs.day}/${_vs.month}/${_vs.year}';
      nilaiA = omsetRentang(d.omsetTx, DateTime(now.year, now.month, now.day),
          DateTime(now.year, now.month, now.day + 1));
      nilaiB = omsetRentang(d.omsetTx, DateTime(_vs.year, _vs.month, _vs.day),
          DateTime(_vs.year, _vs.month, _vs.day + 1));
      seriA = omsetKumulatifHarian(d.omsetTx, now.year, now.month, now.day);
      seriB = omsetKumulatifHarian(d.omsetTx, _vs.year, _vs.month, _vs.day);
    } else if (_mode == 1) {
      labelA = 'Bulan Ini s/d ${now.day}';
      labelB = '${_vs.month}/${_vs.year} s/d ${_vs.day}';
      nilaiA = omsetRentang(d.omsetTx, DateTime(now.year, now.month),
          DateTime(now.year, now.month, now.day + 1));
      nilaiB = omsetRentang(d.omsetTx, DateTime(_vs.year, _vs.month),
          DateTime(_vs.year, _vs.month, _vs.day + 1));
      seriA = omsetKumulatifHarian(d.omsetTx, now.year, now.month, now.day);
      seriB = omsetKumulatifHarian(d.omsetTx, _vs.year, _vs.month, _vs.day);
    } else {
      labelA = 'Target Bulan Ini';
      labelB = 'Akumulasi ${now.year}';
      nilaiA = d.target;
      nilaiB = omsetRentang(d.omsetTx, DateTime(now.year),
          DateTime(now.year, now.month, now.day + 1));
      seriA = List.filled(now.month, d.target);
      seriB = omsetKumulatifBulanan(d.omsetTx, now.year, now.month);
    }
    final n = math.max(seriA.length, seriB.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < modes.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ChoiceChip(
              label: Text(modes[i]),
              selected: _mode == i,
              onSelected: (_) => setState(() => _mode = i),
            ),
          ),
        OutlinedButton.icon(
          icon: const Icon(Icons.calendar_month_rounded),
          label: Text('Pilih vs Tanggal: ${_vs.day}/${_vs.month}/${_vs.year}'),
          onPressed: () async {
            final pilih = await showDatePicker(
              context: context,
              initialDate: _vs,
              firstDate: DateTime(now.year - 5),
              lastDate: DateTime(now.year + 1),
            );
            if (pilih != null) setState(() => _vs = pilih);
          },
        ),
        const SizedBox(height: 12),
        Row(children: [
          _Metric(labelA, formatRupiah(nilaiA)),
          _Metric(labelB, formatRupiah(nilaiB)),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                          child: _Bar(i < seriA.length ? seriA[i] : 0,
                              _maks(seriA, seriB), Colors.black87)),
                      const SizedBox(width: 2),
                      Expanded(
                          child: _Bar(i < seriB.length ? seriB[i] : 0,
                              _maks(seriA, seriB), Colors.grey)),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          _Legenda(Colors.black87, labelA),
          const SizedBox(width: 16),
          _Legenda(Colors.grey, labelB),
        ]),
      ],
    );
  }

  double _maks(List<double> a, List<double> b) =>
      [...a, ...b].fold(0.0, math.max);
}

class _Bar extends StatelessWidget {
  final double nilai;
  final double maks;
  final Color warna;
  const _Bar(this.nilai, this.maks, this.warna);
  @override
  Widget build(BuildContext context) => Container(
        height: maks <= 0 ? 2 : math.max(2, 140 * nilai / maks),
        decoration:
            BoxDecoration(color: warna, borderRadius: BorderRadius.circular(4)),
      );
}

class _Legenda extends StatelessWidget {
  final Color warna;
  final String label;
  const _Legenda(this.warna, this.label);
  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 10, color: warna),
          const SizedBox(width: 6),
          Text(label, style: _kecil),
        ],
      );
}

// ---------- Sheet Stock ----------
class _StockSheet extends StatefulWidget {
  final _Data data;
  final List<ProductData> topReady;
  final double Function(ProductData) stokTampil;
  const _StockSheet(
      {required this.data, required this.topReady, required this.stokTampil});
  @override
  State<_StockSheet> createState() => _StockSheetState();
}

class _StockSheetState extends State<_StockSheet> {
  String _cari = '';
  ProductData? _pilih;

  double _hargaJual(ProductData p) => p.sellPriceGeneral > 0
      ? p.sellPriceGeneral
      : (p.sellPriceTier1 > 0 ? p.sellPriceTier1 : p.sellPrice);

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final saran = _cari.isEmpty
        ? const <ProductData>[]
        : d.produk
            .where((p) =>
                p.name.toLowerCase().contains(_cari.toLowerCase()) ||
                (p.code ?? '').toLowerCase().contains(_cari.toLowerCase()))
            .take(8)
            .toList();
    final p = _pilih;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Cari Barang',
            prefixIcon: Icon(Icons.search_rounded),
            border: OutlineInputBorder(),
          ),
          onChanged: (v) => setState(() => _cari = v),
        ),
        for (final s in saran)
          ListTile(
            dense: true,
            title: Text(s.name, style: _kecil),
            subtitle: Text(s.code ?? '', style: _kecil),
            onTap: () => setState(() {
              _pilih = s;
              _cari = '';
            }),
          ),
        if (p != null) ...[
          const SizedBox(height: 12),
          Text(p.name,
              style: const TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 15,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Row(children: [
            _Metric('Sisa Stock',
                '${teksAngkaPaket(widget.stokTampil(p))} ${p.unit}'),
            _Metric('Gerak',
                isFastMoving(d.qtyTeam30[p.id] ?? 0) ? 'Fast' : 'Slow'),
            _Metric('Harga Jual', formatRupiah(_hargaJual(p))),
          ]),
        ],
        const SizedBox(height: 16),
        const Text('Top Ten Ready',
            style: TextStyle(
                fontFamily: 'Poppins',
                fontSize: 15,
                fontWeight: FontWeight.w800)),
        for (var i = 0; i < widget.topReady.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${i + 1}. ${widget.topReady[i].name}', style: _kecil),
            trailing: Text(
                '${teksAngkaPaket(widget.stokTampil(widget.topReady[i]))} ${widget.topReady[i].unit}',
                style: _kecilBold),
            onTap: () => setState(() => _pilih = widget.topReady[i]),
          ),
      ],
    );
  }
}

// ---------- Sheet Customer ----------
class _CustomerSheet extends StatefulWidget {
  final _Data data;
  final Map<int, List<String>> planning;
  final int hariAwal;
  final ValueChanged<Map<int, List<String>>> onPlanning;
  final VoidCallback onTambahCustomer;
  const _CustomerSheet({
    required this.data,
    required this.planning,
    required this.hariAwal,
    required this.onPlanning,
    required this.onTambahCustomer,
  });
  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  static const _namaHari = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu'
  ];
  late int _hari;
  int _tab = 0;
  late Map<int, List<String>> _planning;

  @override
  void initState() {
    super.initState();
    _hari = widget.hariAwal;
    _planning = {
      for (var i = 1; i <= 6; i++) i: [...(widget.planning[i] ?? const [])]
    };
  }

  void _toggle(CustomerData c) {
    setState(() {
      final list = _planning[_hari]!;
      if (list.contains(c.id)) {
        list.remove(c.id);
      } else {
        list.add(c.id);
      }
    });
    widget.onPlanning(_planning);
  }

  List<({String nama, String nilai})> _topTen() {
    final d = widget.data;
    final namaById = {for (final c in d.customerSaya) c.id: c.name};
    if (_tab == 0) {
      final total = <String, double>{};
      for (final t in d.txSaya) {
        if (t.customerId == null) continue;
        total[t.customerId!] = (total[t.customerId!] ?? 0) + t.grandTotal;
      }
      final rows = total.entries
          .where((e) => namaById.containsKey(e.key))
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return [
        for (final e in rows.take(10))
          (nama: namaById[e.key]!, nilai: formatRupiah(e.value))
      ];
    }
    // Best/Worst tagihan per customer dari piutang Salesman ini.
    final sisa = <String, double>{};
    final bayar = <String, double>{};
    final telat = <String, int>{};
    final now = DateTime.now();
    for (final r in d.piutangSaya) {
      final id = r.customerId ?? r.customerIdRef;
      if (id == null || !namaById.containsKey(id)) continue;
      final s = sisaTagihan(r.remainingAmount, r.remaining);
      sisa[id] = (sisa[id] ?? 0) + s;
      bayar[id] = (bayar[id] ?? 0) + r.paidAmount;
      if (s > 0 && r.dueDate != null && r.dueDate!.isBefore(now)) {
        final hari = now.difference(r.dueDate!).inDays;
        if (hari > (telat[id] ?? 0)) telat[id] = hari;
      }
    }
    final ids = sisa.keys.toList();
    if (_tab == 1) {
      ids.sort((a, b) {
        final ra =
            (bayar[a] ?? 0) / math.max(1, (bayar[a] ?? 0) + (sisa[a] ?? 0));
        final rb =
            (bayar[b] ?? 0) / math.max(1, (bayar[b] ?? 0) + (sisa[b] ?? 0));
        final c = rb.compareTo(ra);
        return c != 0 ? c : (sisa[a] ?? 0).compareTo(sisa[b] ?? 0);
      });
      return [
        for (final id in ids.take(10))
          (
            nama: namaById[id]!,
            nilai:
                '${(((bayar[id] ?? 0) / math.max(1, (bayar[id] ?? 0) + (sisa[id] ?? 0))) * 100).toStringAsFixed(0)}% terbayar'
          )
      ];
    }
    ids.sort((a, b) {
      final c = (telat[b] ?? 0).compareTo(telat[a] ?? 0);
      return c != 0 ? c : (sisa[b] ?? 0).compareTo(sisa[a] ?? 0);
    });
    return [
      for (final id in ids.take(10))
        (
          nama: namaById[id]!,
          nilai: 'telat ${telat[id] ?? 0} hari · ${formatRupiah(sisa[id] ?? 0)}'
        )
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final top = _topTen();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 1; i <= 6; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ChoiceChip(
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_namaHari[i - 1].substring(0, 3)),
                        Text('${_planning[i]?.length ?? 0}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ],
                    ),
                    selected: _hari == i,
                    onSelected: (_) => setState(() => _hari = i),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (d.customerSaya.isEmpty)
          const Text('Belum ada customer tugas.', style: _kecil),
        for (final c in d.customerSaya)
          Builder(builder: (context) {
            final masuk = _planning[_hari]!.contains(c.id);
            final hariLain = [
              for (var i = 1; i <= 6; i++)
                if (i != _hari && _planning[i]!.contains(c.id)) _namaHari[i - 1]
            ];
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(masuk
                  ? Icons.check_circle_rounded
                  : Icons.add_circle_outline_rounded),
              title: Text(c.name, style: _kecil),
              trailing: Text(
                masuk
                    ? _namaHari[_hari - 1]
                    : (hariLain.isEmpty ? '' : 'juga ${hariLain.join(', ')}'),
                style: _kecil,
              ),
              onTap: () => _toggle(c),
            );
          }),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Tambah Customer Baru · Menunggu Owner'),
            onPressed: widget.onTambahCustomer,
          ),
        ),
        const SizedBox(height: 16),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('Top Omset')),
            ButtonSegment(value: 1, label: Text('Best Tagihan')),
            ButtonSegment(value: 2, label: Text('Worst Tagihan')),
          ],
          selected: {_tab},
          onSelectionChanged: (s) => setState(() => _tab = s.first),
        ),
        const SizedBox(height: 8),
        if (top.isEmpty) const Text('Belum ada data.', style: _kecil),
        for (var i = 0; i < top.length; i++)
          _Baris('${i + 1}. ${top[i].nama}', top[i].nilai),
      ],
    );
  }
}
