import 'package:flutter/material.dart';
import 'dart:math';
import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'core/security/paten_guard.dart';
import 'core/utils/config.dart';
import 'features/auth/login_main_page.dart';
import 'features/auth/auth_provider.dart';
import 'features/auth/rooms/superuser_shell.dart';
import 'features/auth/rooms/admin_shell.dart';
import 'features/auth/rooms/salesman_shell.dart';

// [PatenGate] Saklar pengaman trial offline. Tetap false sampai Wingchun
// siap menjual versi trial; ubah di sini saja, semua cek mengikuti.
const bool PATEN_AKTIF = false;
const int BATAS_JAM_TRIAL = 48;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PatenGuard.atur(aktif: PATEN_AKTIF, batasJam: BATAS_JAM_TRIAL);
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runZonedGuarded(() {
    final randomTheme = AppThemes.allThemes[Random().nextInt(AppThemes.allThemes.length)];
    runApp(ProviderScope(observers: [SecurityObserver()], child: MyApp(initialTheme: randomTheme)));
  }, (e,s) => debugPrint('ERR: $e'));
}

class SecurityObserver extends ProviderObserver {
  @override void didUpdateProvider(ProviderBase provider, Object? previousValue, Object? newValue, ProviderContainer container) {
    if(provider.name?.contains('currentUser') == true && newValue==null && previousValue!=null){
      debugPrint('SECURITY: Logout ${DateTime.now()}');
    }
  }
}

class MyApp extends StatelessWidget {
  final AppTheme initialTheme;
  const MyApp({super.key, required this.initialTheme});
  @override Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Putra Surabaya',
      theme: initialTheme.themeData.copyWith(platform: TargetPlatform.android),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.0)),
        child: initialTheme.backgroundBuilder(child: child ?? const SizedBox()),
      ),
      home: const PatenGate(),
    );
  }
}

class PatenGate extends StatefulWidget {
  const PatenGate({super.key});
  @override State<PatenGate> createState() => _PatenGateState();
}

class _PatenGateState extends State<PatenGate> {
  bool loading = true;
  bool isLocked = false;
  String lockReason = "";
  final _secure = const FlutterSecureStorage();

  // [PENGAMAN-OFFLINE] Penanda baru tidak lagi memakai kunci AES yang
  // tertulis utuh. Isinya payload waktu + HMAC native yang kuncinya
  // diturunkan dari tanda tangan aplikasi. Fungsi lama di bawah hanya
  // untuk membaca penanda versi lama sekali, lalu dimigrasi ke format baru.
  String _bukaPotongan(List<int> potongan) =>
      String.fromCharCodes(potongan.map((b) => b ^ 0x5a));

  DateTime? _bacaWarisan(String e) {
    try {
      final key = enc.Key.fromUtf8(_bukaPotongan(
          const [42, 47, 46, 40, 59, 5, 41, 56, 35, 5, 107, 108, 56, 35, 46, 63]));
      final iv = enc.IV.fromUtf8(_bukaPotongan(
          const [49, 59, 41, 51, 40, 5, 42, 47, 46, 40, 59, 5, 107, 108, 56, 46]));
      final ori = enc.Encrypter(enc.AES(key)).decrypt64(e, iv: iv);
      return DateTime.tryParse(ori);
    } catch (_) {
      return null;
    }
  }

  Future<({int awal, int terbesar})?> _bacaPenanda(String? token) async {
    if (token == null || token.trim().isEmpty) return null;
    final bersih = token.trim();
    if (bersih.startsWith('v2.')) {
      final bagian = bersih.split('.');
      if (bagian.length != 4) return null;
      final awal = int.tryParse(bagian[1]);
      final terbesar = int.tryParse(bagian[2]);
      if (awal == null || terbesar == null || awal <= 0 || terbesar < awal) {
        return null;
      }
      final sah = await PatenGuard.verifikasi(
          'v2.${bagian[1]}.${bagian[2]}', bagian[3]);
      return sah ? (awal: awal, terbesar: terbesar) : null;
    }
    final warisan = _bacaWarisan(bersih);
    if (warisan == null) return null;
    final awal = warisan.millisecondsSinceEpoch;
    return (awal: awal, terbesar: awal);
  }

  Future<String?> _buatPenanda(int awal, int terbesar) async {
    final payload = 'v2.$awal.$terbesar';
    final mac = await PatenGuard.segel(payload);
    return mac == null ? null : '$payload.$mac';
  }

  // ===== GEMBOK 3: CEK ROOT =====
  Future<bool> _isRooted() async {
    // cek file su yang umum
    final paths = ['/system/bin/su', '/system/xbin/su', '/system/app/Superuser.apk', '/sbin/su'];
    for (final p in paths) { if (await File(p).exists()) return true; }
    // cek buildTags test-keys (ROM custom root)
    try {
      final buildTags = (await File('/system/build.prop').readAsString()).contains('test-keys');
      if(buildTags) return true;
    } catch(_){}
    return false;
  }

  // ===== GEMBOK 4: CEK JAM ASLI DARI INTERNET (ANTI MUNDUR JAM) =====
  Future<DateTime> _getRealTime() async {
    try {
      final res = await http.get(Uri.parse('https://worldtimeapi.org/api/ip')).timeout(Duration(seconds: 3));
      if(res.statusCode==200){
        final data = jsonDecode(res.body);
        return DateTime.parse(data['datetime']);
      }
    } catch(_){}
    // kalau offline, pakai jam HP tapi kasih toleransi
    return DateTime.now();
  }

  // ===== GEMBOK 5: ANTI FRIDA / HOOK =====
  Future<bool> _isHooked() async {
    try {
      // Frida biasanya buka port 27042
      final result = await Socket.connect('127.0.0.1', 27042, timeout: Duration(milliseconds: 300));
      result.destroy();
      return true; // port frida kebuka = lagi di-hook
    } catch(_){ return false; }
  }

  Future<File> _getLockFile() async => File('/storage/emulated/0/Documents/.sys_data_cache_v4');

  Future<void> _cekPaten() async {
    if (!PATEN_AKTIF) { if(mounted) setState((){loading=false; isLocked=false;}); return; }

    // 1. Cek Root dulu
    if(await _isRooted()){
      setState((){loading=false; isLocked=true; lockReason="Perangkat terdeteksi ROOT. Hubungi Developer.";});
      return;
    }
    // 2. Cek Frida
    if(await _isHooked()){
      setState((){loading=false; isLocked=true; lockReason="Deteksi debugging ilegal.";});
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final file = await _getLockFile();
    final realNow = await _getRealTime(); // jam jujur dari internet

    // Baca semua salinan penanda. Yang sah dipakai yang paling awal,
    // jadi menghapus/mengubah satu salinan tidak me-reset masa coba.
    final kandidat = <String>{};
    final dariSecure = await _secure.read(key: 'sys_core_v4');
    if (dariSecure != null) kandidat.add(dariSecure);
    if (await file.exists()) {
      try { kandidat.add(await file.readAsString()); } catch (_) {}
    }
    final dariPrefs = prefs.getString('first_run_v4');
    if (dariPrefs != null) kandidat.add(dariPrefs);

    ({int awal, int terbesar})? penanda;
    for (final token in kandidat) {
      final terbaca = await _bacaPenanda(token);
      if (terbaca == null) continue;
      if (penanda == null || terbaca.awal < penanda.awal) {
        penanda = (
          awal: terbaca.awal,
          terbesar: terbaca.terbesar > (penanda?.terbesar ?? 0)
              ? terbaca.terbesar
              : penanda!.terbesar,
        );
      } else if (terbaca.terbesar > penanda.terbesar) {
        penanda = (awal: penanda.awal, terbesar: terbaca.terbesar);
      }
    }

    if (kandidat.isNotEmpty && penanda == null) {
      setState((){loading=false; isLocked=true; lockReason="Lisensi rusak.";});
      return;
    }

    if (penanda != null &&
        realNow.millisecondsSinceEpoch <
            penanda.awal - const Duration(hours: 1).inMilliseconds) {
      setState((){loading=false; isLocked=true; lockReason="Waktu perangkat tidak valid.";});
      return;
    }

    // Pemeriksaan native: tanda tangan APK, debugger, state internal,
    // dan waktu terbesar yang pernah dilihat (anti mundur jam offline).
    final hasil = await PatenGuard.cek(
      sekarang: realNow,
      awalWarisanMillis: penanda?.awal,
    );

    if (hasil.awalMillis > 0 && hasil.terbesarMillis >= hasil.awalMillis) {
      final tokenBaru =
          await _buatPenanda(hasil.awalMillis, hasil.terbesarMillis);
      if (tokenBaru != null) {
        await _secure.write(key: 'sys_core_v4', value: tokenBaru);
        await prefs.setString('first_run_v4', tokenBaru);
        try {
          await file.create(recursive: true);
          await file.writeAsString(tokenBaru);
        } catch (_) {}
      }
    }

    if (mounted) {
      setState(() {
        loading = false;
        isLocked = hasil.terkunci;
        lockReason = hasil.alasan;
      });
    }
  }

  @override void initState() { super.initState(); _cekPaten(); }

  @override Widget build(BuildContext context) {
    if(loading) return const Scaffold(backgroundColor: Colors.transparent, body: Center(child: CircularProgressIndicator()));
    if(isLocked) return _HalamanTerkunci(reason: lockReason);
    return const AppEntry();
  }
}

class _HalamanTerkunci extends StatelessWidget {
  final String reason;
  const _HalamanTerkunci({this.reason=""});
  @override Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock, size: 90, color: Colors.red),
          const SizedBox(height: 20),
          const Text("APLIKASI TERKUNCI", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Text(reason.isEmpty ? "Masa trial $BATAS_JAM_TRIAL jam habis.\nHapus install ulang tetap terkunci." : reason, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 30),
          ElevatedButton(onPressed: (){ SystemNavigator.pop(); }, child: const Text("KELUAR")),
        ]),
      )),
    );
  }
}

class AppEntry extends ConsumerWidget {
  const AppEntry({super.key});
  @override Widget build(BuildContext context, WidgetRef ref) {
    final sessionAsync = ref.watch(authSessionProvider);
    final currentUser = ref.watch(currentUserProvider);
    if (sessionAsync.isLoading) return const Scaffold(backgroundColor: Colors.transparent, body: Center(child: CircularProgressIndicator()));
    final activeUser = currentUser ?? sessionAsync.value;
    if (activeUser == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
          if(PATEN_AKTIF) FutureBuilder<HasilPaten>(
            future: PatenGuard.cek(),
            builder: (c, snap){
              if(!snap.hasData || snap.data!.terkunci) return const SizedBox();
              final sisa = snap.data!.sisa;
              if(sisa.isNegative || sisa == Duration.zero) return const SizedBox();
              return Container(width: double.infinity, color: Colors.orange, padding: const EdgeInsets.all(6), child: Text("TRIAL SISA: ${sisa.inHours} JAM", textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)));
            }
          ),
          const Expanded(child: LoginMainPage()),
        ])),
      );
    }
    switch (activeUser.appRole) {
      case AppRole.superuser: return const SuperuserShell();
      case AppRole.admin: case AppRole.kasir: return const AdminShell();
      case AppRole.salesman: return SalesmanShell(user: activeUser);
    }
  }
}