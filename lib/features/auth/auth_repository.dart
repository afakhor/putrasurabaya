import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/database/daos/user_dao.dart';
import 'package:ud_putra_kasir/features/auth/salesman_policy.dart';

class AuthRepository {
  final UserDao userDao;
  AuthRepository(this.userDao);

  /// Pintu Owner saja. Tidak ada Admin.
  Future<UserData?> loginByPassword(String username, String password) async {
    final user = await userDao.validateUserPassword(username, password);
    if (user == null) return null;
    if (!SalesmanPolicy.isOwnerRole(user.role)) {
      throw Exception('Akun ini bukan Owner');
    }
    return user;
  }

  /// Pintu Salesman: nama Salesman + passkey miliknya.
  Future<UserData?> loginSalesman(String name, String passkey) {
    return userDao.validateSalesman(name.trim(), passkey.trim());
  }

  /// QR dari Owner berisi passkey Salesman.
  Future<UserData?> loginByApiKey(String apiKey) {
    return userDao.validateApiKey(apiKey.trim());
  }
}
