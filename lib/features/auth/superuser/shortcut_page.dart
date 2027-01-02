import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:intl/intl.dart';
import 'form_satu_pintu_page.dart';
import 'master_barang_page.dart';
import 'payables/payables_dashboard_page.dart';
import 'payables/payables_list_page.dart';
import 'receivables/receivables_dashboard_page.dart';
import 'receivables/receivables_list_page.dart';
import 'stock/mutasi_stock_page.dart';
import 'stock/opname_lengkap_page.dart';
import 'product/product_page.dart';
import 'reports/cermin_laba_page.dart'; // [CERMIN-LABA]
import 'reports/akuntansi_page.dart'; // [GRAFT-SEKAWAN]

/// Shortcut Bos: 1 Input Invoice, 2 Input Pembayaran (dipertahankan),
/// 3 Mutasi Stok, 4 Stok Opname, 5 Jatuh Tempo, 6 Master Barang,
/// 7 Customer & Supplier, 8 Laporan & Tutup Buku.
/// Ketuk bar judul untuk maximize, ketuk lagi untuk minimize.
/// Semua angka di bawahnya stream dari database: berubah sendiri
/// setiap ada input baru, tanpa refresh manual.
class ShortcutPage extends ConsumerStatefulWidget {
  const ShortcutPage({super.key});
  @override ConsumerState<ShortcutPage> createState() => _ShortcutPageState();
}

class _ShortcutPageState extends ConsumerState<ShortcutPage> {
  /// Nomor shortcut yang sedang maximize. Awalnya cuma Shortcut 1,
  /// supaya halaman ringkas; yang lain ketuk bar-nya untuk membuka.
  final Set<int> _terbuka = {1};

  void _toggle(int no) => setState(() {
        _terbuka
          ..clear()
          ..add(no);
      });

  @override Widget build(BuildContext context) {
    final db = ref.watch(localDatabaseProvider);
    final fmt = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 2);
    final hariIni = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day); // jatuh tempo hari ini belum dianggap lewat
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('SHORTCUT BOS - REALTIME', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)), backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: ListView(padding: const EdgeInsets.all(10), children: [
        _header(1, 'SHORTCUT 1', 'INPUT INVOICE', Colors.indigo, Icons.receipt_long_rounded),
        _isi(1, _cardAB(context, color: Colors.indigo,
          aTitle: 'Input Invoice Pembelian / Kulak', aDesc: 'Banyak item + harga kulak + stok realtime + supplier + kategori Cash/Tempo', aIcon: Icons.shopping_cart_rounded, onATap: () => _push(context, const FormSatuPintuPage(modeAwal: 2)),
          bTitle: 'Input Invoice Penjualan', bDesc: 'Banyak item + harga TB Level + stok realtime + customer + kategori Cash/Tempo', bIcon: Icons.point_of_sale_rounded, onBTap: () => _push(context, const FormSatuPintuPage(modeAwal: 1)),
          dataWidget: StreamBuilder<List<ProductData>>(stream: db.productDao.watchActiveProducts(), builder: (_, s){ final prods=s.data??[]; final nipis=prods.where((e)=> e.stock<=e.minStock).length; return Row(children: [Expanded(child: _miniStat('${prods.length} barang', 'Total Barang', Colors.green)), const SizedBox(width: 6), Expanded(child: _miniStat('$nipis barang', 'Stok Nipis', Colors.red))]); }),
        )),
        _header(2, 'SHORTCUT 2', 'INPUT PEMBAYARAN', Colors.green, Icons.payments_rounded),
        _isi(2, _cardAB(context, color: Colors.green,
          aTitle: 'Input Pembayaran Hutang Supplier', aDesc: 'Bayar hutang kulak sampai lunas + log', aIcon: Icons.request_quote_rounded, onATap: () => _push(context, const PayablesListPage()),
          bTitle: 'Input Pembayaran Piutang Customer', bDesc: 'Terima bayaran piutang sampai lunas + log', bIcon: Icons.payments_rounded, onBTap: () => _push(context, const ReceivablesListPage()),
          dataWidget: Row(children: [
            Expanded(child: StreamBuilder<List<PayableData>>(stream: db.payablesDao.watchActivePayables(), builder: (_, s){ final data=s.data??[]; return _miniStat(fmt.format(data.fold<double>(0,(p,e)=>p+e.remainingAmount)), 'Sisa Hutang (${data.length})', Colors.red); })),
            const SizedBox(width: 6),
            Expanded(child: StreamBuilder<List<ReceivableData>>(stream: (db.select(db.receivables)..where((t)=> t.remainingAmount.isBiggerThanValue(0))).watch(), builder: (_, s){ final data=s.data??[]; return _miniStat(fmt.format(data.fold<double>(0,(p,e)=>p+e.remainingAmount)), 'Sisa Piutang (${data.length})', Colors.orange); })),
          ]),
        )),
        _header(3, 'SHORTCUT 3', 'MUTASI STOK', Colors.blue, Icons.swap_horiz_rounded),
        _isi(3, _cardAB(context, color: Colors.blue,
          aTitle: 'Input Mutasi Stok', aDesc: 'Barang masuk / keluar tercatat di kartu stok', aIcon: Icons.swap_horiz_rounded, onATap: () => _push(context, const FormSatuPintuPage(modeAwal: 3)),
          bTitle: 'Kartu Stok & Buku Besar', bDesc: 'Riwayat mutasi per barang, stok sebelum/sesudah', bIcon: Icons.history_edu_rounded, onBTap: () => _push(context, const MutasiStokPage()),
          dataWidget: StreamBuilder<List<StockMutationData>>(stream: (db.select(db.stockMutations)..orderBy([(t)=> OrderingTerm(expression: t.date, mode: OrderingMode.desc)])..limit(3)).watch(), builder: (_, s){ final mut=s.data??[]; if(mut.isEmpty) return const Text('Belum ada mutasi', style: TextStyle(fontSize: 9)); return Column(children: mut.map((m)=> Row(children: [Icon(m.quantity>0?Icons.arrow_downward:Icons.arrow_upward, size: 10, color: m.quantity>0?Colors.green:Colors.red), const SizedBox(width: 4), Expanded(child: Text('${m.type} ${m.quantity} • stok ${m.stockBefore} -> ${m.stockAfter}${m.referenceNo!=null ? ' • ${m.referenceNo}' : ''}', style: const TextStyle(fontSize: 9), maxLines: 1, overflow: TextOverflow.ellipsis))])).toList()); }),
        )),
        _header(4, 'SHORTCUT 4', 'STOK OPNAME', Colors.orange, Icons.rule_rounded),
        _isi(4, _cardAB(context, color: Colors.orange,
          aTitle: 'Opname Fisik vs Program', aDesc: 'Sesi hitung lengkap realtime, selisih tercatat sebagai mutasi opname', aIcon: Icons.rule_rounded, onATap: () => _push(context, const OpnameLengkapPage()),
          bTitle: 'Cek Barang Nipis / Habis', bDesc: 'Master barang + stok + min stock', bIcon: Icons.inventory_2_rounded, onBTap: () => _push(context, const MasterBarangPage()),
          dataWidget: StreamBuilder<List<ProductData>>(stream: db.productDao.watchActiveProducts(), builder: (_, s){ final prods=s.data??[]; final nipis=prods.where((e)=> e.stock>0 && e.stock<=e.minStock).length; final habis=prods.where((e)=> e.stock<=0).length; return Row(children: [Expanded(child: _miniStat('$nipis barang', 'Nipis', Colors.orange)), const SizedBox(width: 6), Expanded(child: _miniStat('$habis barang', 'Habis', Colors.red))]); }),
        )),
        _header(5, 'SHORTCUT 5', 'JATUH TEMPO', Colors.red, Icons.event_busy_rounded),
        _isi(5, _cardAB(context, color: Colors.red,
          aTitle: 'Piutang Customer Jatuh Tempo', aDesc: 'Aging 30/45/60/90/>90 hari, tagih yang merah dulu', aIcon: Icons.credit_score_rounded, onATap: () => _push(context, const ReceivablesDashboardPage()),
          bTitle: 'Hutang Supplier Jatuh Tempo', bDesc: 'Aging 30/45/60/90/>90 hari, jangan sampai telat bayar', bIcon: Icons.request_quote_rounded, onBTap: () => _push(context, const PayablesDashboardPage()),
          dataWidget: Row(children: [
            Expanded(child: StreamBuilder<List<ReceivableData>>(stream: (db.select(db.receivables)..where((t)=> t.remainingAmount.isBiggerThanValue(0))).watch(), builder: (_, s){ final data=(s.data??[]).where((e)=> e.dueDate!=null && e.dueDate!.isBefore(hariIni)).toList(); return _miniStat(fmt.format(data.fold<double>(0,(p,e)=>p+e.remainingAmount)), 'Piutang Lewat JT (${data.length})', Colors.red); })),
            const SizedBox(width: 6),
            Expanded(child: StreamBuilder<List<PayableData>>(stream: db.payablesDao.watchActivePayables(), builder: (_, s){ final data=(s.data??[]).where((e)=> e.dueDate!=null && e.dueDate!.isBefore(hariIni)).toList(); return _miniStat(fmt.format(data.fold<double>(0,(p,e)=>p+e.remainingAmount)), 'Hutang Lewat JT (${data.length})', Colors.deepOrange); })),
          ]),
        )),
        _header(6, 'SHORTCUT 6', 'MASTER BARANG', Colors.teal, Icons.inventory_2_rounded),
        _isi(6, _cardAB(context, color: Colors.teal,
          aTitle: 'Barang Baru', aDesc: 'Nama, HPP, harga TB Level 3/2/1/Top Level, stok awal', aIcon: Icons.add_box_rounded, onATap: () => _push(context, const FormSatuPintuPage(modeAwal: 0)),
          bTitle: 'Katalog & Harga Barang', bDesc: '24 kategori, edit harga jual tier', bIcon: Icons.handyman_rounded, onBTap: () => _push(context, const ProductPage()),
          dataWidget: StreamBuilder<List<ProductData>>(stream: db.productDao.watchActiveProducts(), builder: (_, s){ final prods=s.data??[]; final nilai=prods.fold<double>(0,(a,e)=>a+e.stock*e.buyPrice); return Row(children: [Expanded(child: _miniStat('${prods.length} barang', 'Total Barang', Colors.teal)), const SizedBox(width: 6), Expanded(child: _miniStat(fmt.format(nilai), 'Nilai Stok (HPP)', Colors.green))]); }),
        )),
        _header(7, 'SHORTCUT 7', 'CUSTOMER & SUPPLIER', Colors.purple, Icons.people_alt_rounded),
        _isi(7, _cardAB(context, color: Colors.purple,
          aTitle: 'Customer Baru + Kategori Bayar', aDesc: 'Tier harga + Cash/Tempo 30/45/60/90/>90', aIcon: Icons.person_add_rounded, onATap: () => _push(context, const FormSatuPintuPage(modeAwal: 1, customerBaruAwal: true)),
          bTitle: 'Supplier Baru + Kategori Bayar', bDesc: 'Cash/Tempo 30/45/60/90/>90 tersimpan di master', bIcon: Icons.storefront_rounded, onBTap: () => _push(context, const FormSatuPintuPage(modeAwal: 2, supplierBaruAwal: true)),
          dataWidget: Row(children: [
            Expanded(child: StreamBuilder<List<CustomerData>>(stream: (db.select(db.customers)..where((c)=> c.status.equals('aktif'))).watch(), builder: (_, s)=> _miniStat('${s.data?.length??0} Cust', 'Customer Aktif', Colors.purple))),
            const SizedBox(width: 6),
            Expanded(child: StreamBuilder<List<SupplierData>>(stream: db.supplierDao.watchAll(), builder: (_, s)=> _miniStat('${s.data?.length??0} Supp', 'Supplier', Colors.deepPurple))),
          ]),
        )),
        _header(8, 'SHORTCUT 8', 'LAPORAN & TUTUP BUKU', Colors.brown, Icons.analytics_rounded),
        _isi(8, _cardAB(context, color: Colors.brown,
          aTitle: 'Cermin Laba', aDesc: 'Hari Ini Live + Rekap Periode', aIcon: Icons.analytics_rounded, onATap: () => _push(context, const CerminLabaPage()),
          bTitle: 'Tutup Buku Final', bDesc: 'History + kunci periode', bIcon: Icons.lock_rounded, onBTap: () => _push(context, const CerminLabaPage(initialTab: 2)),
          dataWidget: StreamBuilder(stream: db.dashboardDao.watchFinanceSummary(), builder: (_, s){ final d=s.data; if(d==null) return const Text('Memuat...', style: TextStyle(fontSize: 9)); return Row(children: [Expanded(child: _miniStat(fmt.format(d.omsetHariIni), 'Omset Hari Ini', Colors.blue)), const SizedBox(width: 6), Expanded(child: _miniStat(fmt.format(d.labaKotorHariIni), 'Laba Kotor Hari Ini', d.labaKotorHariIni>=0?Colors.green:Colors.red))]); }),
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.account_balance_rounded, color: Colors.brown),
          title: const Text('Akuntansi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
          subtitle: const Text('Jurnal, neraca, peringatan', style: TextStyle(fontSize: 10)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _push(context, const AkuntansiPage()),
        )),
        const SizedBox(height: 80),
      ]),
    );
  }

  void _push(BuildContext context, Widget page){
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Widget _header(int no, String judul, String title, Color c, IconData icon) {
    final terbuka = _terbuka.contains(no);
    return InkWell(
      onTap: () => _toggle(no),
      borderRadius: BorderRadius.circular(12),
      child: Container(margin: const EdgeInsets.only(top: 14, bottom: 6), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(12)), child: Row(children: [
        Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: c, size: 18)),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judul, style: const TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.bold)),
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
        ])),
        Icon(terbuka ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Colors.white, size: 22),
      ])),
    );
  }

  /// Isi shortcut: maximize/minimize dengan animasi.
  Widget _isi(int no, Widget child) {
    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: _terbuka.contains(no) ? child : const SizedBox(width: double.infinity, height: 0),
    );
  }
  Widget _cardAB(BuildContext context, {required Color color, required String aTitle, required String aDesc, required IconData aIcon, required VoidCallback onATap, required String bTitle, required String bDesc, required IconData bIcon, required VoidCallback onBTap, required Widget dataWidget}) {
    return Card(margin: const EdgeInsets.only(bottom: 12), elevation: 2, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), child: Column(children: [
      InkWell(onTap: onATap, borderRadius: const BorderRadius.vertical(top: Radius.circular(16)), child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(10)), child: Icon(aIcon, color: color, size: 20)), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(aTitle, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(aDesc, style: const TextStyle(fontSize: 10, color: Colors.grey)), Container(margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)), child: const Text('BANYAK ITEM + HARGA + STOCK REALTIME', style: TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.bold)))]))]))),
      Divider(height: 1, color: color.withOpacity(0.2)),
      Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Row(children: [Expanded(child: Divider(color: color.withOpacity(0.3))), Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('===', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 10))), Expanded(child: Divider(color: color.withOpacity(0.3)))])),
      InkWell(onTap: onBTap, child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(10)), child: Icon(bIcon, color: color, size: 20)), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(bTitle, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)), Text(bDesc, style: const TextStyle(fontSize: 10, color: Colors.grey))]))]))),
      Divider(height: 1, color: color.withOpacity(0.2)),
      Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: color.withOpacity(0.06), borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(Icons.bolt, size: 12, color: color), const SizedBox(width: 4), Text('DATA A/B REAL TIME', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color))]), const SizedBox(height: 6), dataWidget])),
    ]));
  }
  Widget _miniStat(String v, String l, Color c) => Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: c.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: c.withOpacity(0.2))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(v, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: c), maxLines: 1, overflow: TextOverflow.ellipsis), Text(l, style: const TextStyle(fontSize: 8, color: Colors.grey))]));
}
