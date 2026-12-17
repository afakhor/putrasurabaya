import 'package:flutter/material.dart';
import 'payables_list_page.dart';

// [SATU-HALAMAN] Dashboard dan daftar hutang sudah digabung di
// PayablesListPage. Kelas ini dipertahankan agar tautan lama tetap jalan.
class PayablesDashboardPage extends StatelessWidget {
  const PayablesDashboardPage({super.key});
  @override
  Widget build(BuildContext context) => const PayablesListPage();
}
