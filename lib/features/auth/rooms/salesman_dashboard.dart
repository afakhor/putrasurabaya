import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';
import 'package:ud_putra_kasir/core/utils/dashboard_salesman.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import 'package:ud_putra_kasir/core/utils/paket_rakit.dart';
import 'package:ud_putra_kasir/core/utils/pembagian_customer.dart';
import 'package:ud_putra_kasir/features/auth/salesman_policy.dart';
import 'package:ud_putra_kasir/features/auth/superuser/product/product_page.dart';
import 'package:ud_putra_kasir/features/auth/superuser/widgets/daftar_faktur_arus.dart';
import 'package:ud_putra_kasir/features/auth/superuser/widgets/sheet_bayar_kalender.dart';

/// [DASHBOARD-SALESMAN] Kotak-kotak berawal dari Kunjungan (RKS).
/// Tap kotak masuk, tap × kanan atas tutup. Data nyata lokal milik
/// Salesman ini; tanpa HPP/margin/laba/supplier.
class SalesmanDashboard extends ConsumerStatefulWidget {
  final UserData user;
  final VoidCallback onTambahCustomer;
  final VoidCallback onPengajuan;
  final VoidCallback onSinkron;
  const SalesmanDashboard({
    super.key,
    required this.user,
    required this.onTambahCustomer,
    required this.onPengajuan,
    required this.onSinkron,
  });

  @override
  ConsumerState<SalesmanDashboard> createState() => _State();
}

class _Data {
  final List<TransactionData> txSaya;
  final List<ProductData> produk;
  final Map<String, List<ProductBundleItemData>> resep;
  final Map<String, double> qtySaya30;
  final Map<String, double> qtyTeam30;
  final List<ReceivableData> piutangSaya;
  final List<CustomerData> customerSaya;
  final List<CustomerData> pengajuanCustomer;
  final List<SalesOrderData> pesananSaya;
  final double target;
  const _Data(this.txSaya, this.produk, this.resep, this.qtySaya30,
      this.qtyTeam30, this.piutangSaya, this.customerSaya,
      this.pengajuanCustomer, this.pesananSaya, this.target);
}

const _namaHariPanjang = [
  'SENIN',
  'SELASA',
  'RABU',
  'KAMIS',
  'JUMAT',
  'SABTU',
  'MINGGU'
];
const _namaBulan = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember'
];

String _tglPendek(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${(t.year % 100).toString().padLeft(2, '0')}';

class _State extends ConsumerState<SalesmanDashboard> {
  Future<_Data>? _future;
  Map<int, List<String>> _planning = {for (var i = 1; i <= 6; i++) i: []};
  Set<String> _selesaiHariIni = {};
  String? _terpilihId;

  String get _planKey => 'planning_kunjungan_${widget.user.id}';
  String get _selesaiKey {
    final n = DateTime.now();
    return 'kunjungan_selesai_${widget.user.id}_${n.year}-${n.month}-${n.day}';
  }

  int get _hariIni {
    final w = DateTime.now().weekday;
    return w > 6 ? 1 : w;
  }

  @override
  void initState() {
    super.initState();
    _future = _muat();
    _muatPlanning();
  }

  void _segarkan() => setState(() => _future = _muat());

  Future<void> _muatPlanning() async {
    final prefs = await SharedPreferences.getInstance();
    final teks = prefs.getString(_planKey);
    final selesai = prefs.getStringList(_selesaiKey) ?? const [];
    if (!mounted) return;
    setState(() {
      _selesaiHariIni = selesai.toSet();
      if (teks != null && teks.isNotEmpty) {
        try {
          final map = jsonDecode(teks) as Map<String, dynamic>;
          _planning = {
            for (var i = 1; i <= 6; i++)
              i: ((map['$i'] as List?) ?? const [])
                  .map((e) => e.toString())
                  .toList(),
          };
        } catch (_) {}
      }
    });
  }

  Future<void> _simpanPlanning() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_planKey,
        jsonEncode({for (var i = 1; i <= 6; i++) '$i': _planning[i] ?? []}));
  }

  Future<void> _toggleSelesai(String customerId) async {
    setState(() {
      if (_selesaiHariIni.contains(customerId)) {
        _selesaiHariIni.remove(customerId);
      } else {
        _selesaiHariIni.add(customerId);
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_selesaiKey, _selesaiHariIni.toList());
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
    final pesanan = await db.select(db.salesOrders).get();
    final saya = await db.userDao.getUserById(uid);

    final valid = semuaTx.where((t) => statusOmsetValid(t.status)).toList();
    final txSaya = valid.where((t) => t.salesId == uid).toList();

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
    final pesananSaya = pesanan.where((o) => o.salesId == uid).toList();

    // [PEMBAGIAN-CUSTOMER] Customer tugas dari pembagian Owner,
    // bukan tebakan faktur/piutang/surat pesanan lama. Faktur lama
    // tetap atas Sales pembuatnya untuk omset/tagihan historis.
    final customerSaya = customer
        .where((c) => customerTugasSales(
              assignedSalesId: c.assignedSalesId,
              statusPersetujuan: c.statusPersetujuan,
              status: c.status,
              salesId: uid,
            ))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final pengajuanCustomer = customer
        .where((c) => pengajuanCustomerSales(
              requestedBySalesId: c.requestedBySalesId,
              statusPersetujuan: c.statusPersetujuan,
              salesId: uid,
            ))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return _Data(txSaya, produk, resep, qtySaya, qtyTeam, piutangSaya,
        customerSaya, pengajuanCustomer, pesananSaya,
        saya?.targetOmsetBulan ?? 0);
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
            color: Theme.of(ctx).colorScheme.surface, // [BACKGROUND-SOLID]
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

  CustomerData? _tokoTerpilih(_Data d) {
    final byId = {for (final c in d.customerSaya) c.id: c};
    if (_terpilihId != null && byId.containsKey(_terpilihId)) {
      return byId[_terpilihId];
    }
    for (final id in _planning[_hariIni] ?? const <String>[]) {
      if (byId.containsKey(id)) return byId[id];
    }
    return d.customerSaya.isEmpty ? null : d.customerSaya.first;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Data>(
      future: _future,
      builder: (context, snap) {
        final d = snap.data;
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 110),
          children: [
            const Text('Dashboard',
                style: TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 20,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (d == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _kotakRks(d),
              const SizedBox(height: 10),
              _gridKotak(d),
            ],
          ],
        );
      },
    );
  }

  // ---------- Kotak RKS ----------
  Widget _kotakRks(_Data d) {
    final now = DateTime.now();
    final byId = {for (final c in d.customerSaya) c.id: c};
    final idsHariIni = (_planning[_hariIni] ?? const <String>[])
        .where(byId.containsKey)
        .toList();
    final selesai =
        idsHariIni.where(_selesaiHariIni.contains).length;
    final terpilih = _tokoTerpilih(d);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C3AED), Color(0xFF8B5CF6)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 34,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('KUNJUNGAN',
                        style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.4,
                            color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(
                        'RKS\n${_namaHariPanjang[now.weekday - 1]} ${_tglPendek(now)}',
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 11,
                            height: 1.3,
                            fontWeight: FontWeight.w800,
                            color: Colors.white)),
                    const SizedBox(height: 10),
                    Text('${idsHariIni.length}',
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 30,
                            height: 1,
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(
                        '$selesai selesai · ${idsHariIni.length - selesai} belum',
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ],
                ),
              ),
            ),
            Container(width: 1, color: Colors.white24),
            Expanded(
              flex: 66,
              child: Container(
                color: Colors.white.withOpacity(isDark ? 0.06 : 0.12),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: idsHariIni.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('Belum ada kunjungan hari ini.',
                            style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: 11,
                                color: Colors.white)),
                      )
                    : Column(
                        children: [
                          for (final id in idsHariIni)
                            _barisTokoRks(d, byId[id]!,
                                terpilih: terpilih?.id == id),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barisTokoRks(_Data d, CustomerData c, {required bool terpilih}) {
    final selesai = _selesaiHariIni.contains(c.id);
    final sisa = _sisaTagihanCustomer(d, c.id);
    return InkWell(
      onTap: () => setState(() => _terpilihId = c.id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(color: Colors.white.withOpacity(0.22))),
          color: terpilih ? Colors.white.withOpacity(0.16) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                  Text(
                      sisa > 0
                          ? 'Sisa ${formatRupiah(sisa)}'
                          : 'Tidak ada sisa tagihan',
                      style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 10,
                          color: Colors.white70)),
                ],
              ),
            ),
            InkWell(
              onTap: () => _toggleSelesai(c.id),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: selesai
                      ? const Color(0xFFDCFCE7)
                      : Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(selesai ? 'Selesai' : 'Belum',
                    style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: selesai
                            ? const Color(0xFF166534)
                            : Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  double _sisaTagihanCustomer(_Data d, String customerId) {
    var total = 0.0;
    for (final r in d.piutangSaya) {
      if (r.customerId != customerId && r.customerIdRef != customerId) {
        continue;
      }
      final sisa = sisaTagihan(r.remainingAmount, r.remaining);
      if (!tagihanLunas(r.status, sisa)) total += sisa;
    }
    return total;
  }

  // ---------- Grid kotak ----------
  Widget _gridKotak(_Data d) {
    final now = DateTime.now();
    final omsetTx = [
      for (final t in d.txSaya) (tanggal: t.date, total: t.grandTotal)
    ];
    final akumBulan = omsetRentang(omsetTx, DateTime(now.year, now.month),
        DateTime(now.year, now.month, now.day + 1));
    final persen = persenTarget(akumBulan, d.target);
    final toko = _tokoTerpilih(d);

    var tempoCount = 0;
    var tempoTotal = 0.0;
    final batas = DateTime(now.year, now.month, now.day + 1);
    for (final r in d.piutangSaya) {
      final sisa = sisaTagihan(r.remainingAmount, r.remaining);
      if (tagihanLunas(r.status, sisa)) continue;
      if (r.dueDate != null && r.dueDate!.isBefore(batas)) {
        tempoCount++;
        tempoTotal += sisa;
      }
    }
    final spBelum = d.pesananSaya
        .where((o) =>
            !suratPesananJadiFaktur(o.status, o.transactionId) &&
            o.status.toLowerCase() != 'batal')
        .length;
    final fastTeam =
        d.produk.where((p) => isFastMoving(d.qtyTeam30[p.id] ?? 0)).length;
    final menipis =
        d.produk.where((p) => _stokTampil(d, p) <= p.minStock).length;

    final kotak = <Widget>[
      _Kotak(
        icon: Icons.payments_rounded,
        judul: 'Omset',
        nilai: d.target > 0
            ? '${persen.toStringAsFixed(0)}%'
            : formatRupiah(akumBulan),
        sub: '${formatRupiah(akumBulan)} / ${formatRupiah(d.target)}',
        onTap: () => _sheet(
            'Omset',
            _OmsetKalenderSheet(
              data: d,
              customerKunjungan:
                  (_planning[_hariIni] ?? const <String>[]).toSet(),
              sisaPerCustomer: {
                for (final c in d.customerSaya)
                  c.id: _sisaTagihanCustomer(d, c.id)
              },
            )),
      ),
      _Kotak(
        icon: Icons.account_balance_wallet_rounded,
        judul: 'Tagihan Tempo',
        nilai: '$tempoCount',
        sub: toko == null
            ? formatRupiah(tempoTotal)
            : '${toko.name} · ${formatRupiah(_sisaTagihanCustomer(d, toko.id))}',
        onTap: () {
          if (toko == null) return;
          _sheet('Tagihan · ${toko.name}', _tagihanToko(d, toko));
        },
      ),
      _Kotak(
        icon: Icons.assignment_rounded,
        judul: 'Surat Pesanan',
        nilai: '${d.pesananSaya.length}',
        sub: '$spBelum belum jadi faktur',
        onTap: () {
          if (toko == null) return;
          _sheet('Surat Pesanan · ${toko.name}',
              _SuratPesananSheet(data: d, toko: toko, user: widget.user, onBerubah: _segarkan));
        },
      ),
      _Kotak(
        icon: Icons.inventory_2_rounded,
        judul: 'Stock Update',
        nilai: '$fastTeam',
        sub: 'Fast moving · $menipis menipis',
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(
                title: const Text('Katalog Barang',
                    style: TextStyle(
                        fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
                actions: [
                  IconButton(
                    tooltip: 'Tutup',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              body: const ProductPage(salesman: true),
            ),
          ),
        ),
      ),
      _Kotak(
        icon: Icons.people_alt_rounded,
        judul: 'Customer',
        nilai: '${d.customerSaya.length}',
        sub: 'Planning · Top Ten',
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
      ),
      _Kotak(
        icon: Icons.fact_check_rounded,
        judul: 'Pengajuan',
        nilai: 'Owner',
        sub: 'Diskon · void · retur · customer',
        onTap: widget.onPengajuan,
      ),
      _Kotak(
        icon: Icons.sync_rounded,
        judul: 'Sinkron',
        nilai: 'Offline',
        sub: 'Belum tersambung',
        onTap: widget.onSinkron,
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: kotak.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.45,
      ),
      itemBuilder: (_, i) => kotak[i],
    );
  }

  // ---------- Tagihan toko terpilih ----------
  Widget _tagihanToko(_Data d, CustomerData toko) {
    final db = ref.read(localDatabaseProvider);
    final bolehTagih =
        SalesmanPolicy.can(widget.user, 'canCollectPayment');
    final faktur = <FakturArus>[];
    final txIds = <String>{};
    for (final tx in d.txSaya.where((t) => t.customerId == toko.id)) {
      txIds.add(tx.id);
      final r = d.piutangSaya
          .where((x) => x.transactionId == tx.id)
          .firstOrNull;
      faktur.add(FakturArus(
        invoice: tx.invoiceNo,
        nama: toko.name,
        tanggal: tx.date,
        dueDate: r?.dueDate ?? tx.dueDate,
        total: tx.grandTotal,
        dibayar: r?.paidAmount ?? tx.payAmount,
        sisa: r == null
            ? tx.remainingDebt
            : sisaTagihan(r.remainingAmount, r.remaining),
        sistem: sistemBayar(tx.grandTotal, tx.payAmount),
        buka: (tanggalBayar) async {
          final berubah = await showSheetBayarKalender(
            context,
            judul: 'Faktur Customer',
            nama: toko.name,
            invoice: tx.invoiceNo,
            sisa: r == null
                ? tx.remainingDebt
                : sisaTagihan(r.remainingAmount, r.remaining),
            sistem: sistemBayar(tx.grandTotal, tx.payAmount),
            total: tx.grandTotal,
            dibayar: r?.paidAmount ?? tx.payAmount,
            muatLog: () => muatLogFakturCustomer(db, tx),
            tanggalAwal: tanggalBayar,
            onSelesai: (nominal, metode, tanggal) async {
              if (!bolehTagih) {
                throw Exception('Tidak diizinkan Owner');
              }
              if (r == null) throw Exception('Tidak ada piutang faktur ini');
              await db.receivablesDao.bayarAngsuranPiutang(
                receivableId: r.id,
                nominalBayar: nominal,
                paymentMethod: metode,
                userId: widget.user.id,
                paymentDate: tanggal,
              );
            },
          );
          if (berubah) _segarkan();
        },
      ));
    }
    for (final r in d.piutangSaya.where((x) =>
        (x.customerId == toko.id || x.customerIdRef == toko.id) &&
        (x.transactionId == null || !txIds.contains(x.transactionId)))) {
      faktur.add(FakturArus(
        invoice: r.invoiceNo ?? r.id,
        nama: toko.name,
        tanggal: r.invoiceDate ?? r.createdAt,
        dueDate: r.dueDate,
        total: r.totalAmount,
        dibayar: r.paidAmount,
        sisa: sisaTagihan(r.remainingAmount, r.remaining),
        sistem: 'TITIP',
        buka: (tanggalBayar) async {
          final berubah = await showSheetBayarKalender(
            context,
            judul: 'Terima Bayaran',
            nama: toko.name,
            invoice: r.invoiceNo ?? r.id,
            sisa: sisaTagihan(r.remainingAmount, r.remaining),
            sistem: 'TITIP',
            total: r.totalAmount,
            dibayar: r.paidAmount,
            muatLog: () => muatLogPiutang(db, r),
            tanggalAwal: tanggalBayar,
            onSelesai: (nominal, metode, tanggal) async {
              if (!bolehTagih) {
                throw Exception('Tidak diizinkan Owner');
              }
              await db.receivablesDao.bayarAngsuranPiutang(
                receivableId: r.id,
                nominalBayar: nominal,
                paymentMethod: metode,
                userId: widget.user.id,
                paymentDate: tanggal,
              );
            },
          );
          if (berubah) _segarkan();
        },
      ));
    }
    if (faktur.isEmpty) {
      return const Text('Belum ada faktur toko ini.', style: _kecil);
    }
    return DaftarFakturArus(
      judul: 'Semua Faktur',
      faktur: faktur,
      tanggalBayar: DateTime.now(),
      pihak: toko.name,
    );
  }
}

const _kecil = TextStyle(fontFamily: 'Poppins', fontSize: 12);
const _kecilBold =
    TextStyle(fontFamily: 'Poppins', fontSize: 12, fontWeight: FontWeight.w800);

class _Kotak extends StatelessWidget {
  final IconData icon;
  final String judul;
  final String nilai;
  final String sub;
  final VoidCallback onTap;
  const _Kotak(
      {required this.icon,
      required this.judul,
      required this.nilai,
      required this.sub,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: (isDark ? const Color(0xFF0F172A) : Colors.white)
          .withOpacity(0.9),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(icon, size: 16),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(judul.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 11,
                          fontWeight: FontWeight.w900)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(nilai,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 22,
                      height: 1.1,
                      fontWeight: FontWeight.w900)),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11,
                      color: isDark ? Colors.white60 : Colors.black54)),
            ],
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
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 10,
                      fontWeight: FontWeight.w800)),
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
  const _Baris(this.label, this.nilai);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: _kecil)),
            Text(nilai, style: _kecilBold),
          ],
        ),
      );
}

// ---------- Sheet Omset kalender ----------
/// [OMSET-KALENDER] Tanpa tab Tahun/Bulan/Hari. Tap nama bulan ->
/// deretan bulan; tap tahun -> deretan tahun; ← Back kembali ke
/// kalender tanggal. Info + Top Ten auto menyesuaikan pilihan.
class _OmsetKalenderSheet extends StatefulWidget {
  final _Data data;
  final Set<String> customerKunjungan;
  final Map<String, double> sisaPerCustomer;
  const _OmsetKalenderSheet(
      {required this.data,
      required this.customerKunjungan,
      required this.sisaPerCustomer});
  @override
  State<_OmsetKalenderSheet> createState() => _OmsetKalenderSheetState();
}

class _OmsetKalenderSheetState extends State<_OmsetKalenderSheet> {
  // calendar | months | years
  String _view = 'calendar';
  LevelOmset _level = LevelOmset.hari;
  late DateTime _pilih;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _pilih = DateTime(now.year, now.month, now.day);
  }

  String _label(LevelOmset level, DateTime t) {
    switch (level) {
      case LevelOmset.hari:
        return _tglPendek(t);
      case LevelOmset.bulan:
        return '${_namaBulan[t.month - 1]} ${t.year}';
      case LevelOmset.tahun:
        return '${t.year}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final now = DateTime.now();
    final namaById = {for (final c in d.customerSaya) c.id: c.name};
    final faktur = <FakturOmset>[
      for (final t in d.txSaya)
        if (t.customerId != null)
          (
            customerId: t.customerId!,
            nama: namaById[t.customerId!] ?? t.customerId!,
            tanggal: t.date,
            total: t.grandTotal,
          ),
    ];
    final omsetTx = [
      for (final t in d.txSaya) (tanggal: t.date, total: t.grandTotal)
    ];
    final rTap = rentangLevelOmset(_level, _pilih);
    final rIni = rentangLevelOmset(_level, now);
    final rKunjungan = rentangLevelOmset(LevelOmset.hari, now);
    final omsetKunjungan = d.txSaya
        .where((t) =>
            t.customerId != null &&
            widget.customerKunjungan.contains(t.customerId) &&
            !t.date.isBefore(rKunjungan.mulai) &&
            t.date.isBefore(rKunjungan.sebelum))
        .fold(0.0, (s, t) => s + t.grandTotal);
    final top = topTenTokoOmset(
      faktur: faktur,
      level: _level,
      pilih: _pilih,
      sekarang: now,
      customerKunjungan: widget.customerKunjungan,
      sisaTagihanPerCustomer: widget.sisaPerCustomer,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() {
                _pilih = DateTime(_pilih.year, _pilih.month - 1, 1);
                _level = LevelOmset.bulan;
                _view = 'calendar';
              }),
            ),
            TextButton(
              onPressed: () => setState(() => _view = 'months'),
              child: Text('${_namaBulan[_pilih.month - 1]} ⌄',
                  style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 15,
                      fontWeight: FontWeight.w900)),
            ),
            TextButton(
              onPressed: () => setState(() => _view = 'years'),
              child: Text('${_pilih.year} ⌄',
                  style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 15,
                      fontWeight: FontWeight.w900)),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => setState(() {
                _pilih = DateTime(_pilih.year, _pilih.month + 1, 1);
                _level = LevelOmset.bulan;
                _view = 'calendar';
              }),
            ),
            const Spacer(),
            if (_view != 'calendar')
              OutlinedButton(
                onPressed: () => setState(() => _view = 'calendar'),
                child: const Text('← Back'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_view == 'calendar') _kalender(now),
        if (_view == 'months')
          _deretan([
            for (var m = 1; m <= 12; m++)
              (
                label: _namaBulan[m - 1].substring(0, 3),
                terpilih: _pilih.month == m,
                onTap: () => setState(() {
                  _pilih = DateTime(_pilih.year, m, 1);
                  _level = LevelOmset.bulan;
                  _view = 'calendar';
                }),
              ),
          ]),
        if (_view == 'years')
          _deretan([
            for (var y = now.year - 4; y <= now.year + 1; y++)
              (
                label: '$y',
                terpilih: _pilih.year == y,
                onTap: () => setState(() {
                  _pilih = DateTime(y, _pilih.month, 1);
                  _level = LevelOmset.tahun;
                  _view = 'calendar';
                }),
              ),
          ]),
        const SizedBox(height: 10),
        Row(children: [
          _Metric('Saat Tap · ${_label(_level, _pilih)}',
              formatRupiah(omsetRentang(omsetTx, rTap.mulai, rTap.sebelum))),
          _Metric('Saat Ini · ${_label(_level, now)}',
              formatRupiah(omsetRentang(omsetTx, rIni.mulai, rIni.sebelum))),
          _Metric('Kunjungan · RKS ${_tglPendek(now)}',
              formatRupiah(omsetKunjungan)),
        ]),
        const SizedBox(height: 14),
        Text('Top Ten Toko · ${_label(_level, _pilih)}',
            style: const TextStyle(
                fontFamily: 'Poppins',
                fontSize: 13,
                fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        if (top.isEmpty) const Text('Belum ada omset.', style: _kecil),
        for (var i = 0; i < top.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                      child: Text('${i + 1}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w900))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(top[i].nama,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _kecilBold),
                      Text(
                          '${top[i].jumlahFaktur} faktur · Sisa ${formatRupiah(top[i].sisaTagihan)}',
                          style: _kecil),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(formatRupiah(top[i].omsetTap), style: _kecilBold),
                    Text(
                        'Ini ${formatRupiah(top[i].omsetIni)} · RKS ${formatRupiah(top[i].omsetKunjungan)}',
                        style: _kecil),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _deretan(
      List<({String label, bool terpilih, VoidCallback onTap})> opsi) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: opsi.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 7,
        mainAxisSpacing: 7,
        childAspectRatio: 2.2,
      ),
      itemBuilder: (_, i) => FilledButton.tonal(
        onPressed: opsi[i].onTap,
        style: opsi[i].terpilih
            ? FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary)
            : null,
        child: Text(opsi[i].label,
            style: const TextStyle(
                fontFamily: 'Poppins', fontWeight: FontWeight.w900)),
      ),
    );
  }

  Widget _kalender(DateTime now) {
    final pertama = DateTime(_pilih.year, _pilih.month, 1);
    final offset = pertama.weekday - 1; // Senin = 0
    final jumlahHari = DateTime(_pilih.year, _pilih.month + 1, 0).day;
    final sel = <Widget>[
      for (final h in const ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'])
        Center(
            child: Text(h,
                style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 10,
                    fontWeight: FontWeight.w900))),
      for (var i = 0; i < offset; i++) const SizedBox.shrink(),
      for (var hari = 1; hari <= jumlahHari; hari++)
        Builder(builder: (context) {
          final terpilih = _level == LevelOmset.hari && _pilih.day == hari;
          final hariIni = _pilih.year == now.year &&
              _pilih.month == now.month &&
              hari == now.day;
          return InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() {
              _pilih = DateTime(_pilih.year, _pilih.month, hari);
              _level = LevelOmset.hari;
            }),
            child: Container(
              decoration: BoxDecoration(
                color: terpilih
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: hariIni && !terpilih
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary, width: 2)
                    : null,
              ),
              child: Center(
                child: Text('$hari',
                    style: TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: terpilih
                            ? Theme.of(context).colorScheme.onPrimary
                            : null)),
              ),
            ),
          );
        }),
    ];
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 7,
      crossAxisSpacing: 3,
      mainAxisSpacing: 3,
      childAspectRatio: 1.15,
      children: sel,
    );
  }
}

// ---------- Sheet Surat Pesanan ----------
/// [SURAT-PESANAN] ✓ = barang terkirim = sudah jadi faktur.
/// !✓ = belum terkirim = belum jadi faktur, stok belum keluar.
/// Tap !✓ -> terkirim -> jadi faktur lewat jalur simpan lama.
class _SuratPesananSheet extends ConsumerStatefulWidget {
  final _Data data;
  final CustomerData toko;
  final UserData user;
  final VoidCallback onBerubah;
  const _SuratPesananSheet(
      {required this.data,
      required this.toko,
      required this.user,
      required this.onBerubah});
  @override
  ConsumerState<_SuratPesananSheet> createState() =>
      _SuratPesananSheetState();
}

class _SuratPesananSheetState extends ConsumerState<_SuratPesananSheet> {
  bool _sibuk = false;

  List<SalesOrderData> get _pesanan => widget.data.pesananSaya
      .where((o) => o.customerId == widget.toko.id)
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date));

  Future<void> _terkirimJadiFaktur(SalesOrderData o) async {
    if (o.discountStatus == 'menunggu_owner') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Diskon menunggu Owner. Belum bisa jadi faktur.')));
      return;
    }
    var metode = 'TUNAI';
    var tempo = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface,
          title: Text('${o.orderNo} terkirim?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(formatRupiah(o.grandTotal), style: _kecilBold),
              const SizedBox(height: 12),
              Wrap(spacing: 6, children: [
                for (final m in const ['TUNAI', 'TF'])
                  ChoiceChip(
                    label: Text(m),
                    selected: metode == m,
                    onSelected: (_) => setDlg(() => metode = m),
                  ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                ChoiceChip(
                  label: const Text('COD'),
                  selected: !tempo,
                  onSelected: (_) => setDlg(() => tempo = false),
                ),
                ChoiceChip(
                  label: const Text('TITIP'),
                  selected: tempo,
                  onSelected: (_) => setDlg(() => tempo = true),
                ),
              ]),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Terkirim · Jadi Faktur')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _sibuk = true);
    try {
      final db = ref.read(localDatabaseProvider);
      final items = await (db.select(db.salesOrderItems)
            ..where((t) => t.orderId.equals(o.id)))
          .get();
      if (items.isEmpty) throw Exception('Surat pesanan kosong');
      final now = DateTime.now();
      final txId = 'TRX-${now.microsecondsSinceEpoch}';
      final invoiceNo = 'INV-${now.millisecondsSinceEpoch}';
      final hariTempo = int.tryParse(
              RegExp(r'\d+').firstMatch(widget.toko.paymentType)?.group(0) ??
                  '') ??
          30;
      final itemCompanions = <TransactionItemsCompanion>[];
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        final prod = await db.productDao.getProductById(it.productId);
        itemCompanions.add(TransactionItemsCompanion.insert(
          id: '$txId-$i',
          transactionId: txId,
          productId: it.productId,
          productName: it.productName,
          unit: it.unit,
          quantity: it.quantity,
          tier1Price: prod?.sellPriceTier1 ?? it.price,
          tier2Price: prod?.sellPriceTier2 ?? it.price,
          tier3Price: prod?.sellPriceTier3 ?? it.price,
          appliedTierPrice: it.price,
          subtotal: it.subtotal,
          conversionFactor: Value(it.conversionFactor),
          selectedTier: Value(it.selectedTier == 0 ? 1 : it.selectedTier),
          buyPriceAtTransaction: Value(prod?.buyPrice ?? 0),
        ));
      }
      // Satu transaksi: faktur (stok keluar + piutang lahir lewat
      // jalur lama) dan tanda terkirim di surat pesanan.
      await db.transaction(() async {
        final segar = await (db.select(db.salesOrders)
              ..where((t) => t.id.equals(o.id)))
            .getSingle();
        if (suratPesananJadiFaktur(segar.status, segar.transactionId)) {
          throw Exception('Sudah jadi faktur ${segar.invoiceNo ?? ''}');
        }
        await db.prosesTransaksiPenyimpanan(
          dataTransaksi: TransactionsCompanion.insert(
            id: txId,
            invoiceNo: invoiceNo,
            salesId: Value(widget.user.id),
            customerId: Value(widget.toko.id),
            subtotal: o.subtotal,
            grandTotal: o.grandTotal,
            discountTotal: Value(o.discountTotal),
            payAmount: Value(tempo ? 0 : o.grandTotal),
            remainingDebt: Value(tempo ? o.grandTotal : 0),
            paymentMethod: Value(metode),
            status: Value(tempo ? 'unpaid' : 'paid'),
            dueDate:
                Value(tempo ? now.add(Duration(days: hariTempo)) : null),
            notes: Value('Surat Pesanan ${o.orderNo}'),
            date: Value(now),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
          itemTransaksi: itemCompanions,
        );
        await (db.update(db.salesOrders)..where((t) => t.id.equals(o.id)))
            .write(SalesOrdersCompanion(
          status: const Value('terkirim'),
          transactionId: Value(txId),
          invoiceNo: Value(invoiceNo),
          deliveredAt: Value(now),
          updatedAt: Value(now),
          isSynced: const Value(false),
        ));
      });
      widget.onBerubah();
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✓ ${o.orderNo} jadi faktur $invoiceNo')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _pesanan;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.add_rounded),
            label: const Text('Buat Surat Pesanan'),
            onPressed: _sibuk
                ? null
                : () async {
                    final dibuat = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Theme.of(context).colorScheme.surface,
                      builder: (_) => _BuatPesananSheet(
                          data: widget.data,
                          toko: widget.toko,
                          user: widget.user),
                    );
                    if (dibuat == true) {
                      widget.onBerubah();
                      if (mounted) Navigator.pop(context);
                    }
                  },
          ),
        ),
        const SizedBox(height: 10),
        if (list.isEmpty)
          const Text('Belum ada surat pesanan toko ini.', style: _kecil),
        for (final o in list)
          Builder(builder: (context) {
            final jadi = suratPesananJadiFaktur(o.status, o.transactionId);
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: jadi
                      ? const Color(0xFFDCFCE7)
                      : Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(jadi ? '✓' : '!',
                      style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: jadi ? const Color(0xFF166534) : null)),
                ),
              ),
              title: Text(o.orderNo, style: _kecilBold),
              subtitle: Text(
                  '${_tglPendek(o.date)} · ${jadi ? 'Faktur ${o.invoiceNo ?? ''}' : 'Belum terkirim'}'
                  '${o.discountStatus == 'menunggu_owner' ? ' · Diskon menunggu Owner' : ''}',
                  style: _kecil),
              trailing: Text(formatRupiah(o.grandTotal), style: _kecilBold),
              onTap: jadi || _sibuk ? null : () => _terkirimJadiFaktur(o),
            );
          }),
      ],
    );
  }
}

// ---------- Buat Surat Pesanan (tap-tap) ----------
class _BuatPesananSheet extends ConsumerStatefulWidget {
  final _Data data;
  final CustomerData toko;
  final UserData user;
  const _BuatPesananSheet(
      {required this.data, required this.toko, required this.user});
  @override
  ConsumerState<_BuatPesananSheet> createState() => _BuatPesananSheetState();
}

class _BuatPesananSheetState extends ConsumerState<_BuatPesananSheet> {
  String _cari = '';
  final Map<String, double> _qty = {};
  bool _sibuk = false;

  ({int tier, double harga}) _hargaTier(ProductData p) {
    final t = widget.toko.tierHarga.toLowerCase();
    if (t.contains('3') && p.sellPriceTier3 > 0) {
      return (tier: 3, harga: p.sellPriceTier3);
    }
    if (t.contains('2') && p.sellPriceTier2 > 0) {
      return (tier: 2, harga: p.sellPriceTier2);
    }
    if (t.contains('1') && p.sellPriceTier1 > 0) {
      return (tier: 1, harga: p.sellPriceTier1);
    }
    return (
      tier: 0,
      harga: p.sellPriceGeneral > 0 ? p.sellPriceGeneral : p.sellPrice
    );
  }

  Future<void> _simpan() async {
    final baris = _qty.entries.where((e) => e.value > 0).toList();
    if (baris.isEmpty) return;
    setState(() => _sibuk = true);
    try {
      final db = ref.read(localDatabaseProvider);
      final now = DateTime.now();
      final id = 'SP-${now.microsecondsSinceEpoch}';
      final byId = {for (final p in widget.data.produk) p.id: p};
      var subtotal = 0.0;
      final items = <SalesOrderItemsCompanion>[];
      for (var i = 0; i < baris.length; i++) {
        final p = byId[baris[i].key]!;
        final h = _hargaTier(p);
        final sub = h.harga * baris[i].value;
        subtotal += sub;
        items.add(SalesOrderItemsCompanion.insert(
          id: '$id-$i',
          orderId: id,
          productId: p.id,
          productName: p.name,
          quantity: baris[i].value,
          price: h.harga,
          subtotal: sub,
          unit: Value(p.unit),
          selectedTier: Value(h.tier),
        ));
      }
      await db.transaction(() async {
        await db.into(db.salesOrders).insert(SalesOrdersCompanion.insert(
              id: id,
              orderNo: 'SP-${now.millisecondsSinceEpoch}',
              customerId: widget.toko.id,
              customerName: Value(widget.toko.name),
              salesId: Value(widget.user.id),
              subtotal: Value(subtotal),
              grandTotal: Value(subtotal),
              date: Value(now),
              createdAt: Value(now),
              updatedAt: Value(now),
            ));
        for (final it in items) {
          await db.into(db.salesOrderItems).insert(it);
        }
      });
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saran = _cari.isEmpty
        ? widget.data.produk.take(10).toList()
        : widget.data.produk
            .where((p) =>
                p.name.toLowerCase().contains(_cari.toLowerCase()) ||
                (p.code ?? '').toLowerCase().contains(_cari.toLowerCase()))
            .take(10)
            .toList();
    final total = _qty.entries.fold(0.0, (s, e) {
      final p = widget.data.produk.where((x) => x.id == e.key).firstOrNull;
      return p == null ? s : s + _hargaTier(p).harga * e.value;
    });
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text('Surat Pesanan · ${widget.toko.name}',
                    style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 15,
                        fontWeight: FontWeight.w900)),
              ),
              IconButton(
                tooltip: 'Tutup',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
            TextField(
              decoration: const InputDecoration(
                hintText: '🔍 Cari barang',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _cari = v),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in saran)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(p.name, style: _kecilBold),
                      subtitle: Text(
                          'Stok ${teksAngkaPaket(p.stock)} ${p.unit} · ${formatRupiah(_hargaTier(p).harga)}',
                          style: _kecil),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(() {
                              final q = (_qty[p.id] ?? 0) - 1;
                              if (q <= 0) {
                                _qty.remove(p.id);
                              } else {
                                _qty[p.id] = q;
                              }
                            }),
                          ),
                          Text(teksAngkaPaket(_qty[p.id] ?? 0),
                              style: _kecilBold),
                          IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () =>
                                setState(() => _qty[p.id] = (_qty[p.id] ?? 0) + 1),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _sibuk || total <= 0 ? null : _simpan,
                child: Text('Simpan · ${formatRupiah(total)}'),
              ),
            ),
          ],
        ),
      ),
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
        if (d.pengajuanCustomer.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final c in d.pengajuanCustomer)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                  c.statusPersetujuan == kPersetujuanMenunggu
                      ? Icons.hourglass_top_rounded
                      : Icons.cancel_rounded),
              title: Text(c.name, style: _kecil),
              trailing: Text(labelPersetujuan(c.statusPersetujuan),
                  style: _kecil),
            ),
        ],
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
