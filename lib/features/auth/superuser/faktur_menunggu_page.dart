import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';
import 'package:ud_putra_kasir/features/auth/rooms/gps_absen.dart';

/// [KEWENANGAN-OWNER] Kotak masuk faktur sales Menunggu Owner.
/// Owner bisa Edit, tap Kirim (waktu tap jadi waktu faktur, stok
/// keluar, piutang lahir lewat jalur lama), atau Tidak Kirim
/// (draft tetap tersimpan berstatus Tidak Dikirim).
class FakturMenungguPage extends ConsumerStatefulWidget {
  const FakturMenungguPage({super.key});
  @override
  ConsumerState<FakturMenungguPage> createState() =>
      _FakturMenungguPageState();
}

class _FakturMenungguPageState extends ConsumerState<FakturMenungguPage> {
  bool _sibuk = false;

  bool _menunggu(SalesOrderData o) =>
      o.status == 'menunggu_owner' || o.status == 'belum_terkirim';

  Future<void> _tidakKirim(SalesOrderData o) async {
    final db = ref.read(localDatabaseProvider);
    await (db.update(db.salesOrders)..where((t) => t.id.equals(o.id)))
        .write(SalesOrdersCompanion(
      status: const Value('tidak_dikirim'),
      updatedAt: Value(DateTime.now()),
    ));
    if (mounted) setState(() {});
  }

  Future<void> _edit(SalesOrderData o) async {
    final db = ref.read(localDatabaseProvider);
    final items = await (db.select(db.salesOrderItems)
          ..where((t) => t.orderId.equals(o.id)))
        .get();
    if (!mounted) return;
    final qtyCtrls = {
      for (final it in items)
        it.id: TextEditingController(text: _angka(it.quantity))
    };
    final hargaCtrls = {
      for (final it in items)
        it.id: TextEditingController(text: _angka(it.price))
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        title: Text('Edit ${o.orderNo}'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final it in items) ...[
                Text(it.productName,
                    style: const TextStyle(
                        fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrls[it.id],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Qty'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: hargaCtrls[it.id],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Harga'),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Simpan Edit')),
        ],
      ),
    );
    if (ok != true) return;
    var subtotal = 0.0;
    await db.transaction(() async {
      for (final it in items) {
        final qty = double.tryParse(
                qtyCtrls[it.id]!.text.replaceAll('.', '').replaceAll(',', '.')) ??
            it.quantity;
        final harga = double.tryParse(hargaCtrls[it.id]!
                .text
                .replaceAll('.', '')
                .replaceAll(',', '.')) ??
            it.price;
        final sub = qty * harga;
        subtotal += sub;
        await (db.update(db.salesOrderItems)
              ..where((t) => t.id.equals(it.id)))
            .write(SalesOrderItemsCompanion(
          quantity: Value(qty),
          price: Value(harga),
          subtotal: Value(sub),
        ));
      }
      await (db.update(db.salesOrders)..where((t) => t.id.equals(o.id)))
          .write(SalesOrdersCompanion(
        subtotal: Value(subtotal),
        grandTotal: Value(subtotal - o.discountTotal),
        updatedAt: Value(DateTime.now()),
      ));
    });
    if (mounted) setState(() {});
  }

  String _angka(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Future<void> _kirim(SalesOrderData o) async {
    var metode = 'TUNAI';
    var tempo = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface,
          title: Text('Kirim ${o.orderNo}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${o.customerName ?? ''} · ${formatRupiah(o.grandTotal)}',
                  style: const TextStyle(
                      fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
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
                child: const Text('Kirim · Jadi Faktur')),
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
      if (items.isEmpty) throw Exception('Faktur kosong');
      final toko = await (db.select(db.customers)
            ..where((t) => t.id.equals(o.customerId)))
          .getSingleOrNull();
      // Waktu Owner tap Kirim = waktu faktur.
      final now = DateTime.now();
      final txId = 'TRX-${now.microsecondsSinceEpoch}';
      final invoiceNo = 'INV-${now.millisecondsSinceEpoch}';
      final hariTempo = int.tryParse(
              RegExp(r'\d+').firstMatch(toko?.paymentType ?? '')?.group(0) ??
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
      await db.transaction(() async {
        final segar = await (db.select(db.salesOrders)
              ..where((t) => t.id.equals(o.id)))
            .getSingle();
        if (!_menunggu(segar)) {
          throw Exception('Sudah diputuskan: ${segar.status}');
        }
        await db.prosesTransaksiPenyimpanan(
          dataTransaksi: TransactionsCompanion.insert(
            id: txId,
            invoiceNo: invoiceNo,
            salesId: Value(o.salesId),
            customerId: Value(o.customerId),
            subtotal: o.subtotal,
            grandTotal: o.grandTotal,
            discountTotal: Value(o.discountTotal),
            payAmount: Value(tempo ? 0 : o.grandTotal),
            remainingDebt: Value(tempo ? o.grandTotal : 0),
            paymentMethod: Value(metode),
            status: Value(tempo ? 'unpaid' : 'paid'),
            dueDate:
                Value(tempo ? now.add(Duration(days: hariTempo)) : null),
            notes: Value('Surat Pesanan ${o.orderNo} · dikirim Owner'),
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✓ ${o.orderNo} terkirim, faktur $invoiceNo')));
      setState(() {});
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
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Faktur Menunggu Owner',
            style:
                TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        children: [
          StreamBuilder<List<SalesOrderData>>(
            stream: (db.select(db.salesOrders)
                  ..orderBy([(t) => OrderingTerm.desc(t.date)]))
                .watch(),
            builder: (_, snap) {
              final semua = snap.data ?? [];
              final menunggu = semua.where(_menunggu).toList();
              final diputuskan = semua.where((o) => !_menunggu(o)).take(20);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (menunggu.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Tidak ada faktur menunggu.'),
                    ),
                  for (final o in menunggu)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${o.orderNo} · ${o.customerName ?? ''}',
                                style: const TextStyle(
                                    fontFamily: 'Poppins',
                                    fontWeight: FontWeight.w900)),
                            Text(
                                '${o.date.day}/${o.date.month}/${o.date.year} · ${formatRupiah(o.grandTotal)}'
                                '${o.discountStatus == 'menunggu_owner' ? ' · Diskon menunggu Owner' : ''}',
                                style: const TextStyle(fontFamily: 'Poppins')),
                            const SizedBox(height: 8),
                            Row(children: [
                              OutlinedButton(
                                onPressed: _sibuk ? null : () => _edit(o),
                                child: const Text('Edit'),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed:
                                    _sibuk ? null : () => _tidakKirim(o),
                                child: const Text('Tidak Kirim'),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton(
                                  onPressed: _sibuk ? null : () => _kirim(o),
                                  child: const Text('Kirim'),
                                ),
                              ),
                            ]),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text('Sudah Diputuskan',
                      style: TextStyle(
                          fontFamily: 'Poppins',
                          fontWeight: FontWeight.w900)),
                  for (final o in diputuskan)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${o.orderNo} · ${o.customerName ?? ''}',
                          style: const TextStyle(fontFamily: 'Poppins')),
                      subtitle: Text(
                          o.status == 'terkirim'
                              ? 'Terkirim · Faktur ${o.invoiceNo ?? ''}'
                              : 'Tidak Dikirim',
                          style: const TextStyle(fontFamily: 'Poppins')),
                      trailing: Text(formatRupiah(o.grandTotal),
                          style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontWeight: FontWeight.w800)),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          const Text('Bukti Absen Kunjungan',
              style:
                  TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w900)),
          StreamBuilder<List<KunjunganAbsenData>>(
            stream: (db.select(db.kunjunganAbsens)
                  ..orderBy([(t) => OrderingTerm.desc(t.waktuGps)])
                  ..limit(50))
                .watch(),
            builder: (_, snap) {
              final list = snap.data ?? [];
              if (list.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Belum ada absen kunjungan.'),
                );
              }
              return Column(children: [
                for (final a in list)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.photo_camera_rounded),
                    title: Text('${a.salesName} · ${a.customerName}',
                        style: const TextStyle(fontFamily: 'Poppins')),
                    subtitle: Text(
                        '${a.waktuGps.day}/${a.waktuGps.month}/${a.waktuGps.year} '
                        '${a.waktuGps.hour.toString().padLeft(2, '0')}:${a.waktuGps.minute.toString().padLeft(2, '0')} · ${a.alamat}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Poppins')),
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor:
                          Theme.of(context).colorScheme.surface,
                      builder: (_) => SafeArea(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: BuktiAbsenSheet(absen: a),
                        ),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}
