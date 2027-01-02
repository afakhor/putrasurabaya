// lib/features/auth/auth_provider.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'auth_repository.dart';
import 'salesman_policy.dart';

/// Hanya Owner dan Salesman. Role lama Admin/Kasir tidak mempunyai ruang.
enum AppRole { superuser, salesman, invalid }

extension UserRoleExt on UserData {
  AppRole get appRole {
    if (SalesmanPolicy.isOwnerRole(role)) return AppRole.superuser;
    if (SalesmanPolicy.isSalesmanRole(role)) return AppRole.salesman;
    return AppRole.invalid;
  }

  bool get isSuperuser => appRole == AppRole.superuser;
  bool get isSalesman => appRole == AppRole.salesman;
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final dao = ref.watch(localDatabaseProvider).userDao;
  return AuthRepository(dao);
});

final currentUserProvider = StateProvider<UserData?>((ref) => null);

final hasPermissionProvider = Provider.family<bool, String>((ref, permission) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return false;
  return SalesmanPolicy.can(user, permission);
});

final authSessionProvider = FutureProvider<UserData?>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  final savedId = prefs.getString('current_user_id');
  if (savedId == null) return null;

  final dao = ref.read(localDatabaseProvider).userDao;
  final user = await dao.getUserById(savedId);
  if (user != null &&
      user.status == 'aktif' &&
      SalesmanPolicy.isSupportedRole(user.role)) {
    ref.read(currentUserProvider.notifier).state = user;
    return user;
  }
  await prefs.remove('current_user_id');
  return null;
});

final authNotifierProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<UserData?>>((ref) {
  return AuthNotifier(ref);
});

class AuthNotifier extends StateNotifier<AsyncValue<UserData?>> {
  final Ref ref;
  AuthNotifier(this.ref) : super(const AsyncValue.data(null));

  Future<void> _saveSession(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('current_user_id', userId);
  }

  Future<void> _finishLogin(UserData? user, String error) async {
    if (user == null) throw Exception(error);
    await _saveSession(user.id);
    // [LOG-AKTIVITAS] Login masuk LOG AUDIT owner-only.
    try {
      await ref.read(localDatabaseProvider).auditLogDao.catat(
            userId: user.id,
            userRole: user.isSalesman ? 'salesman' : 'owner',
            aksi: 'LOGIN',
            judul: '${user.isSalesman ? 'Salesman' : 'Owner'} login ${user.name}',
            deskripsi: 'Login ${DateTime.now()}',
          );
    } catch (_) {}
    ref.read(currentUserProvider.notifier).state = user;
    state = AsyncValue.data(user);
  }

  Future<void> loginByPassword(String username, String password) async {
    state = const AsyncValue.loading();
    try {
      final user =
          await ref.read(authRepositoryProvider).loginByPassword(
                username,
                password,
              );
      await _finishLogin(user, 'Username / Password Owner salah');
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> loginSalesman(String name, String passkey) async {
    state = const AsyncValue.loading();
    try {
      final user =
          await ref.read(authRepositoryProvider).loginSalesman(name, passkey);
      await _finishLogin(user, 'Nama / Passkey Salesman salah');
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> loginByApiKey(String apiKey) async {
    state = const AsyncValue.loading();
    try {
      final user =
          await ref.read(authRepositoryProvider).loginByApiKey(apiKey);
      await _finishLogin(user, 'Passkey Salesman tidak valid');
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> logout() async {
    // [LOG-AKTIVITAS] Logout masuk LOG AUDIT owner-only.
    final keluar = ref.read(currentUserProvider);
    if (keluar != null) {
      try {
        await ref.read(localDatabaseProvider).auditLogDao.catat(
              userId: keluar.id,
              userRole: keluar.isSalesman ? 'salesman' : 'owner',
              aksi: 'LOGOUT',
              judul:
                  '${keluar.isSalesman ? 'Salesman' : 'Owner'} logout ${keluar.name}',
              deskripsi: 'Logout ${DateTime.now()}',
            );
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('current_user_id');
    ref.read(currentUserProvider.notifier).state = null;
    state = const AsyncValue.data(null);
  }
}
