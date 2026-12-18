import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/features/auth/salesman_policy.dart';

UserData user(String role) {
  final now = DateTime(2026, 12, 18);
  return UserData(
    id: 'USR-1',
    name: 'bas',
    role: role,
    status: 'aktif',
    // Sengaja true: izin lama tidak boleh membuka hak berbahaya Salesman.
    canOverridePrice: true,
    canGiveDiscount: true,
    maxDiscountPercent: 50,
    canCreateCustomer: true,
    canCollectPayment: true,
    canProcessReturn: true,
    canVoidTransaction: true,
    canManageStock: true,
    canDeleteTransaction: true,
    canEditHpp: true,
    canViewProfit: true,
    canViewDashboardBos: true,
    targetOmsetBulan: 0,
    isSynced: false,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('Ruang Salesman', () {
    test('hanya Owner dan Salesman yang didukung', () {
      expect(SalesmanPolicy.isSupportedRole('owner'), isTrue);
      expect(SalesmanPolicy.isSupportedRole('superuser'), isTrue);
      expect(SalesmanPolicy.isSupportedRole('salesman'), isTrue);
      expect(SalesmanPolicy.isSupportedRole('admin'), isFalse);
      expect(SalesmanPolicy.isSupportedRole('kasir'), isFalse);
    });

    test('Salesman hanya boleh ajukan customer/retur dan terima bayaran', () {
      final salesman = user('salesman');
      expect(SalesmanPolicy.can(salesman, 'canCreateCustomer'), isTrue);
      expect(SalesmanPolicy.can(salesman, 'canCollectPayment'), isTrue);
      expect(SalesmanPolicy.can(salesman, 'canProcessReturn'), isTrue);

      expect(SalesmanPolicy.can(salesman, 'canOverridePrice'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canGiveDiscount'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canVoidTransaction'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canManageStock'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canDeleteTransaction'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canEditHpp'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canViewProfit'), isFalse);
      expect(SalesmanPolicy.can(salesman, 'canViewDashboardBos'), isFalse);
    });

    test('hak, kewajiban, dan otoritas Owner lengkap', () {
      expect(SalesmanPolicy.hak, isNotEmpty);
      expect(SalesmanPolicy.kewajiban, isNotEmpty);
      expect(SalesmanPolicy.otoritasOwner, isNotEmpty);
    });
  });
}
