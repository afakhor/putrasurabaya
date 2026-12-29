import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/features/auth/auth_provider.dart';
import 'package:ud_putra_kasir/features/auth/login_main_page.dart';
import 'package:ud_putra_kasir/features/auth/rooms/salesman_dashboard.dart';
import 'package:ud_putra_kasir/core/utils/pembagian_customer.dart';
import 'package:ud_putra_kasir/features/auth/salesman_policy.dart';
import 'package:ud_putra_kasir/features/auth/superuser/product/product_page.dart';

/// [RUANG-SALESMAN] Navbar hanya Dashboard, Master, Shortcut.
/// Tidak ada Admin, Akses, Audit, HPP, laba, supplier, hutang,
/// laporan Owner, atau tutup buku di ruang ini.
class SalesmanShell extends ConsumerStatefulWidget {
  final UserData user;
  const SalesmanShell({super.key, required this.user});

  @override
  ConsumerState<SalesmanShell> createState() => _SalesmanShellState();
}

class _SalesmanShellState extends ConsumerState<SalesmanShell> {
  int _index = 0;

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Konfirmasi Logout'),
        content: Text('Yakin keluar dari Salesman ${widget.user.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await ref.read(authNotifierProvider.notifier).logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginMainPage()),
      (route) => false,
    );
  }

  void _open(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? const Color(0xFF0F172A) : Colors.white;
    final pages = [
      _DashboardSalesman(user: user, onOpen: _open),
      _MasterSalesman(user: user, onOpen: _open),
      _ShortcutSalesman(user: user, onOpen: _open),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: ClipRRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: AppBar(
              backgroundColor: surface.withOpacity(isDark ? 0.65 : 0.78),
              elevation: 0,
              scrolledUnderElevation: 0,
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.person_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'SALESMAN',
                          style: TextStyle(
                            color: isDark ? Colors.white54 : Colors.black54,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            fontFamily: 'Poppins',
                          ),
                        ),
                        Text(
                          user.salesArea == null || user.salesArea!.isEmpty
                              ? user.name
                              : '${user.name} · ${user.salesArea}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            fontFamily: 'Poppins',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Logout',
                  icon: const Icon(
                    Icons.logout_rounded,
                    color: Colors.redAccent,
                    size: 22,
                  ),
                  onPressed: _logout,
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _index, children: pages),
      ),
      bottomNavigationBar: Container(
        margin: const EdgeInsets.all(12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              decoration: BoxDecoration(
                color: surface.withOpacity(isDark ? 0.70 : 0.82),
                borderRadius: BorderRadius.circular(24),
              ),
              child: NavigationBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                height: 65,
                selectedIndex: _index,
                onDestinationSelected: (i) => setState(() => _index = i),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: 'Dashboard',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.inventory_2_outlined),
                    selectedIcon: Icon(Icons.inventory_2_rounded),
                    label: 'Master',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.bolt_outlined),
                    selectedIcon: Icon(Icons.bolt_rounded),
                    label: 'Shortcut',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _OpenPage = void Function(Widget page);

class _DashboardSalesman extends StatelessWidget {
  final UserData user;
  final _OpenPage onOpen;
  const _DashboardSalesman({required this.user, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    // [DASHBOARD-SALESMAN] Kotak-kotak berawal dari Kunjungan RKS:
    // Omset, Tagihan Tempo, Surat Pesanan, Stock Update, Customer,
    // Pengajuan, Sinkron. Hak & Kewajiban Master saja.
    return SalesmanDashboard(
      user: user,
      onTambahCustomer: () => onOpen(_CustomerSalesmanPage(user: user)),
      onPengajuan: () => onOpen(const _PengajuanPage()),
      onSinkron: () => onOpen(const _SinkronPage()),
    );
  }
}

class _MasterSalesman extends StatelessWidget {
  final UserData user;
  final _OpenPage onOpen;
  const _MasterSalesman({required this.user, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return _PageList(
      title: 'Master',
      children: [
        _TileGrid([
          _TileData(
            Icons.people_alt_rounded,
            'Customer',
            'Dari Owner · tambah sendiri',
            () => onOpen(_CustomerSalesmanPage(user: user)),
          ),
          _TileData(
            Icons.inventory_2_rounded,
            'Katalog',
            'Barang · harga jual · stok',
            () => onOpen(const _KatalogSalesmanPage()),
          ),
          _TileData(
            Icons.account_balance_wallet_rounded,
            'Piutang',
            'Customer tugas saya',
            () => onOpen(const _PiutangPage()),
          ),
          _TileData(
            Icons.fact_check_rounded,
            'Pengajuan',
            'Diskon · void · retur · customer',
            () => onOpen(const _PengajuanPage()),
          ),
          _TileData(
            Icons.rule_rounded,
            'Hak & Kewajiban',
            'Batas Salesman',
            () => onOpen(const _HakKewajibanPage()),
          ),
        ]),
      ],
    );
  }
}

class _ShortcutSalesman extends StatelessWidget {
  final UserData user;
  final _OpenPage onOpen;
  const _ShortcutSalesman({required this.user, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final bolehTagih = SalesmanPolicy.can(user, 'canCollectPayment');
    final bolehCustomer = SalesmanPolicy.can(user, 'canCreateCustomer');
    final bolehRetur = SalesmanPolicy.can(user, 'canProcessReturn');

    return _PageList(
      title: 'Shortcut',
      children: [
        _TileGrid([
          _TileData(
            Icons.add_shopping_cart_rounded,
            'Buat Faktur',
            'Harga normal · draft diskon',
            () => onOpen(const _FakturPage()),
          ),
          _TileData(
            Icons.payments_rounded,
            'Terima Bayaran',
            bolehTagih ? 'Piutang tugas saya' : 'Tidak diizinkan Owner',
            () => onOpen(_TerimaBayaranPage(boleh: bolehTagih)),
          ),
          _TileData(
            Icons.percent_rounded,
            'Ajukan Diskon',
            'Draft Menunggu Owner',
            () => onOpen(const _PengajuanPage()),
          ),
          _TileData(
            Icons.block_rounded,
            'Ajukan Void',
            'Keputusan Owner',
            () => onOpen(const _PengajuanPage()),
          ),
          _TileData(
            Icons.assignment_return_rounded,
            'Ajukan Retur',
            bolehRetur ? 'Kondisi · foto · Owner' : 'Tidak diizinkan Owner',
            () => onOpen(const _PengajuanPage()),
          ),
          _TileData(
            Icons.person_add_alt_1_rounded,
            'Ajukan Customer',
            bolehCustomer ? 'Menunggu Owner' : 'Tidak diizinkan Owner',
            () => onOpen(_CustomerSalesmanPage(user: user)),
          ),
          _TileData(
            Icons.sync_rounded,
            'Sinkron',
            'Belum tersambung',
            () => onOpen(const _SinkronPage()),
          ),
        ]),
      ],
    );
  }
}

/// [PEMBAGIAN-CUSTOMER] Customer tugas aktif Sales ini + pengajuan
/// customer barunya (menunggu/ditolak). Customer Sales lain dan
/// customer Owner belum dibagi tidak tampil.
class _CustomerSalesmanPage extends ConsumerWidget {
  final UserData user;
  const _CustomerSalesmanPage({required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    final bolehAjukan = SalesmanPolicy.can(user, 'canCreateCustomer');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Customer Saya',
            style: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Tutup',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: StreamBuilder<List<CustomerData>>(
        stream: db.customerDao.watchSemuaCustomerOwner(),
        builder: (context, snap) {
          final semua = snap.data ?? const <CustomerData>[];
          final tugas = semua
              .where((c) => customerTugasSales(
                    assignedSalesId: c.assignedSalesId,
                    statusPersetujuan: c.statusPersetujuan,
                    status: c.status,
                    salesId: user.id,
                  ))
              .toList();
          final pengajuan = semua
              .where((c) => pengajuanCustomerSales(
                    requestedBySalesId: c.requestedBySalesId,
                    statusPersetujuan: c.statusPersetujuan,
                    salesId: user.id,
                  ))
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 28),
            children: [
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: Text(bolehAjukan
                      ? 'Ajukan Customer Baru · Menunggu Owner'
                      : 'Ajukan Customer Baru — tidak diizinkan'),
                  onPressed: bolehAjukan
                      ? () => _ajukan(context, db)
                      : null,
                ),
              ),
              const SizedBox(height: 14),
              Text('Customer Tugas (${tugas.length})',
                  style: const TextStyle(
                      fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
              if (tugas.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Belum ada customer tugas dari Owner.'),
                ),
              for (final c in tugas)
                Card(
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.storefront_rounded),
                    title: Text(c.name,
                        style: const TextStyle(
                            fontFamily: 'Poppins',
                            fontWeight: FontWeight.w700,
                            fontSize: 13)),
                    subtitle: Text(
                        '${c.wa ?? c.phone ?? '-'} · ${c.kota ?? '-'} · ${labelTierTb(c.tierHarga)} · ${c.paymentType}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                ),
              if (pengajuan.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Pengajuan Saya',
                    style: TextStyle(
                        fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
                for (final c in pengajuan)
                  Card(
                    child: ListTile(
                      dense: true,
                      leading: Icon(
                          c.statusPersetujuan == kPersetujuanMenunggu
                              ? Icons.hourglass_top_rounded
                              : Icons.cancel_rounded),
                      title: Text(c.name,
                          style: const TextStyle(
                              fontFamily: 'Poppins',
                              fontWeight: FontWeight.w700,
                              fontSize: 13)),
                      subtitle: Text(
                          '${c.wa ?? c.phone ?? '-'} · ${c.kota ?? '-'}',
                          style: const TextStyle(fontSize: 11)),
                      trailing: Text(labelPersetujuan(c.statusPersetujuan),
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _ajukan(BuildContext context, LocalDatabase db) async {
    final namaC = TextEditingController();
    final waC = TextEditingController();
    final kotaC = TextEditingController();
    final alamatC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        title: const Text('Ajukan Customer Baru',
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
                decoration: const InputDecoration(labelText: 'No HP/WA')),
            TextField(
                controller: kotaC,
                decoration: const InputDecoration(labelText: 'Kota')),
            TextField(
                controller: alamatC,
                decoration: const InputDecoration(labelText: 'Alamat')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Ajukan')),
        ],
      ),
    );
    if (ok != true || namaC.text.trim().isEmpty || !context.mounted) return;
    final dobel = await db.customerDao.cariDobel(
        name: namaC.text.trim(),
        wa: waC.text.trim().isEmpty ? null : waC.text.trim());
    if (!context.mounted) return;
    if (dobel != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sudah ada: ${dobel.name}')));
      return;
    }
    // Tier/tempo/plafon ditetapkan Owner; pengajuan memakai default
    // Umum/Tunai dan belum bisa difaktur sebelum disetujui.
    await db.customerDao.createCustomerFull(
      name: namaC.text.trim(),
      wa: waC.text.trim().isEmpty ? null : waC.text.trim(),
      kota: kotaC.text.trim().isEmpty ? null : kotaC.text.trim(),
      address: alamatC.text.trim().isEmpty ? null : alamatC.text.trim(),
      sumberCustomer: kSumberSales,
      statusPersetujuan: kPersetujuanMenunggu,
      requestedBySalesId: user.id,
    );
    await db.auditLogDao.catat(userId: user.id, userRole: 'salesman', aksi: 'AJUKAN_CUSTOMER', judul: 'Salesman ajukan customer ${namaC.text.trim()}', deskripsi: 'Menunggu Owner', fraud: true);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Pengajuan terkirim · Menunggu Owner')));
    }
  }
}

class _KatalogSalesmanPage extends StatelessWidget {
  const _KatalogSalesmanPage();

  @override
  Widget build(BuildContext context) {
    // [KATALOG-SALESMAN] Katalog Barang sama persis login Owner,
    // hanya tanpa FAB dan tanpa aksi/info Owner.
    return Scaffold(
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
    );
  }
}

class _FakturPage extends StatelessWidget {
  const _FakturPage();

  @override
  Widget build(BuildContext context) {
    return const _PageScaffold(
      title: 'Faktur',
      children: [
        _InfoCard(
          Icons.receipt_long_rounded,
          'Faktur',
          [
            'Customer aktif tugas saya.',
            'Harga mengikuti tier customer.',
            'Faktur harga normal bisa final.',
            'Diskon menjadi Draft Menunggu Owner.',
            'Stok belum keluar dan piutang belum lahir sebelum diskon disetujui.',
            'Void dan koreksi final melalui pengajuan Owner.',
          ],
        ),
      ],
    );
  }
}

class _PiutangPage extends StatelessWidget {
  const _PiutangPage();

  @override
  Widget build(BuildContext context) {
    return const _PageScaffold(
      title: 'Piutang',
      children: [
        _InfoCard(
          Icons.account_balance_wallet_rounded,
          'Piutang',
          [
            'Hanya piutang customer tugas saya.',
            'Piutang Salesman lain tidak tampil.',
            'Pembayaran dicatat hari yang sama.',
            'Bukti transfer disimpan dan uang tunai disetor.',
            'Janji bayar dicatat pada customer tugas.',
          ],
        ),
      ],
    );
  }
}

class _TerimaBayaranPage extends StatelessWidget {
  final bool boleh;
  const _TerimaBayaranPage({required this.boleh});

  @override
  Widget build(BuildContext context) {
    return _PageScaffold(
      title: 'Terima Bayaran',
      children: [
        _InfoCard(
          Icons.payments_rounded,
          'Terima Bayaran',
          [
            boleh
                ? 'Boleh menerima pembayaran piutang tugas saya.'
                : 'Owner belum mengizinkan terima pembayaran.',
            'Catat pada hari yang sama.',
            'Simpan bukti transfer dan setor uang tunai.',
          ],
        ),
      ],
    );
  }
}

class _SinkronPage extends StatelessWidget {
  const _SinkronPage();

  @override
  Widget build(BuildContext context) {
    return const _PageScaffold(
      title: 'Sinkron',
      children: [
        _InfoCard(
          Icons.sync_rounded,
          'Sinkron',
          [
            'Salesman tetap bisa bekerja offline.',
            'Antrean dikirim saat online.',
            'Sinkron ulang tidak boleh menggandakan faktur atau pembayaran.',
          ],
        ),
      ],
    );
  }
}

class _PengajuanPage extends StatelessWidget {
  const _PengajuanPage();

  @override
  Widget build(BuildContext context) {
    return const _PageScaffold(
      title: 'Pengajuan',
      children: [
        _InfoCard(
          Icons.percent_rounded,
          'Diskon',
          [
            'Faktur menjadi Draft Menunggu Owner.',
            'Stok belum keluar, piutang belum lahir, belum cetak final.',
            'Owner setuju menjadi final; Owner tolak kembali harga normal atau batal.',
          ],
        ),
        SizedBox(height: 12),
        _InfoCard(
          Icons.block_rounded,
          'Void & Koreksi',
          [
            'Faktur final tidak diedit atau dihapus Salesman.',
            'Void dan koreksi melalui pengajuan Owner.',
          ],
        ),
        SizedBox(height: 12),
        _InfoCard(
          Icons.assignment_return_rounded,
          'Retur',
          [
            'Salesman mencatat barang, qty, kondisi, dan foto.',
            'Keputusan retur final oleh Owner.',
          ],
        ),
        SizedBox(height: 12),
        _InfoCard(
          Icons.people_alt_rounded,
          'Customer, Tier, Tempo, Plafon',
          [
            'Customer baru dan update identitas menunggu Owner.',
            'Naik tier, tempo, dan plafon wajib persetujuan Owner.',
          ],
        ),
      ],
    );
  }
}

class _HakKewajibanPage extends StatelessWidget {
  const _HakKewajibanPage();

  @override
  Widget build(BuildContext context) {
    return const _PageScaffold(
      title: 'Hak & Kewajiban Salesman',
      children: [
        _InfoCard(
          Icons.check_circle_rounded,
          'Hak Salesman',
          SalesmanPolicy.hak,
        ),
        SizedBox(height: 12),
        _InfoCard(
          Icons.assignment_turned_in_rounded,
          'Kewajiban Salesman',
          SalesmanPolicy.kewajiban,
        ),
        SizedBox(height: 12),
        _InfoCard(
          Icons.lock_rounded,
          'Otoritas Owner',
          SalesmanPolicy.otoritasOwner,
        ),
      ],
    );
  }
}

class _PageList extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _PageList({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
      children: [
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Poppins',
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    );
  }
}

class _PageScaffold extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _PageScaffold({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          title,
          style: const TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
        children: children,
      ),
    );
  }
}

class _TileData {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _TileData(this.icon, this.title, this.subtitle, this.onTap);
}

class _TileGrid extends StatelessWidget {
  final List<_TileData> tiles;
  const _TileGrid(this.tiles);

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: tiles.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 1.18,
      ),
      itemBuilder: (context, i) {
        final tile = tiles[i];
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return Material(
          color: (isDark ? const Color(0xFF0F172A) : Colors.white)
              .withOpacity(0.86),
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: tile.onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(tile.icon, size: 30),
                  const Spacer(),
                  Text(
                    tile.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tile.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 11,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final List<String> lines;
  const _InfoCard(this.icon, this.title, this.lines);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: (isDark ? const Color(0xFF0F172A) : Colors.white)
            .withOpacity(0.88),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(
                    child: Text(
                      line,
                      style: const TextStyle(
                        fontFamily: 'Poppins',
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
