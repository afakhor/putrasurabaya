import 'dart:convert';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_database.dart';
import '../../../core/utils/config.dart' as app_config;
import 'cctv_analytics_page.dart';

final fraudProvider = StreamProvider((ref) => ref.watch(localDatabaseProvider).auditLogDao.watchActiveFraudAlerts());
final auditProvider = StreamProvider((ref) => ref.watch(localDatabaseProvider).auditLogDao.watchRecentAuditLogs(limit: 100));

class AuditFraudPage extends ConsumerWidget {
  const AuditFraudPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(localDatabaseProvider);
    final awalHari = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DefaultTabController(
        length: 3,
        child: Column(children: [
          // Ringkasan audit realtime dari semua inputan Master & Shortcut:
          // fraud aktif, faktur hari ini, void hari ini, mutasi hari ini.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(children: [
              Expanded(child: StreamBuilder<List<FraudAlertData>>(
                stream: db.auditLogDao.watchActiveFraudAlerts(),
                builder: (_, s) => _statAudit(Icons.warning_amber_rounded, Colors.red, '${s.data?.length ?? 0}', 'Fraud Aktif'),
              )),
              const SizedBox(width: 8),
              Expanded(child: StreamBuilder<List<TransactionData>>(
                stream: (db.select(db.transactions)..where((t) => t.date.isBiggerOrEqualValue(awalHari))).watch(),
                builder: (_, s) {
                  final list = s.data ?? [];
                  final voidCount = list.where((e) => ['void','cancelled','batal'].contains(e.status.toLowerCase())).length;
                  return _statAudit(Icons.receipt_long_rounded, Colors.blue, '${list.length}', 'Faktur Hari Ini • $voidCount Void');
                },
              )),
              const SizedBox(width: 8),
              Expanded(child: StreamBuilder<List<StockMutationData>>(
                stream: (db.select(db.stockMutations)..where((t) => t.date.isBiggerOrEqualValue(awalHari))).watch(),
                builder: (_, s) => _statAudit(Icons.swap_horiz_rounded, Colors.teal, '${s.data?.length ?? 0}', 'Mutasi Hari Ini'),
              )),
            ]),
          ),
          Container(
            margin: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: const TabBar(
              labelColor: Colors.black,
              labelStyle: TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.bold, fontSize: 11),
              tabs: [
                Tab(icon: Icon(Icons.warning_amber_rounded, size: 18), text: 'FRAUD'),
                Tab(icon: Icon(Icons.remove_red_eye_rounded, size: 18), text: 'MATA ELANG'),
                Tab(icon: Icon(Icons.fact_check_rounded, size: 18), text: 'LOG AUDIT'),
              ],
            ),
          ),
          const Expanded(
            child: TabBarView(children: [
              FraudListView(),
              CctvAnalyticsPage(),
              AuditListView(),
            ]),
          ),
        ]),
      ),
    );
  }
  Widget _statAudit(IconData icon, Color color, String nilai, String label) {
    return app_config.GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 17),
        const SizedBox(height: 5),
        Text(nilai, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: color, fontFamily: 'Poppins')),
        Text(label, style: const TextStyle(fontSize: 8, color: Colors.grey, fontFamily: 'Poppins'), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

class FraudListView extends ConsumerWidget {
  const FraudListView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frauds = ref.watch(fraudProvider);
    return frauds.when(
      data: (list) {
        if (list.isEmpty) return Center(child: app_config.GlassCard(child: Row(mainAxisSize: MainAxisSize.min, children: const [Icon(Icons.verified_user, color: Colors.green), SizedBox(width:8), Text('Aman - Tidak ada fraud')])));
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(12,0,12,100),
          itemCount: list.length,
          itemBuilder: (c,i){
            final f = list[i];
            return Padding(
              padding: const EdgeInsets.only(bottom:8),
              child: app_config.GlassCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    CircleAvatar(backgroundColor: (f.severity)=='merah'? Colors.red : Colors.orange, radius: 14, child: const Icon(Icons.warning, size:14, color: Colors.white)),
                    const SizedBox(width:8),
                    Expanded(child: Text(f.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize:12))),
                    Chip(label: Text((f.resolvedBy ?? '').startsWith('PERINGATAN') ? 'LOG FRAUD' : 'AKTIF', style: const TextStyle(fontSize:9, fontWeight: FontWeight.bold))),
                  ]),
                  const SizedBox(height:4),
                  Text(f.detailAnalysis??'', style: const TextStyle(fontSize:11)),
                  Text('User: ${f.userId}', style: const TextStyle(fontSize:9, color: Colors.grey)),
                  if (!(f.resolvedBy ?? '').startsWith('PERINGATAN')) Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    IconButton(tooltip: 'Aman', icon: const Icon(Icons.verified_user_rounded, color: Colors.green), onPressed: () async { await ref.read(localDatabaseProvider).auditLogDao.putuskanAman(f, 'owner-01'); }),
                    IconButton(tooltip: 'Peringatan', icon: const Icon(Icons.warning_amber_rounded, color: Colors.red), onPressed: () async { await ref.read(localDatabaseProvider).auditLogDao.putuskanPeringatan(f, 'owner-01'); }),
                  ]),
                ]),
              ),
            );
          },
        );
      },
      loading: ()=> const Center(child: CircularProgressIndicator()),
      error: (e,s)=> Center(child: Text(e.toString())),
    );
  }
}

class AuditListView extends ConsumerWidget {
  const AuditListView({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audits = ref.watch(auditProvider);
    return audits.when(
      data: (list) => ListView.builder(padding: const EdgeInsets.fromLTRB(12,0,12,100), itemCount: list.length, itemBuilder: (c,i){
        final a = list[i];
        String oldV = a.oldValue?? '-'; String newV = a.newValue?? '-';
        try { oldV = jsonDecode(oldV).toString(); } catch(_){}
        try { newV = jsonDecode(newV).toString(); } catch(_){}
        return Padding(padding: const EdgeInsets.only(bottom:8), child: app_config.GlassCard(padding: const EdgeInsets.all(10), child: ExpansionTile(
          title: Text('${a.actionType} - ${a.userRole}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize:12)),
          subtitle: Text(a.description??'', style: const TextStyle(fontSize:11)),
          children: [
            Container(padding: const EdgeInsets.all(8), color: Colors.red[50], child: Text('OLD: $oldV', style: const TextStyle(fontSize:10, color: Colors.red))),
            Container(padding: const EdgeInsets.all(8), color: Colors.green[50], child: Text('NEW: $newV', style: const TextStyle(fontSize:10, color: Colors.green))),
          ],
        )));
      }),
      loading: ()=> const Center(child: CircularProgressIndicator()),
      error: (e,s)=> Center(child: Text(e.toString())),
    );
  }
}