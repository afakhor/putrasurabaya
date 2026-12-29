import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_database.dart';
import '../../../core/utils/pembagian_customer.dart';
import '../auth_provider.dart';

/// [PEMBAGIAN-CUSTOMER] Owner membagi customer ke Salesman.
/// Semua customer Sales adalah customer Owner; customer Owner boleh
/// belum dibagi. Pengajuan Sales menunggu persetujuan di sini.
class PembagianCustomerPage extends ConsumerStatefulWidget {
  /// Bila dibuka dari Pengaturan Sales, filter awal Sales itu.
  final String? awalSalesId;
  const PembagianCustomerPage({super.key, this.awalSalesId});

  @override
  ConsumerState<PembagianCustomerPage> createState() =>
      _PembagianCustomerPageState();
}

class _PembagianCustomerPageState
    extends ConsumerState<PembagianCustomerPage> {
  // 'semua' | 'belum' | 'menunggu' | salesId
  late String _filter;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _filter = widget.awalSalesId ?? 'semua';
  }

  String get _ownerId => ref.read(currentUserProvider)?.id ?? 'owner-01';

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pembagian Customer',
            style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Tambah Customer',
            icon: const Icon(Icons.person_add_alt_1_rounded),
            onPressed: () => _tambahCustomer(db),
          ),
        ],
      ),
      body: StreamBuilder<List<UserData>>(
        stream: db.userDao.watchAllSalesmen(),
        builder: (context, snapSales) {
          final sales = snapSales.data ?? const <UserData>[];
          final namaSales = {for (final u in sales) u.id: u.name};
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Cari customer / WA',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _q = v.toLowerCase()),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(children: [
                  _chip('Semua', 'semua'),
                  _chip('Belum Dibagi', 'belum'),
                  _chip('Menunggu Owner', 'menunggu'),
                  for (final u in sales) _chip(u.name, u.id),
                ]),
              ),
              Expanded(
                child: StreamBuilder<List<CustomerData>>(
                  stream: db.customerDao.watchSemuaCustomerOwner(),
                  builder: (context, snap) {
                    final semua = snap.data ?? const <CustomerData>[];
                    final list = semua.where((c) {
                      if (_q.isNotEmpty &&
                          !c.name.toLowerCase().contains(_q) &&
                          !(c.wa ?? '').contains(_q) &&
                          !(c.phone ?? '').contains(_q)) {
                        return false;
                      }
                      switch (_filter) {
                        case 'semua':
                          return true;
                        case 'belum':
                          return c.assignedSalesId == null &&
                              c.statusPersetujuan == kPersetujuanAktif;
                        case 'menunggu':
                          return c.statusPersetujuan ==
                              kPersetujuanMenunggu;
                        default:
                          return c.assignedSalesId == _filter ||
                              (c.requestedBySalesId == _filter &&
                                  c.statusPersetujuan != kPersetujuanAktif);
                      }
                    }).toList();
                    if (list.isEmpty) {
                      return const Center(child: Text('Tidak ada customer.'));
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final c = list[i];
                        final menunggu =
                            c.statusPersetujuan == kPersetujuanMenunggu;
                        final ditolak =
                            c.statusPersetujuan == kPersetujuanDitolak;
                        final penanggung = c.assignedSalesId == null
                            ? 'Belum Dibagi'
                            : (namaSales[c.assignedSalesId] ??
                                c.assignedSalesId!);
                        final pengaju = c.requestedBySalesId == null
                            ? ''
                            : ' · diajukan ${namaSales[c.requestedBySalesId] ?? c.requestedBySalesId}';
                        return Card(
                          child: ListTile(
                            dense: true,
                            title: Text(c.name,
                                style: const TextStyle(
                                    fontFamily: 'Poppins',
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13)),
                            subtitle: Text(
                              menunggu || ditolak
                                  ? '${labelPersetujuan(c.statusPersetujuan)}$pengaju'
                                  : '$penanggung · ${labelTierTb(c.tierHarga)} · ${c.paymentType}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            trailing: menunggu
                                ? Row(mainAxisSize: MainAxisSize.min, children: [
                                    IconButton(
                                      tooltip: 'Setujui',
                                      icon: const Icon(
                                          Icons.check_circle_rounded,
                                          color: Colors.green),
                                      onPressed: () async {
                                        await db.customerDao.setujuiCustomer(
                                            customerId: c.id,
                                            byOwnerId: _ownerId);
                                        _snack('${c.name} aktif');
                                      },
                                    ),
                                    IconButton(
                                      tooltip: 'Tolak',
                                      icon: const Icon(Icons.cancel_rounded,
                                          color: Colors.red),
                                      onPressed: () async {
                                        await db.customerDao.tolakCustomer(
                                            customerId: c.id,
                                            byOwnerId: _ownerId);
                                        _snack('${c.name} ditolak');
                                      },
                                    ),
                                  ])
                                : const Icon(Icons.chevron_right_rounded),
                            onTap: () => _detail(db, c, sales, namaSales),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _chip(String label, String nilai) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text(label),
          selected: _filter == nilai,
          onSelected: (_) => setState(() => _filter = nilai),
        ),
      );

  void _snack(String pesan) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(pesan)));
    }
  }

  Future<void> _detail(LocalDatabase db, CustomerData c,
      List<UserData> sales, Map<String, String> namaSales) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                  child: Text(c.name,
                      style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ]),
              Text(
                '${c.wa ?? c.phone ?? '-'} · ${c.kota ?? '-'} · ${labelTierTb(c.tierHarga)} · ${c.paymentType} · ${labelPersetujuan(c.statusPersetujuan)}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Text('Berikan ke Sales',
                  style: TextStyle(
                      fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                ChoiceChip(
                  label: const Text('Belum Dibagi'),
                  selected: c.assignedSalesId == null &&
                      c.statusPersetujuan == kPersetujuanAktif,
                  onSelected: c.statusPersetujuan == kPersetujuanAktif
                      ? (_) async {
                          await db.customerDao.bagiCustomer(
                              customerId: c.id,
                              keSalesId: null,
                              byOwnerId: _ownerId);
                          if (ctx.mounted) Navigator.pop(ctx);
                        }
                      : null,
                ),
                for (final u in sales)
                  ChoiceChip(
                    label: Text(u.name),
                    selected: c.assignedSalesId == u.id,
                    onSelected: c.statusPersetujuan == kPersetujuanAktif
                        ? (_) async {
                            await db.customerDao.bagiCustomer(
                                customerId: c.id,
                                keSalesId: u.id,
                                byOwnerId: _ownerId);
                            if (ctx.mounted) Navigator.pop(ctx);
                          }
                        : null,
                  ),
              ]),
              if (c.statusPersetujuan == kPersetujuanMenunggu) ...[
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Setujui'),
                      onPressed: () async {
                        await db.customerDao.setujuiCustomer(
                            customerId: c.id, byOwnerId: _ownerId);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.close_rounded),
                      label: const Text('Tolak'),
                      onPressed: () async {
                        await db.customerDao.tolakCustomer(
                            customerId: c.id, byOwnerId: _ownerId);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 16),
              const Text('Riwayat Pembagian',
                  style: TextStyle(
                      fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
              StreamBuilder<List<CustomerAssignmentHistoryData>>(
                stream: db.customerDao.watchRiwayatCustomer(c.id),
                builder: (context, snap) {
                  final rows = snap.data ?? const [];
                  if (rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('Belum ada riwayat.',
                          style: TextStyle(fontSize: 12)),
                    );
                  }
                  String nama(String? id) =>
                      id == null ? 'Belum Dibagi' : (namaSales[id] ?? id);
                  return Column(
                    children: [
                      for (final r in rows)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                              '${r.aksi} · ${nama(r.fromSalesId)} → ${nama(r.toSalesId)}',
                              style: const TextStyle(fontSize: 12)),
                          subtitle: Text(
                              '${r.createdAt.day}/${r.createdAt.month}/${r.createdAt.year} · Owner ${r.byOwnerId}',
                              style: const TextStyle(fontSize: 11)),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _tambahCustomer(LocalDatabase db) async {
    final sales = await db.userDao.watchAllSalesmen().first;
    if (!mounted) return;
    final namaC = TextEditingController();
    final waC = TextEditingController();
    final kotaC = TextEditingController();
    String tier = 'Umum';
    String kategori = 'Cash';
    String? keSales;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface,
          title: const Text('Customer Baru',
              style: TextStyle(fontFamily: 'Poppins', fontSize: 15)),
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
                // [TB-LEVEL] Nilai tersimpan tetap lama, tampilan TB.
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
                items: ['Cash', 'Tempo 30', 'Tempo 45', 'Tempo 60', 'Tempo 90']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => setD(() => kategori = v ?? 'Cash'),
              ),
              DropdownButtonFormField<String?>(
                value: keSales,
                decoration:
                    const InputDecoration(labelText: 'Berikan ke Sales'),
                items: [
                  const DropdownMenuItem<String?>(
                      value: null, child: Text('Belum Dibagi')),
                  for (final u in sales)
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
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Simpan')),
          ],
        ),
      ),
    );
    if (ok != true || namaC.text.trim().isEmpty) return;
    final dobel = await db.customerDao.cariDobel(
        name: namaC.text.trim(),
        wa: waC.text.trim().isEmpty ? null : waC.text.trim());
    if (dobel != null) {
      _snack('Sudah ada: ${dobel.name}');
      return;
    }
    await db.customerDao.createCustomerFull(
      name: namaC.text.trim(),
      wa: waC.text.trim().isEmpty ? null : waC.text.trim(),
      kota: kotaC.text.trim().isEmpty ? null : kotaC.text.trim(),
      tierHarga: tier,
      paymentType: kategori,
      assignedSalesId: keSales,
      sumberCustomer: kSumberOwner,
      statusPersetujuan: kPersetujuanAktif,
    );
    _snack('Customer tersimpan');
  }
}
