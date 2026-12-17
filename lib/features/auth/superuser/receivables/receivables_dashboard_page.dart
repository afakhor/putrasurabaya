import 'package:flutter/material.dart';
import 'receivables_list_page.dart';

// [SATU-HALAMAN] Dashboard dan daftar piutang sudah digabung di
// ReceivablesListPage. Kelas ini dipertahankan agar tautan lama tetap jalan.
class ReceivablesDashboardPage extends StatelessWidget {
  const ReceivablesDashboardPage({super.key});
  @override
  Widget build(BuildContext context) => const ReceivablesListPage();
}
