import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rxdart/rxdart.dart';

import '../../../../core/database/local_database.dart';
import '../../../../core/utils/cermin_laba.dart';
import '../../../../core/utils/format_rupiah.dart';

/// [CERMIN-LABA] Laporan omset/laba rugi/kas satu halaman.
///
/// Hari Ini Live / Rekap Periode / Tutup Buku Final membaca stream
/// ledger yang sama: faktur, pembayaran, kulak, mutasi/opname,
/// void/audit. Angka aliran dihitung dalam periode; angka posisi
/// dibaca pada akhir periode/closing. Closing terkunci adalah
/// snapshot beku dan ditegakkan di jalur simpan pusat.
class CerminLabaPage extends ConsumerStatefulWidget {
  final int initialTab;
  const CerminLabaPage({super.key, this.initialTab = 0});

  @override
  ConsumerState<CerminLabaPage> createState() => _CerminLabaState();
}

class _Data {
  final List<TransactionData> transactions;
  final List<TransactionItemData> items;
  final List<PurchaseData> purchases;
  final List<DebtPaymentData> payments;
  final List<ExpenseData> expenses;
  final List<ProductData> products;
  final List<ProductBundleItemData> bundles;
  final List<StockMutationData> mutations;
  final List<ReceivableData> receivables;
  final List<PayableData> payables;
  final List<AuditLogData> audits;
  final List<ClosingBookData> closings;

  const _Data({
    required this.transactions,
    required this.items,
    required this.purchases,
    required this.payments,
    required this.expenses,
    required this.products,
    required this.bundles,
    required this.mutations,
    required this.receivables,
    required this.payables,
    required this.audits,
    required this.closings,
  });
}

class _Ringkasan {
  final double omset;
  final double hpp;
  final double labaKotor;
  final double pengeluaran;
  final double labaBersih;
  final double kasMasuk;
  final double kasKeluar;
  final double nilaiStok;
  final double piutang;
  final double hutang;
  final double piutangJatuhTempo;
  final double hutangJatuhTempo;
  final int stokKritis;
  final int transaksi;
  final int voidCount;

  const _Ringkasan({
    required this.omset,
    required this.hpp,
    required this.labaKotor,
    required this.pengeluaran,
    required this.labaBersih,
    required this.kasMasuk,
    required this.kasKeluar,
    required this.nilaiStok,
    required this.piutang,
    required this.hutang,
    required this.piutangJatuhTempo,
    required this.hutangJatuhTempo,
    required this.stokKritis,
    required this.transaksi,
    required this.voidCount,
  });

  double get arusKas => kasMasuk - kasKeluar;
  double get modal => nilaiStok + piutang - hutang;
  double get margin => omset == 0 ? 0 : labaBersih / omset * 100;
}

class _Grafik {
  final List<double> a;
  final List<double> b;
  final List<String> axis;
  final String aLabel;
  final String bLabel;

  const _Grafik({
    required this.a,
    required this.b,
    required this.axis,
    required this.aLabel,
    required this.bLabel,
  });

  double get aValue => a.isEmpty ? 0 : a.last;
  double get bValue => b.isEmpty ? 0 : b.last;
}

class _CerminLabaState extends ConsumerState<CerminLabaPage> {
  late int _tab;
  DateTime _selectedDate = awalHariCermin(DateTime.now());
  String _dayCompare = 'kemarin';
  String _periodPreset = 'bulanIni';
  DateTimeRange? _customRange;
  String _periodCompare = 'periodeLalu';
  DateTimeRange? _customCompareRange;
  String _metric = 'omset';
  DateTime _selectedClosing = rentangBulanDariCermin(DateTime.now()).start;
  String _closingCompare = 'closingLalu';
  bool _locking = false;

  static const _voidStatuses = {'void', 'cancelled', 'batal'};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 2);
    if (_tab == 2) _metric = 'laba';
  }

  bool _isVoid(String status) =>
      _voidStatuses.contains(status.trim().toLowerCase());

  DateTime _purchaseDate(PurchaseData p) =>
      p.createdAt.isBefore(p.date) ? p.createdAt : p.date;

  DateTime _receivableDate(ReceivableData r) => r.invoiceDate ?? r.createdAt;

  // ---------- event aliran ----------

  Map<String, double> _hppPerTransaksi(_Data data) {
    final result = <String, double>{};
    for (final item in data.items) {
      result[item.transactionId] = (result[item.transactionId] ?? 0) +
          item.buyPriceAtTransaction * item.quantity * item.conversionFactor;
    }
    return result;
  }

  /// Event kas bertanda: masuk positif, keluar negatif.
  ///
  /// DP awal faktur customer/supplier tercatat di header faktur.
  /// DebtPayments hanya untuk pembayaran sesudahnya; baris DP lama
  /// yang menduplikasi DP header disaring supaya tidak dobel.
  List<TitikNilaiCermin> _kasEvents(_Data data, {bool onlyIn = false}) {
    final events = <TitikNilaiCermin>[];
    final txById = {for (final t in data.transactions) t.id: t};
    final receivableById = {for (final r in data.receivables) r.id: r};
    final payableById = {for (final p in data.payables) p.id: p};
    final purchaseById = {for (final p in data.purchases) p.id: p};

    for (final tx in data.transactions) {
      if (_isVoid(tx.status)) continue;
      final paid =
          math.min<double>(math.max<double>(tx.payAmount, 0), tx.grandTotal);
      if (paid > 0) events.add(TitikNilaiCermin(tx.date, paid));
    }
    for (final payment in data.payments) {
      final type = (payment.type ?? payment.debtType ?? '').toLowerCase();
      if (type == 'receivable') {
        final receivable = receivableById[payment.refId];
        final tx = receivable?.transactionId == null
            ? null
            : txById[receivable!.transactionId];
        final duplicateDp = tx != null &&
            (payment.notes ?? '').toLowerCase().contains('dp') &&
            payment.amount <= tx.payAmount + 0.01 &&
            awalHariCermin(payment.paymentDate) == awalHariCermin(tx.date);
        if (!duplicateDp && payment.amount > 0) {
          events.add(TitikNilaiCermin(payment.paymentDate, payment.amount));
        }
      } else if (type == 'payable' && !onlyIn) {
        final payable = payableById[payment.refId];
        final purchase = payable?.purchaseId == null
            ? null
            : purchaseById[payable!.purchaseId];
        final duplicateDp = purchase != null &&
            (payment.notes ?? '').toLowerCase().startsWith('dp awal') &&
            payment.amount <= purchase.paidAmount + 0.01;
        if (!duplicateDp && payment.amount > 0) {
          events.add(TitikNilaiCermin(payment.paymentDate, -payment.amount));
        }
      }
    }
    if (!onlyIn) {
      for (final purchase in data.purchases) {
        if (_isVoid(purchase.status)) continue;
        if (purchase.paidAmount > 0) {
          events.add(
              TitikNilaiCermin(_purchaseDate(purchase), -purchase.paidAmount));
        }
      }
      for (final expense in data.expenses) {
        if (expense.amount > 0) {
          events.add(TitikNilaiCermin(expense.date, -expense.amount));
        }
      }
    }
    return events;
  }

  List<TitikNilaiCermin> _metricEvents(_Data data, String metric) {
    if (metric == 'kas') {
      return _kasEvents(data, onlyIn: _tab == 0);
    }
    final hpp = _hppPerTransaksi(data);
    final events = <TitikNilaiCermin>[];
    for (final tx in data.transactions) {
      if (_isVoid(tx.status)) continue;
      final value =
          metric == 'omset' ? tx.grandTotal : tx.grandTotal - (hpp[tx.id] ?? 0);
      events.add(TitikNilaiCermin(tx.date, value));
    }
    if (metric == 'laba') {
      for (final expense in data.expenses) {
        events.add(TitikNilaiCermin(expense.date, -expense.amount));
      }
    }
    return events;
  }

  // ---------- posisi historis ----------

  Map<String, List<MutasiPosisiCermin>> _mutationsByProduct(_Data data) {
    final result = <String, List<MutasiPosisiCermin>>{};
    for (final m in data.mutations) {
      result.putIfAbsent(m.productId, () => []).add(MutasiPosisiCermin(
            date: m.date,
            stockBefore: m.stockBefore,
            stockAfter: m.stockAfter,
            hppBefore: m.hppBefore,
            hppAfter: m.hppAfter,
          ));
    }
    return result;
  }

  double _receivableRemainingAt(
      _Data data, ReceivableData r, DateTime endExclusive) {
    return sisaPosisiHistorisCermin(
      remainingNow: r.remainingAmount,
      payments: data.payments
          .where((p) =>
              p.refId == r.id &&
              (p.type ?? p.debtType ?? '').toLowerCase() == 'receivable')
          .map((p) => TitikNilaiCermin(p.paymentDate, p.amount)),
      endExclusive: endExclusive,
    );
  }

  double _payableRemainingAt(_Data data, PayableData p, DateTime endExclusive) {
    return sisaPosisiHistorisCermin(
      remainingNow: p.remainingAmount,
      payments: data.payments
          .where((payment) =>
              payment.refId == p.id &&
              (payment.type ?? payment.debtType ?? '').toLowerCase() ==
                  'payable')
          .map((payment) =>
              TitikNilaiCermin(payment.paymentDate, payment.amount)),
      endExclusive: endExclusive,
    );
  }

  _Ringkasan _hitung(_Data data, RentangCermin range) {
    final hppPerTx = _hppPerTransaksi(data);
    var omset = 0.0;
    var hpp = 0.0;
    var transaksi = 0;
    var voidCount = 0;
    for (final tx in data.transactions) {
      if (!range.contains(tx.date)) continue;
      if (_isVoid(tx.status)) {
        voidCount++;
      } else {
        omset += tx.grandTotal;
        hpp += hppPerTx[tx.id] ?? 0;
        transaksi++;
      }
    }
    final pengeluaran = data.expenses
        .where((e) => range.contains(e.date))
        .fold<double>(0, (sum, e) => sum + e.amount);
    var kasMasuk = 0.0;
    var kasKeluar = 0.0;
    for (final event in _kasEvents(data)) {
      if (!range.contains(event.date)) continue;
      if (event.value >= 0) {
        kasMasuk += event.value;
      } else {
        kasKeluar += -event.value;
      }
    }

    final end = range.endExclusive;
    final mutations = _mutationsByProduct(data);
    final bundleIds = data.bundles.map((b) => b.bundleProductId).toSet();
    var nilaiStok = 0.0;
    var stokKritis = 0;
    for (final product in data.products) {
      final productMutations = mutations[product.id] ?? const [];
      nilaiStok += nilaiStokHistorisCermin(
        mutations: productMutations,
        currentStock: product.stock,
        currentHpp: product.buyPrice,
        endExclusive: end,
        productCreatedAt: product.createdAt,
      );
      final active =
          product.statusActive == 'aktif' || product.statusActive.isEmpty;
      if (active &&
          !bundleIds.contains(product.id) &&
          product.createdAt.isBefore(end)) {
        final stock = stokHistorisCermin(
          mutations: productMutations,
          currentStock: product.stock,
          endExclusive: end,
          productCreatedAt: product.createdAt,
        );
        if (stock <= product.minStock) stokKritis++;
      }
    }

    final voidTxIds = data.transactions
        .where((t) => _isVoid(t.status))
        .map((t) => t.id)
        .toSet();
    var piutang = 0.0;
    var piutangJatuhTempo = 0.0;
    for (final r in data.receivables) {
      if (!_receivableDate(r).isBefore(end)) continue;
      if (r.transactionId != null && voidTxIds.contains(r.transactionId)) {
        continue;
      }
      final remaining = _receivableRemainingAt(data, r, end);
      piutang += remaining;
      if (remaining > 0 && r.dueDate != null && r.dueDate!.isBefore(end)) {
        piutangJatuhTempo += remaining;
      }
    }

    final purchaseById = {for (final p in data.purchases) p.id: p};
    var hutang = 0.0;
    var hutangJatuhTempo = 0.0;
    for (final p in data.payables) {
      final purchase = p.purchaseId == null ? null : purchaseById[p.purchaseId];
      if (purchase != null && _isVoid(purchase.status)) continue;
      final created = purchase == null ? p.createdAt : _purchaseDate(purchase);
      if (!created.isBefore(end)) continue;
      final remaining = _payableRemainingAt(data, p, end);
      hutang += remaining;
      if (remaining > 0 && p.dueDate != null && p.dueDate!.isBefore(end)) {
        hutangJatuhTempo += remaining;
      }
    }

    final labaKotor = omset - hpp;
    return _Ringkasan(
      omset: omset,
      hpp: hpp,
      labaKotor: labaKotor,
      pengeluaran: pengeluaran,
      labaBersih: labaKotor - pengeluaran,
      kasMasuk: kasMasuk,
      kasKeluar: kasKeluar,
      nilaiStok: nilaiStok,
      piutang: piutang,
      hutang: hutang,
      piutangJatuhTempo: piutangJatuhTempo,
      hutangJatuhTempo: hutangJatuhTempo,
      stokKritis: stokKritis,
      transaksi: transaksi,
      voidCount: voidCount,
    );
  }

  _Ringkasan _snapshotRingkasan(_Data data, ClosingBookData closing) {
    final range = RentangCermin(
      closing.startDate,
      closing.endDate.add(const Duration(microseconds: 1)),
    );
    final live = _hitung(data, range);
    return _Ringkasan(
      omset: closing.omset,
      hpp: closing.hpp,
      labaKotor: closing.labaKotor,
      pengeluaran: closing.biaya,
      labaBersih: closing.labaBersih,
      kasMasuk: closing.kasMasuk,
      kasKeluar: closing.kasKeluar,
      nilaiStok: closing.stockAkhir,
      piutang: closing.piutangAkhir,
      hutang: closing.hutangAkhir,
      piutangJatuhTempo: live.piutangJatuhTempo,
      hutangJatuhTempo: live.hutangJatuhTempo,
      stokKritis: live.stokKritis,
      transaksi: closing.totalTransaksi,
      voidCount: closing.totalVoid,
    );
  }

  // ---------- rentang & grafik ----------

  RentangCermin _effective(RentangCermin range) {
    final now = DateTime.now();
    if (range.start.isAfter(now))
      return RentangCermin(range.start, range.start);
    return range.endExclusive.isAfter(now)
        ? range.copyWith(endExclusive: now)
        : range;
  }

  RentangCermin _periodRange() {
    final now = DateTime.now();
    final today = awalHariCermin(now);
    switch (_periodPreset) {
      case 'hariIni':
        return rentangHariCermin(today);
      case 'mingguIni':
        final monday = today.subtract(Duration(days: today.weekday - 1));
        return RentangCermin(monday, monday.add(const Duration(days: 7)));
      case 'bulanLalu':
        return rentangBulanCermin(now.year, now.month - 1);
      case 'tahunIni':
        return RentangCermin(DateTime(now.year), DateTime(now.year + 1));
      case 'custom':
        final custom = _customRange;
        if (custom != null) {
          return RentangCermin(
            awalHariCermin(custom.start),
            awalHariCermin(custom.end).add(const Duration(days: 1)),
          );
        }
        return rentangBulanDariCermin(now);
      default:
        return rentangBulanDariCermin(now);
    }
  }

  RentangCermin _periodCompareRange(RentangCermin selected) {
    switch (_periodCompare) {
      case 'bulanIni':
        return rentangBandingAdilCermin(
            selected, rentangBulanDariCermin(DateTime.now()).start);
      case 'tahunLalu':
        return rentangTahunLaluCermin(selected);
      case 'custom':
        final custom = _customCompareRange;
        if (custom != null) {
          return RentangCermin(
            awalHariCermin(custom.start),
            awalHariCermin(custom.end).add(const Duration(days: 1)),
          );
        }
        return rentangPeriodeLaluCermin(selected);
      default:
        return rentangPeriodeLaluCermin(selected);
    }
  }

  String _dateLabel(DateTime date) =>
      DateFormat('d MMM yyyy', 'id_ID').format(date);

  String _monthLabel(DateTime date) =>
      DateFormat('MMM yyyy', 'id_ID').format(date);

  String _rangeLabel(RentangCermin range) {
    final end = range.endExclusive.subtract(const Duration(days: 1));
    if (awalHariCermin(range.start) == awalHariCermin(end)) {
      return _dateLabel(range.start);
    }
    return '${DateFormat('d MMM', 'id_ID').format(range.start)}–${_dateLabel(end)}';
  }

  _Grafik _dayChart(_Data data) {
    final now = DateTime.now();
    final selectedDay = awalHariCermin(_selectedDate);
    final isToday = selectedDay == awalHariCermin(now);
    var selected = rentangHariCermin(selectedDay);
    if (isToday) {
      selected = selected.copyWith(endExclusive: now);
    } else if (_dayCompare == 'hariIni') {
      // Time vs today: hari lampau dipotong sampai jam yang sama.
      selected = selected.copyWith(
        endExclusive: selectedDay.add(now.difference(awalHariCermin(now))),
      );
    }
    final bucketCount =
        math.max(1, math.min(24, selected.duration.inHours.ceil()));
    final events = _metricEvents(data, _metric);
    final a = seriKumulatifCermin(events, selected, bucketCount);

    late List<double> b;
    late String bLabel;
    if (_dayCompare == 'rata7') {
      bLabel = 'Rata-rata 7 Hari';
      final sums = List<double>.filled(bucketCount, 0);
      for (var i = 1; i <= 7; i++) {
        final start = selectedDay.subtract(Duration(days: i));
        final range = RentangCermin(start, start.add(selected.duration));
        final series = seriKumulatifCermin(events, range, bucketCount);
        for (var j = 0; j < bucketCount; j++) {
          sums[j] += series[j] / 7;
        }
      }
      b = sums;
    } else if (_dayCompare == 'hariIni') {
      bLabel = 'Hari Ini';
      final start = awalHariCermin(now);
      final range = RentangCermin(start, now);
      b = seriKumulatifCermin(events, range, bucketCount);
    } else {
      bLabel = 'Kemarin';
      final start = selectedDay.subtract(const Duration(days: 1));
      final range = RentangCermin(start, start.add(selected.duration));
      b = seriKumulatifCermin(events, range, bucketCount);
    }
    final axis = List<String>.generate(6, (i) {
      final point = selected.start.add(Duration(
          microseconds: (selected.duration.inMicroseconds * i / 5).round()));
      return DateFormat('HH.mm').format(point);
    });
    return _Grafik(
      a: a,
      b: b,
      axis: axis,
      aLabel: isToday ? 'Hari Ini' : _dateLabel(selectedDay),
      bLabel: bLabel,
    );
  }

  _Grafik _periodChart(_Data data) {
    var selected = _effective(_periodRange());
    var comparison = _periodCompareRange(_periodRange());
    if (_periodCompare == 'bulanIni') {
      // Time vs this month: dua sisi dipotong pada durasi yang sama-sama
      // sudah berjalan di bulan ini.
      final monthStart = rentangBulanDariCermin(DateTime.now()).start;
      final elapsed = DateTime.now().difference(monthStart);
      if (selected.duration > elapsed) {
        selected = RentangCermin(selected.start, selected.start.add(elapsed));
      }
      comparison = RentangCermin(monthStart, DateTime.now());
    } else {
      comparison = _effective(comparison);
    }
    final days = math.max(1, selected.duration.inDays.ceil());
    final bucketCount = days <= 1
        ? 24
        : days <= 31
            ? days
            : days <= 92
                ? (days / 7).ceil()
                : math.min(12, (days / 30).ceil());
    final events = _metricEvents(data, _metric);
    final a = seriKumulatifCermin(events, selected, bucketCount);
    final b = seriKumulatifCermin(events, comparison, bucketCount);
    String axisAt(double fraction) {
      final point = selected.start.add(Duration(
          microseconds: (selected.duration.inMicroseconds * fraction).round()));
      return DateFormat('d MMM', 'id_ID').format(point);
    }

    return _Grafik(
      a: a,
      b: b,
      axis: [
        axisAt(0),
        axisAt(.2),
        axisAt(.4),
        axisAt(.6),
        axisAt(.8),
        axisAt(1)
      ],
      aLabel: _rangeLabel(_periodRange()),
      bLabel: _rangeLabel(_periodCompareRange(_periodRange())),
    );
  }

  ClosingBookData? _lockedClosing(_Data data, DateTime month) {
    final range = rentangBulanDariCermin(month);
    for (final closing in data.closings) {
      if (!closing.isLocked) continue;
      final closingRange = RentangCermin(
        closing.startDate,
        closing.endDate.add(const Duration(microseconds: 1)),
      );
      if (closingRange.start.isBefore(range.endExclusive) &&
          closingRange.endExclusive.isAfter(range.start)) {
        return closing;
      }
    }
    return null;
  }

  double _closingMetricValue(_Data data, DateTime month, String metric) {
    final locked = _lockedClosing(data, month);
    final summary = locked != null
        ? _snapshotRingkasan(data, locked)
        : _hitung(data, _effective(rentangBulanDariCermin(month)));
    switch (metric) {
      case 'modal':
        return locked?.modalAkhir ?? summary.modal;
      case 'stok':
        return summary.nilaiStok;
      case 'piutang':
        return summary.piutang;
      case 'hutang':
        return summary.hutang;
      default:
        return summary.labaBersih;
    }
  }

  _Grafik _closingChart(_Data data) {
    final selectedMonths = List<DateTime>.generate(
      7,
      (i) => DateTime(_selectedClosing.year, _selectedClosing.month - 6 + i),
    );
    final compareEnd = switch (_closingCompare) {
      'closingIni' => rentangBulanDariCermin(DateTime.now()).start,
      'tahunLalu' =>
        DateTime(_selectedClosing.year - 1, _selectedClosing.month),
      _ => DateTime(_selectedClosing.year, _selectedClosing.month - 1),
    };
    final compareMonths = List<DateTime>.generate(
      7,
      (i) => DateTime(compareEnd.year, compareEnd.month - 6 + i),
    );
    return _Grafik(
      a: selectedMonths
          .map((m) => _closingMetricValue(data, m, _metric))
          .toList(),
      b: compareMonths
          .map((m) => _closingMetricValue(data, m, _metric))
          .toList(),
      axis: selectedMonths
          .map((m) => DateFormat('MMM', 'id_ID').format(m))
          .toList(),
      aLabel: _monthLabel(_selectedClosing),
      bLabel: _monthLabel(compareEnd),
    );
  }

  List<DateTime> _closingMonths(_Data data) {
    final now = DateTime.now();
    final months = <DateTime>{
      for (var i = 0; i < 12; i++) DateTime(now.year, now.month - i),
      for (final closing in data.closings)
        if (closing.isLocked)
          DateTime(closing.startDate.year, closing.startDate.month),
    }.toList()
      ..sort((a, b) => b.compareTo(a));
    return months;
  }

  // ---------- kunci periode ----------

  Future<void> _confirmLock(_Data data, _Ringkasan summary) async {
    final month = _selectedClosing;
    final label = _monthLabel(month);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Kunci $label'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogRow('Omset', formatRupiah(summary.omset)),
            _dialogRow('Laba', formatRupiah(summary.labaBersih)),
            _dialogRow('Kas', formatRupiah(summary.arusKas)),
            _dialogRow('Nilai Stok', formatRupiah(summary.nilaiStok)),
            _dialogRow('Piutang', formatRupiah(summary.piutang)),
            _dialogRow('Hutang', formatRupiah(summary.hutang)),
            _dialogRow('Modal Akhir', formatRupiah(summary.modal)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('KUNCI'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _locking = true);
    try {
      final db = ref.read(localDatabaseProvider);
      final range = rentangBulanDariCermin(month);
      final startSummary = _hitung(
        data,
        RentangCermin(range.start, range.start),
      );
      final totalBeli = data.purchases
          .where((p) => !_isVoid(p.status) && range.contains(_purchaseDate(p)))
          .fold<double>(0, (sum, p) => sum + p.totalAmount);
      final soldProductIds = <String>{};
      final customerIds = <String>{};
      for (final tx in data.transactions) {
        if (_isVoid(tx.status) || !range.contains(tx.date)) continue;
        if (tx.customerId != null) customerIds.add(tx.customerId!);
      }
      final validTxIds = data.transactions
          .where((t) => !_isVoid(t.status) && range.contains(t.date))
          .map((t) => t.id)
          .toSet();
      for (final item in data.items) {
        if (validTxIds.contains(item.transactionId)) {
          soldProductIds.add(item.productId);
        }
      }
      final now = DateTime.now();
      await db.reportDao.lockClosingBook(ClosingBooksCompanion.insert(
        id: 'CLS-${month.year}-${month.month.toString().padLeft(2, '0')}',
        startDate: range.start,
        endDate: range.endExclusive.subtract(const Duration(microseconds: 1)),
        periode: 'BULANAN',
        periodeLabel: Value(label),
        omset: Value(summary.omset),
        hpp: Value(summary.hpp),
        totalBeli: Value(totalBeli),
        biaya: Value(summary.pengeluaran),
        labaKotor: Value(summary.labaKotor),
        labaBersih: Value(summary.labaBersih),
        kasMasuk: Value(summary.kasMasuk),
        kasKeluar: Value(summary.kasKeluar),
        arusKas: Value(summary.arusKas),
        totalVoid: Value(summary.voidCount),
        stockAkhir: Value(summary.nilaiStok),
        stockAwal: Value(startSummary.nilaiStok),
        piutangAkhir: Value(summary.piutang),
        hutangAkhir: Value(summary.hutang),
        modalAkhir: Value(summary.modal),
        categoryBreakdownJson: Value(jsonEncode({
          'kasMasuk': summary.kasMasuk,
          'kasKeluar': summary.kasKeluar,
          'arusKas': summary.arusKas,
          'void': summary.voidCount,
        })),
        totalTransaksi: Value(summary.transaksi),
        totalSkuTerjual: Value(soldProductIds.length),
        totalCustomer: Value(customerIds.length),
        isLocked: const Value(true),
        lockedBy: const Value('owner-01'),
        lockedAt: Value(now),
        createdAt: Value(now),
      ));
      await db.auditLogDao.logAction(
        userId: 'owner-01',
        userRole: 'owner',
        actionType: 'TUTUP_BUKU',
        tableName: 'closing_books',
        recordId: 'CLS-${month.year}-${month.month.toString().padLeft(2, '0')}',
        referenceId: label,
        newValue: jsonEncode({
          'omset': summary.omset,
          'labaBersih': summary.labaBersih,
          'arusKas': summary.arusKas,
          'stockAkhir': summary.nilaiStok,
          'piutangAkhir': summary.piutang,
          'hutangAkhir': summary.hutang,
          'modalAkhir': summary.modal,
          'void': summary.voidCount,
        }),
        description: 'Tutup buku $label',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label terkunci')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _locking = false);
    }
  }

  Widget _dialogRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            const SizedBox(width: 16),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );

  // ---------- UI ----------

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    final stream = Rx.combineLatestList<dynamic>([
      db.select(db.transactions).watch(),
      db.select(db.transactionItems).watch(),
      db.select(db.purchases).watch(),
      db.select(db.debtPayments).watch(),
      db.select(db.expenses).watch(),
      db.select(db.products).watch(),
      db.select(db.productBundleItems).watch(),
      db.select(db.stockMutations).watch(),
      db.select(db.receivables).watch(),
      db.select(db.payables).watch(),
      db.select(db.auditLogs).watch(),
      db.select(db.closingBooks).watch(),
    ]);
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF172033),
        elevation: 0,
        title: const Text(
          'Laporan & Tutup Buku',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Row(
              children: [
                Icon(Icons.circle, size: 9, color: Color(0xFF1E9E57)),
                SizedBox(width: 6),
                Text(
                  'LIVE',
                  style: TextStyle(
                    color: Color(0xFF137333),
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .8,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      body: StreamBuilder<List<dynamic>>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('${snapshot.error}'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final values = snapshot.data!;
          final data = _Data(
            transactions: values[0] as List<TransactionData>,
            items: values[1] as List<TransactionItemData>,
            purchases: values[2] as List<PurchaseData>,
            payments: values[3] as List<DebtPaymentData>,
            expenses: values[4] as List<ExpenseData>,
            products: values[5] as List<ProductData>,
            bundles: values[6] as List<ProductBundleItemData>,
            mutations: values[7] as List<StockMutationData>,
            receivables: values[8] as List<ReceivableData>,
            payables: values[9] as List<PayableData>,
            audits: values[10] as List<AuditLogData>,
            closings: values[11] as List<ClosingBookData>,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
            children: [
              _tabs(),
              const SizedBox(height: 12),
              _filters(),
              const SizedBox(height: 14),
              _summary(data),
              const _Divider3D(),
              _comparison(data),
              if (_tab == 2) ...[
                const SizedBox(height: 12),
                _closingHistory(data),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tabs() {
    const labels = ['Hari Ini', 'Periode', 'Tutup Buku'];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFE9EDF2),
        border: Border.all(color: const Color(0xFFD8DEE7)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => setState(() {
                  _tab = i;
                  _metric = i == 2 ? 'laba' : 'omset';
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: _tab == i ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: _tab == i
                        ? const [
                            BoxShadow(
                              color: Color(0x1A000000),
                              blurRadius: 5,
                              offset: Offset(0, 1),
                            )
                          ]
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _tab == i
                          ? const Color(0xFF172033)
                          : const Color(0xFF687386),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterField({
    required String label,
    required String value,
    required List<(String, String)> options,
    required ValueChanged<String?> onChanged,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
              color: Color(0xFF687386),
            ),
          ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            value: value,
            isExpanded: true,
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFD8DEE7)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: Color(0xFFD8DEE7)),
              ),
            ),
            style: const TextStyle(
              color: Color(0xFF172033),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            items: options
                .map((o) => DropdownMenuItem(
                      value: o.$1,
                      child: Text(o.$2, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    if (_tab == 0) {
      final isToday =
          awalHariCermin(_selectedDate) == awalHariCermin(DateTime.now());
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _filterField(
            label: 'Tanggal',
            value: isToday ? 'hariIni' : 'custom',
            options: [
              ('hariIni', 'Hari Ini'),
              ('custom', isToday ? 'Pilih Tanggal' : _dateLabel(_selectedDate)),
            ],
            onChanged: (value) async {
              if (value == 'hariIni') {
                setState(() => _selectedDate = awalHariCermin(DateTime.now()));
              } else {
                final picked = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2022),
                  lastDate: DateTime.now(),
                  initialDate: _selectedDate,
                );
                if (picked != null && mounted) {
                  setState(() => _selectedDate = awalHariCermin(picked));
                }
              }
            },
          ),
          const SizedBox(width: 7),
          _filterField(
            label: 'Banding',
            value: _dayCompare,
            options: const [
              ('kemarin', 'Kemarin'),
              ('rata7', 'Rata-rata 7 Hari'),
              ('hariIni', 'Hari Ini'),
            ],
            onChanged: (value) =>
                setState(() => _dayCompare = value ?? 'kemarin'),
          ),
          const SizedBox(width: 7),
          _filterField(
            label: 'Metrik',
            value: _metric,
            options: const [
              ('omset', 'Omset'),
              ('laba', 'Laba'),
              ('kas', 'Kas Masuk'),
            ],
            onChanged: (value) => setState(() => _metric = value ?? 'omset'),
          ),
        ],
      );
    }
    if (_tab == 1) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _filterField(
            label: 'Periode',
            value: _periodPreset,
            options: [
              ('hariIni', 'Hari Ini'),
              ('mingguIni', 'Minggu Ini'),
              ('bulanIni', 'Bulan Ini'),
              ('bulanLalu', 'Bulan Lalu'),
              ('tahunIni', 'Tahun Ini'),
              (
                'custom',
                _customRange == null
                    ? 'Pilih Range'
                    : _rangeLabel(RentangCermin(
                        _customRange!.start,
                        _customRange!.end.add(const Duration(days: 1)),
                      ))
              ),
            ],
            onChanged: (value) async {
              if (value == 'custom') {
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2022),
                  lastDate: DateTime.now(),
                  initialDateRange: _customRange,
                );
                if (picked != null && mounted) {
                  setState(() {
                    _customRange = picked;
                    _periodPreset = 'custom';
                  });
                }
              } else if (value != null) {
                setState(() => _periodPreset = value);
              }
            },
          ),
          const SizedBox(width: 7),
          _filterField(
            label: 'Banding',
            value: _periodCompare,
            options: [
              ('periodeLalu', 'Periode Lalu'),
              ('bulanIni', 'Bulan Ini'),
              ('tahunLalu', 'Tahun Lalu'),
              (
                'custom',
                _customCompareRange == null
                    ? 'Pilih Range'
                    : _rangeLabel(RentangCermin(
                        _customCompareRange!.start,
                        _customCompareRange!.end.add(const Duration(days: 1)),
                      ))
              ),
            ],
            onChanged: (value) async {
              if (value == 'custom') {
                final picked = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2022),
                  lastDate: DateTime.now(),
                  initialDateRange: _customCompareRange,
                );
                if (picked != null && mounted) {
                  setState(() {
                    _customCompareRange = picked;
                    _periodCompare = 'custom';
                  });
                }
              } else if (value != null) {
                setState(() => _periodCompare = value);
              }
            },
          ),
          const SizedBox(width: 7),
          _filterField(
            label: 'Metrik',
            value: _metric,
            options: const [
              ('omset', 'Omset'),
              ('laba', 'Laba'),
              ('kas', 'Arus Kas'),
            ],
            onChanged: (value) => setState(() => _metric = value ?? 'omset'),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _filterField(
          label: 'Closing',
          value:
              '${_selectedClosing.year}-${_selectedClosing.month.toString().padLeft(2, '0')}',
          options: [
            for (var i = 0; i < 12; i++)
              () {
                final month =
                    DateTime(DateTime.now().year, DateTime.now().month - i);
                return (
                  '${month.year}-${month.month.toString().padLeft(2, '0')}',
                  _monthLabel(month)
                );
              }(),
            if (_selectedClosing.isBefore(
                DateTime(DateTime.now().year, DateTime.now().month - 11)))
              (
                '${_selectedClosing.year}-${_selectedClosing.month.toString().padLeft(2, '0')}',
                _monthLabel(_selectedClosing)
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            final parts = value.split('-');
            setState(() => _selectedClosing =
                DateTime(int.parse(parts[0]), int.parse(parts[1])));
          },
        ),
        const SizedBox(width: 7),
        _filterField(
          label: 'Banding',
          value: _closingCompare,
          options: const [
            ('closingLalu', 'Closing Lalu'),
            ('closingIni', 'Closing Ini'),
            ('tahunLalu', 'Tahun Lalu'),
          ],
          onChanged: (value) =>
              setState(() => _closingCompare = value ?? 'closingLalu'),
        ),
        const SizedBox(width: 7),
        _filterField(
          label: 'Metrik',
          value: _metric,
          options: const [
            ('laba', 'Laba'),
            ('modal', 'Modal'),
            ('stok', 'Nilai Stok'),
            ('piutang', 'Piutang'),
            ('hutang', 'Hutang'),
          ],
          onChanged: (value) => setState(() => _metric = value ?? 'laba'),
        ),
      ],
    );
  }

  Widget _kpi(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFD8DEE7)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: .4,
              color: Color(0xFF687386),
            ),
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -.3,
                color: color ?? const Color(0xFF172033),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiGrid(List<(String, String)> values) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 1.65,
      children: values.map((v) => _kpi(v.$1, v.$2)).toList(),
    );
  }

  Widget _rows(List<(String, String, Color?)> rows) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFD8DEE7)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(rows[i].$1,
                      style: const TextStyle(color: Color(0xFF687386))),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: rows[i].$3 ?? const Color(0xFF172033),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (i != rows.length - 1)
              const Divider(height: 1, color: Color(0xFFD8DEE7)),
          ],
        ],
      ),
    );
  }

  Widget _summary(_Data data) {
    late String title;
    late String dateLabel;
    late _Ringkasan summary;
    late List<(String, String)> kpis;
    late List<(String, String, Color?)> rows;

    if (_tab == 0) {
      title = 'Hari Ini Live';
      dateLabel = _dateLabel(_selectedDate);
      summary = _hitung(data, _effective(rentangHariCermin(_selectedDate)));
      kpis = [
        ('Omset', formatRupiah(summary.omset)),
        ('Laba', formatRupiah(summary.labaBersih)),
        ('Kas Masuk', formatRupiah(summary.kasMasuk)),
        ('Void', '${summary.voidCount}'),
      ];
      rows = [
        ('Piutang Jatuh Tempo', formatRupiah(summary.piutangJatuhTempo), null),
        ('Hutang Jatuh Tempo', formatRupiah(summary.hutangJatuhTempo), null),
        (
          'Stok Kritis',
          '${summary.stokKritis} barang',
          summary.stokKritis > 0 ? const Color(0xFFC5221F) : null
        ),
        ('Audit', '${summary.voidCount} void', null),
      ];
    } else if (_tab == 1) {
      title = 'Rekap Periode';
      dateLabel = _rangeLabel(_periodRange());
      summary = _hitung(data, _effective(_periodRange()));
      kpis = [
        ('Omset', formatRupiah(summary.omset)),
        ('Laba', formatRupiah(summary.labaBersih)),
        ('Arus Kas', formatRupiah(summary.arusKas)),
        ('Nilai Stok', formatRupiah(summary.nilaiStok)),
      ];
      rows = [
        ('Piutang', formatRupiah(summary.piutang), null),
        ('Hutang', formatRupiah(summary.hutang), null),
        (
          'Margin',
          '${summary.margin.toStringAsFixed(1).replaceAll('.', ',')}%',
          null
        ),
        ('Transaksi', '${summary.transaksi}', null),
      ];
    } else {
      title = 'Tutup Buku Final';
      dateLabel = _monthLabel(_selectedClosing);
      final locked = _lockedClosing(data, _selectedClosing);
      summary = locked != null
          ? _snapshotRingkasan(data, locked)
          : _hitung(data, _effective(rentangBulanDariCermin(_selectedClosing)));
      kpis = [
        ('Laba Periode', formatRupiah(summary.labaBersih)),
        ('Nilai Stok', formatRupiah(summary.nilaiStok)),
        ('Modal Akhir', formatRupiah(summary.modal)),
        ('Status', locked == null ? 'Draft' : 'Terkunci'),
      ];
      rows = [
        ('Piutang', formatRupiah(summary.piutang), null),
        ('Hutang', formatRupiah(summary.hutang), null),
        ('Kas', formatRupiah(summary.arusKas), null),
        ('Audit', '${summary.voidCount} void', null),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            Text(dateLabel,
                style: const TextStyle(color: Color(0xFF687386), fontSize: 12)),
          ],
        ),
        const SizedBox(height: 10),
        _kpiGrid(kpis),
        const SizedBox(height: 12),
        _rows(rows),
      ],
    );
  }

  Widget _comparison(_Data data) {
    final chart = switch (_tab) {
      0 => _dayChart(data),
      1 => _periodChart(data),
      _ => _closingChart(data),
    };
    final delta = selisihPersenCermin(chart.aValue, chart.bValue);
    final metricLabel = switch (_metric) {
      'omset' => 'Omset',
      'laba' => 'Laba',
      'kas' => _tab == 0 ? 'Kas Masuk' : 'Arus Kas',
      'modal' => 'Modal',
      'stok' => 'Nilai Stok',
      'piutang' => 'Piutang',
      _ => 'Hutang',
    };
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _kpi(chart.aLabel, formatRupiah(chart.aValue))),
            const SizedBox(width: 8),
            Expanded(child: _kpi(chart.bLabel, formatRupiah(chart.bValue))),
            const SizedBox(width: 8),
            Expanded(
              child: _kpi(
                'Selisih',
                '${delta >= 0 ? '+' : ''}${delta.toStringAsFixed(1).replaceAll('.', ',')}%',
                color: delta >= 0
                    ? const Color(0xFF137333)
                    : const Color(0xFFC5221F),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFD8DEE7)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(metricLabel,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800)),
                  Flexible(
                    child: Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.end,
                      children: [
                        _legend(const Color(0xFF172033), chart.aLabel),
                        _legend(const Color(0xFF9AA3B2), chart.bLabel),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 190,
                width: double.infinity,
                child: CustomPaint(
                  painter: _ChartPainter(chart.a, chart.b),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: chart.axis
                    .map((label) => Text(
                          label,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFF687386),
                          ),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _legend(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF687386))),
      ],
    );
  }

  Widget _closingHistory(_Data data) {
    final months = _closingMonths(data);
    final locked = _lockedClosing(data, _selectedClosing);
    final summary = locked != null
        ? _snapshotRingkasan(data, locked)
        : _hitung(data, _effective(rentangBulanDariCermin(_selectedClosing)));
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFD8DEE7)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              for (var i = 0; i < months.length; i++) ...[
                InkWell(
                  onTap: () => setState(() => _selectedClosing = months[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 13, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _monthLabel(months[i]),
                          style: TextStyle(
                            fontWeight: months[i] == _selectedClosing
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                        _statusBadge(_lockedClosing(data, months[i]) != null),
                      ],
                    ),
                  ),
                ),
                if (i != months.length - 1)
                  const Divider(height: 1, color: Color(0xFFD8DEE7)),
              ],
            ],
          ),
        ),
        if (locked == null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _locking ? null : () => _confirmLock(data, summary),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF172033),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _locking ? 'MENGUNCI...' : 'KUNCI PERIODE',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .3,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _statusBadge(bool locked) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: locked ? const Color(0xFFE6F4EA) : const Color(0xFFFEF7E0),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        locked ? 'Terkunci' : 'Draft',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: locked ? const Color(0xFF137333) : const Color(0xFFB06000),
        ),
      ),
    );
  }
}

class _Divider3D extends StatelessWidget {
  const _Divider3D();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 14,
      margin: const EdgeInsets.symmetric(vertical: 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x33000000),
            Color(0x14000000),
            Color(0xFFE9EDF2),
            Color(0xF2FFFFFF),
            Color(0x1A000000),
          ],
          stops: [0, .28, .52, .78, 1],
        ),
        border: Border(
          top: BorderSide(color: Color(0x29000000)),
          bottom: BorderSide(color: Color(0xE6FFFFFF)),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  final List<double> a;
  final List<double> b;
  const _ChartPainter(this.a, this.b);

  @override
  void paint(Canvas canvas, Size size) {
    const padding = 12.0;
    final gridPaint = Paint()
      ..color = const Color(0xFFD8DEE7)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = padding + (size.height - padding * 2) * i / 4;
      canvas.drawLine(
          Offset(padding, y), Offset(size.width - padding, y), gridPaint);
    }
    final maxValue = math.max(
          a.isEmpty ? 0 : a.reduce(math.max),
          b.isEmpty ? 0 : b.reduce(math.max),
        ) *
        1.08;
    final minValue = math.min(
      a.isEmpty ? 0 : a.reduce(math.min),
      b.isEmpty ? 0 : b.reduce(math.min),
    );
    final floor = minValue < 0 ? minValue * 1.08 : 0.0;
    final span = (maxValue - floor).abs() < 0.0001 ? 1.0 : maxValue - floor;

    void drawSeries(List<double> values, Color color, double width) {
      if (values.isEmpty) return;
      final paint = Paint()
        ..color = color
        ..strokeWidth = width
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = values.length == 1
            ? size.width / 2
            : padding + (size.width - padding * 2) * i / (values.length - 1);
        final y = size.height -
            padding -
            ((values[i] - floor) / span) * (size.height - padding * 2);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }

    drawSeries(b, const Color(0xFF9AA3B2), 3);
    drawSeries(a, const Color(0xFF172033), 3.5);
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) =>
      oldDelegate.a != a || oldDelegate.b != b;
}
