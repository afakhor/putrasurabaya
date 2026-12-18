import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'auth_provider.dart';
import 'role_router.dart';

/// Login hanya Owner dan Salesman. Tidak ada Admin.
class LoginMainPage extends ConsumerStatefulWidget {
  const LoginMainPage({super.key});

  @override
  ConsumerState<LoginMainPage> createState() => _LoginMainPageState();
}

class _LoginMainPageState extends ConsumerState<LoginMainPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _obscureOwner = true;

  final _salesNameCtrl = TextEditingController();
  final _passkeyCtrl = TextEditingController();
  bool _obscurePasskey = true;
  bool _isScanMode = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _salesNameCtrl.dispose();
    _passkeyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue>(authNotifierProvider, (prev, next) {
      next.when(
        data: (user) {
          if (user != null) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (_) => getHomeByRole(user)),
            );
          }
        },
        error: (err, st) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(err.toString()),
              backgroundColor: Colors.red,
            ),
          );
        },
        loading: () {},
      );
    });

    final isLoading = ref.watch(authNotifierProvider) is AsyncLoading;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 30),
            const Icon(Icons.store_rounded, size: 60, color: Colors.blue),
            const SizedBox(height: 10),
            const Text(
              'PUTRA SURABAYA',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            TabBar(
              controller: _tabController,
              tabs: const [
                Tab(
                  text: 'Owner',
                  icon: Icon(Icons.admin_panel_settings_rounded),
                ),
                Tab(text: 'Salesman', icon: Icon(Icons.person_rounded)),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildOwnerTab(isLoading),
                  _buildSalesmanTab(isLoading),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOwnerTab(bool isLoading) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          TextField(
            controller: _userCtrl,
            decoration: const InputDecoration(
              labelText: 'Username Owner',
              prefixIcon: Icon(Icons.person_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passCtrl,
            obscureText: _obscureOwner,
            decoration: InputDecoration(
              labelText: 'Password Owner',
              prefixIcon: const Icon(Icons.lock_rounded),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureOwner
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
                onPressed: () =>
                    setState(() => _obscureOwner = !_obscureOwner),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: isLoading
                  ? null
                  : () {
                      ref
                          .read(authNotifierProvider.notifier)
                          .loginByPassword(
                            _userCtrl.text.trim(),
                            _passCtrl.text.trim(),
                          );
                    },
              child: isLoading
                  ? const CircularProgressIndicator()
                  : const Text('MASUK SEBAGAI OWNER'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalesmanTab(bool isLoading) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Nama + Passkey'),
                icon: Icon(Icons.keyboard_rounded),
              ),
              ButtonSegment(
                value: true,
                label: Text('Scan QR'),
                icon: Icon(Icons.qr_code_scanner_rounded),
              ),
            ],
            selected: {_isScanMode},
            onSelectionChanged: (v) =>
                setState(() => _isScanMode = v.first),
          ),
          const SizedBox(height: 20),
          if (!_isScanMode) ...[
            TextField(
              controller: _salesNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nama Salesman',
                prefixIcon: Icon(Icons.person_rounded),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passkeyCtrl,
              obscureText: _obscurePasskey,
              decoration: InputDecoration(
                labelText: 'Passkey Salesman',
                prefixIcon: const Icon(Icons.vpn_key_rounded),
                border: const OutlineInputBorder(),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.paste_rounded),
                      onPressed: () async {
                        final data =
                            await Clipboard.getData('text/plain');
                        if (data?.text != null) {
                          _passkeyCtrl.text = data!.text!.trim();
                        }
                      },
                    ),
                    IconButton(
                      icon: Icon(
                        _obscurePasskey
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                      ),
                      onPressed: () => setState(
                        () => _obscurePasskey = !_obscurePasskey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: isLoading
                    ? null
                    : () {
                        ref
                            .read(authNotifierProvider.notifier)
                            .loginSalesman(
                              _salesNameCtrl.text.trim(),
                              _passkeyCtrl.text.trim(),
                            );
                      },
                child: isLoading
                    ? const CircularProgressIndicator()
                    : const Text('MASUK SEBAGAI SALESMAN'),
              ),
            ),
          ] else ...[
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: MobileScanner(
                  onDetect: (capture) {
                    final code = capture.barcodes.first.rawValue;
                    if (code != null && code.isNotEmpty) {
                      HapticFeedback.mediumImpact();
                      setState(() => _isScanMode = false);
                      _passkeyCtrl.text = code.trim();
                      ref
                          .read(authNotifierProvider.notifier)
                          .loginByApiKey(code.trim());
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text('Arahkan kamera ke QR Passkey Salesman dari Owner'),
          ],
        ],
      ),
    );
  }
}
