import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/local_database.dart';
import '../../../core/utils/config.dart';
import '../../../core/utils/format_rupiah.dart';
import 'pembagian_customer_page.dart';

class ManagePermissionPage extends ConsumerStatefulWidget {
  final UserData user;
  const ManagePermissionPage({super.key, required this.user});

  @override
  ConsumerState<ManagePermissionPage> createState() =>
      _ManagePermissionPageState();
}

class _ManagePermissionPageState extends ConsumerState<ManagePermissionPage> {
  late bool canCustomer;
  late bool canCollect;
  late bool canReturn;
  late final TextEditingController _targetCtrl;

  @override
  void initState() {
    super.initState();
    canCustomer = widget.user.canCreateCustomer;
    canCollect = widget.user.canCollectPayment;
    canReturn = widget.user.canProcessReturn;
    _targetCtrl = TextEditingController(
        text: teksRupiahInput(widget.user.targetOmsetBulan));
  }

  @override
  void dispose() {
    _targetCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text(
          'Hak Salesman: ${widget.user.name}',
          style: const TextStyle(fontFamily: 'Poppins'),
        ),
        backgroundColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GlassCard(
            child: Column(
              children: [
                _check(
                  'Boleh Ajukan Customer',
                  canCustomer,
                  (v) => setState(() => canCustomer = v),
                ),
                _check(
                  'Boleh Terima Bayaran Piutang',
                  canCollect,
                  (v) => setState(() => canCollect = v),
                ),
                _check(
                  'Boleh Ajukan Retur',
                  canReturn,
                  (v) => setState(() => canReturn = v),
                ),
                const Divider(),
                // [DASHBOARD-SALESMAN] Target omset sebulan dari Owner.
                TextField(
                  controller: _targetCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [RupiahInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Target Omset Sebulan (Rp)',
                    prefixText: 'Rp ',
                  ),
                ),
                const Divider(),
                const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.lock_rounded),
                  title: Text(
                    'Diskon: Ajukan Owner',
                    style: TextStyle(fontSize: 13, fontFamily: 'Poppins'),
                  ),
                ),
                const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.lock_rounded),
                  title: Text(
                    'Void, ubah harga, stok: Owner',
                    style: TextStyle(fontSize: 13, fontFamily: 'Poppins'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.people_alt_rounded),
              label: const Text('Customer Sales'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      PembagianCustomerPage(awalSalesId: widget.user.id),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () async {
                final db = ref.read(localDatabaseProvider);
                await db.userDao.updateTargetOmsetBulan(
                    widget.user.id, parseRupiah(_targetCtrl.text));
                await db.userDao.updateUserPermissions(
                  userId: widget.user.id,
                  canOverridePrice: false,
                  canGiveDiscount: false,
                  canCreateCustomer: canCustomer,
                  canCollectPayment: canCollect,
                  canProcessReturn: canReturn,
                  canVoidTransaction: false,
                  canManageStock: false,
                  maxDiscountPercent: 0,
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Hak Salesman disimpan!')),
                  );
                  Navigator.pop(context);
                }
              },
              child: const Text(
                'SIMPAN PERUBAHAN',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _check(String title, bool value, Function(bool) onChanged) {
    return CheckboxListTile(
      title: Text(
        title,
        style: const TextStyle(fontSize: 13, fontFamily: 'Poppins'),
      ),
      value: value,
      activeColor: Colors.black,
      onChanged: (x) => onChanged(x ?? false),
      contentPadding: EdgeInsets.zero,
      dense: true,
    );
  }
}
