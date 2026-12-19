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
import 'features/auth/rooms/salesman_shell.dart';

// [PatenGate] Saklar pengaman trial offline. Tetap false sampai Wingchun
// siap menjual versi trial; ubah di sini saja, semua cek mengikuti.
// Standar kata kunci PatenGate: header trial persisten dari
// MaterialApp.builder (sebelum/sesudah login, semua role/route),
// countdown hidup berkala + resumed, dan halaman terkunci saat habis.
// Teks halaman terkunci standar graftable PatenGate:
// Judul: APLIKASI TERKUNCI KELANJUTANNYA HUBUNGI 👨‍💻BASKORO WINGCHUN OWNER BABE.INFO
// Isi: Mohon Maaf Masa trial ${BATAS_JAM_TRIAL ~/ 24} HARI build ini habis.
// Install ulang build yang sama tetap terkunci.
//
//        Aplikasi ini dibuat oleh Baskoro Wingchun Owner BABE.INFO
// Cangkok PatenGate ke repo lain wajib membawa teks persis itu.
// [PatenGate per build] ID build workflow disuntikkan lewat dart-define
// WCUN_BUILD_ID; tiap build ulang mulai trial sendiri, build lama tetap
// memakai penandanya sendiri sampai habis.
const bool PATEN_AKTIF = true;
const int BATAS_JAM_TRIAL = 120;

// [PatenGate] Status cek awal/berkala dibaca header global. Null berarti
// cek awal masih berjalan; header hanya menampilkan TRIAL dan belum
// memanggil cek berkala supaya tidak balapan dengan migrasi penanda.
final ValueNotifier<HasilPaten?> _statusPaten = ValueNotifier<HasilPaten?>(null);

// [PatenGate] Format countdown header trial: >=24 jam hari+jam,
// <24 jam jam+menit, <1 jam menit. Menit dibulatkan ke atas supaya
// sisa di bawah semenit tidak tampil 0 menit sebelum benar-benar habis.
String formatSisaTrialPaten(Duration sisa) {
  if (sisa <= Duration.zero) return '0 menit';
  final totalMenit = (sisa.inSeconds + 59) ~/ 60;
  if (totalMenit >= 24 * 60) {
    final hari = totalMenit ~/ (24 * 60);
    final jam = (totalMenit % (24 * 60)) ~/ 60;
    return jam == 0 ? '$hari hari' : '$hari hari $jam jam';
  }
  if (totalMenit >= 60) {
    final jam = totalMenit ~/ 60;
    final menit = totalMenit % 60;
    return menit == 0 ? '$jam jam' : '$jam jam $menit menit';
  }
  return '$totalMenit menit';
}

enum TampilanPaten { sembunyi, banner, terkunci }

// [PatenGate] Keputusan tampil header global. Saklar mati selalu
// sembunyi; hasil belum ada (cek awal berjalan) tetap banner TRIAL;
// hasil terkunci mengganti aplikasi dengan halaman terkunci.
TampilanPaten keputusanTampilanPaten({
  required bool aktif,
  required HasilPaten? hasil,
}) {
  if (!aktif) return TampilanPaten.sembunyi;
  if (hasil?.terkunci == true) return TampilanPaten.terkunci;
  return TampilanPaten.banner;
}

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
        // [PatenGate] Header global di atas Navigator: banner trial
        // persisten sebelum/sesudah login dan semua route. Saat saklar
        // false widget header tidak dipasang sama sekali.
        child: PATEN_AKTIF
            ? _PatenHeaderGlobal(
                child: initialTheme.backgroundBuilder(child: child ?? const SizedBox()),
              )
            : initialTheme.backgroundBuilder(child: child ?? const SizedBox()),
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

  void _selesaiCek(HasilPaten hasil) {
    _statusPaten.value = hasil;
    if (mounted) {
      setState(() {
        loading = false;
        isLocked = hasil.terkunci;
        lockReason = hasil.alasan;
      });
    }
  }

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
    if (!idBuildPatenAdalahLegacy) {
      // Build ber-ID hanya menerima penanda v3 milik ID itu sendiri.
      // Penanda global v2/AES lama dan penanda build lain tidak diwarisi.
      final terbaca = uraiPenandaPatenV3(bersih);
      if (terbaca == null || terbaca.buildId != idBuildPaten) return null;
      final sah = await PatenGuard.verifikasi(terbaca.payload, terbaca.mac);
      return sah
          ? (awal: terbaca.awalMillis, terbesar: terbaca.terbesarMillis)
          : null;
    }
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
    final payload = payloadPenandaPaten(
      buildId: idBuildPaten,
      awalMillis: awal,
      terbesarMillis: terbesar,
    );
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

  Future<File> _getLockFile() async =>
      File('/storage/emulated/0/Documents/${namaFileDokumenPaten()}');

  Future<void> _cekPaten() async {
    if (!PATEN_AKTIF) { if(mounted) setState((){loading=false; isLocked=false;}); return; }

    // 1. Cek Root dulu
    if(await _isRooted()){
      _selesaiCek(const HasilPaten(terkunci: true, alasan: "Perangkat terdeteksi ROOT. Hubungi Developer."));
      return;
    }
    // 2. Cek Frida
    if(await _isHooked()){
      _selesaiCek(const HasilPaten(terkunci: true, alasan: "Deteksi debugging ilegal."));
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final file = await _getLockFile();
    final realNow = await _getRealTime(); // jam jujur dari internet

    // Baca semua salinan penanda milik build aktif saja. Yang sah dipakai
    // yang paling awal, jadi menghapus satu salinan tidak me-reset masa
    // coba build ini; penanda build lain tidak ikut dibaca.
    final kandidat = <String>{};
    try {
      final dariSecure = await _secure.read(key: kunciSecurePaten());
      if (dariSecure != null) kandidat.add(dariSecure);
    } catch (_) {}
    if (await file.exists()) {
      try { kandidat.add(await file.readAsString()); } catch (_) {}
    }
    final dariPrefs = prefs.getString(kunciPrefsPaten());
    if (dariPrefs != null) kandidat.add(dariPrefs);

    ({int awal, int terbesar})? penanda;
    var adaPenandaRusak = false;
    for (final token in kandidat) {
      final terbaca = await _bacaPenanda(token);
      if (terbaca == null) {
        adaPenandaRusak = true;
        continue;
      }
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

    if (adaPenandaRusak) {
      _selesaiCek(const HasilPaten(terkunci: true, alasan: "Lisensi rusak."));
      return;
    }

    if (penanda != null &&
        penanda.terbesar <= penanda.awal &&
        realNow.millisecondsSinceEpoch <
            penanda.awal - const Duration(hours: 1).inMilliseconds) {
      _selesaiCek(const HasilPaten(terkunci: true, alasan: "Waktu perangkat tidak valid."));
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
        try {
          await _secure.write(key: kunciSecurePaten(), value: tokenBaru);
        } catch (_) {}
        await prefs.setString(kunciPrefsPaten(), tokenBaru);
        try {
          await file.create(recursive: true);
          await file.writeAsString(tokenBaru);
        } catch (_) {}
      }
    }

    _selesaiCek(hasil);
  }

  @override void initState() { super.initState(); _cekPaten(); }

  @override Widget build(BuildContext context) {
    if(loading) return const Scaffold(backgroundColor: Colors.transparent, body: Center(child: CircularProgressIndicator()));
    if(isLocked) return _HalamanTerkunci(reason: lockReason);
    return const AppEntry();
  }
}


// [PatenGate] Header trial persisten standar kata kunci PatenGate.
// Hanya dipasang bila PATEN_AKTIF true. Cek berkala maksimal tiap
// 30 detik dan saat resumed, tidak tumpang tindih, dan tidak mulai
// sebelum cek awal PatenGate selesai. Bila terkunci/trial habis,
// Navigator/shell diganti halaman terkunci yang sama.
class _PatenHeaderGlobal extends StatefulWidget {
  final Widget child;
  const _PatenHeaderGlobal({required this.child});

  @override
  State<_PatenHeaderGlobal> createState() => _PatenHeaderGlobalState();
}

class _PatenHeaderGlobalState extends State<_PatenHeaderGlobal>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _sedangCek = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _cekBerkala(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _cekBerkala();
  }

  Future<void> _cekBerkala() async {
    if (_sedangCek || _statusPaten.value == null) return;
    if (_statusPaten.value!.terkunci) {
      _timer?.cancel();
      return;
    }
    _sedangCek = true;
    try {
      final hasil = await PatenGuard.cek();
      _statusPaten.value = hasil;
      if (hasil.terkunci) _timer?.cancel();
    } finally {
      _sedangCek = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HasilPaten?>(
      valueListenable: _statusPaten,
      builder: (context, hasil, _) {
        final tampilan = keputusanTampilanPaten(
          aktif: PATEN_AKTIF,
          hasil: hasil,
        );
        if (tampilan == TampilanPaten.sembunyi) return widget.child;
        if (tampilan == TampilanPaten.terkunci) {
          return _HalamanTerkunci(reason: hasil?.alasan ?? '');
        }
        final sisa = hasil?.sisa ?? Duration.zero;
        final teks = hasil == null
            ? 'TRIAL'
            : 'TRIAL SISA: ${formatSisaTrialPaten(sisa).toUpperCase()}';
        final media = MediaQuery.of(context);
        return Column(
          children: [
            SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                color: Colors.orange,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  teks,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(top: 0),
                  viewPadding: media.viewPadding.copyWith(top: 0),
                ),
                child: widget.child,
              ),
            ),
          ],
        );
      },
    );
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
          const Text("APLIKASI TERKUNCI KELANJUTANNYA HUBUNGI 👨‍💻BASKORO WINGCHUN OWNER BABE.INFO", textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Text(reason.isEmpty ? "Mohon Maaf Masa trial ${BATAS_JAM_TRIAL ~/ 24} HARI build ini habis.\nInstall ulang build yang sama tetap terkunci.\n\n       Aplikasi ini dibuat oleh Baskoro Wingchun Owner BABE.INFO" : reason, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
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
      // [PatenGate] Banner trial ada di header global MaterialApp,
      // bukan di cabang login, supaya tidak hilang sesudah login.
      return const Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: LoginMainPage()),
      );
    }
    switch (activeUser.appRole) {
      case AppRole.superuser: return const SuperuserShell();
      case AppRole.invalid: return const Scaffold(backgroundColor: Colors.transparent, body: SafeArea(child: LoginMainPage()));
      case AppRole.salesman: return SalesmanShell(user: activeUser);
    }
  }
}