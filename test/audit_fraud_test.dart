import 'dart:ffi';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';

void main() {
  if (Platform.isLinux) {
    try {
      DynamicLibrary.open('libsqlite3.so');
    } catch (_) {
      test('audit fraud (dilewati: libsqlite3 host tidak ada)', () {},
          skip: true);
      return;
    }
  }
  late LocalDatabase db;
  setUp(() => db = LocalDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('fraud hidup, Aman clear, Peringatan jadi log fraud', () async {
    await db.auditLogDao.catat(
        userId: 'sales-1',
        userRole: 'salesman',
        aksi: 'AJUKAN_CUSTOMER',
        judul: 'Salesman ajukan customer',
        fraud: true);
    var aktif = await db.auditLogDao.watchActiveFraudAlerts().first;
    expect(aktif.length, 1);

    await db.auditLogDao.putuskanAman(aktif.first, 'owner-01');
    aktif = await db.auditLogDao.watchActiveFraudAlerts().first;
    expect(aktif, isEmpty);

    await db.auditLogDao.catat(
        userId: 'owner-01',
        aksi: 'RETUR',
        judul: 'Retur toko',
        fraud: true,
        nilai: 50000);
    aktif = await db.auditLogDao.watchActiveFraudAlerts().first;
    await db.auditLogDao.putuskanPeringatan(aktif.first, 'owner-01');
    aktif = await db.auditLogDao.watchActiveFraudAlerts().first;
    expect(aktif.length, 1);
    expect(aktif.first.resolvedBy, startsWith('PERINGATAN'));

    final log = await db.auditLogDao.watchRecentAuditLogs().first;
    expect(log.map((e) => e.actionType),
        containsAll(['FRAUD_AMAN', 'FRAUD_PERINGATAN', 'RETUR']));
  });
}
