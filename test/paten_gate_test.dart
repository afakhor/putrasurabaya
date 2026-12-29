import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/security/paten_guard.dart';
import 'package:ud_putra_kasir/main.dart';

void main() {
  group('PatenGate header trial', () {
    test('format countdown hari+jam, jam+menit, menit', () {
      expect(formatSisaTrialPaten(const Duration(hours: 48)), '2 hari');
      expect(
        formatSisaTrialPaten(const Duration(hours: 47, minutes: 30)),
        '1 hari 23 jam',
      );
      expect(
        formatSisaTrialPaten(const Duration(hours: 5, minutes: 7)),
        '5 jam 7 menit',
      );
      expect(formatSisaTrialPaten(const Duration(hours: 1)), '1 jam');
      expect(formatSisaTrialPaten(const Duration(minutes: 59)), '59 menit');
      expect(formatSisaTrialPaten(const Duration(seconds: 20)), '1 menit');
      expect(formatSisaTrialPaten(Duration.zero), '0 menit');
    });

    test('keputusan tampil banner atau terkunci', () {
      expect(
        keputusanTampilanPaten(aktif: false, hasil: null),
        TampilanPaten.sembunyi,
      );
      expect(
        keputusanTampilanPaten(aktif: true, hasil: null),
        TampilanPaten.banner,
      );
      expect(
        keputusanTampilanPaten(
          aktif: true,
          hasil: const HasilPaten(
            terkunci: false,
            sisa: Duration(hours: 3),
          ),
        ),
        TampilanPaten.banner,
      );
      expect(
        keputusanTampilanPaten(
          aktif: true,
          hasil: const HasilPaten(terkunci: true),
        ),
        TampilanPaten.terkunci,
      );
    });
  });

  group('PatenGate trial per build', () {
    const jam = Duration(hours: 1);
    int pada(int jamKe) => 1700000000000 + jamKe * jam.inMilliseconds;

    test('ID kosong legacy, kunci tiap build terpisah', () {
      expect(normalisasiIdBuildPaten(''), 'legacy');
      expect(normalisasiIdBuildPaten(null), 'legacy');
      expect(kunciSecurePaten('legacy'), 'sys_core_v4');
      expect(kunciPrefsPaten('legacy'), 'first_run_v4');
      expect(namaFileDokumenPaten('legacy'), '.sys_data_cache_ps_v4');

      expect(kunciSecurePaten('r1a1-abc1234'),
          isNot(kunciSecurePaten('r2a1-def5678')));
      expect(kunciPrefsPaten('r1a1-abc1234'),
          isNot(kunciPrefsPaten('r2a1-def5678')));
      expect(namaFileDokumenPaten('r1a1-abc1234'),
          isNot(namaFileDokumenPaten('r2a1-def5678')));
      expect(
        payloadPenandaPaten(
          buildId: 'r2a1-def5678',
          awalMillis: pada(50),
          terbesarMillis: pada(50),
        ),
        'v3.r2a1-def5678.${pada(50)}.${pada(50)}',
      );
      final terbaca = uraiPenandaPatenV3(
          'v3.r2a1-def5678.${pada(50)}.${pada(51)}.MAC');
      expect(terbaca?.buildId, 'r2a1-def5678');
      expect(terbaca?.awalMillis, pada(50));
    });

    test('build A habis, build B mulai baru, A tetap habis', () {
      final buku = BukuTrialPerBuild();
      final aAwal = buku.cek(
        aktif: true,
        buildId: 'r1a1-abc1234',
        sekarangMillis: pada(0),
        batasJam: 48,
      );
      expect(aAwal.terkunci, isFalse);
      expect(aAwal.sisa, const Duration(hours: 48));

      final aHabis = buku.cek(
        aktif: true,
        buildId: 'r1a1-abc1234',
        sekarangMillis: pada(48),
        batasJam: 48,
      );
      expect(aHabis.terkunci, isTrue);
      expect(aHabis.sisa, Duration.zero);

      final bBaru = buku.cek(
        aktif: true,
        buildId: 'r2a1-def5678',
        sekarangMillis: pada(48),
        batasJam: 48,
      );
      expect(bBaru.terkunci, isFalse);
      expect(bBaru.awalMillis, pada(48));
      expect(bBaru.sisa, const Duration(hours: 48));

      final aLagi = buku.cek(
        aktif: true,
        buildId: 'r1a1-abc1234',
        sekarangMillis: pada(49),
        batasJam: 48,
      );
      expect(aLagi.terkunci, isTrue);
      expect(aLagi.awalMillis, pada(0));
    });

    test('install ulang build sama tidak reset dan jam mundur tidak menambah', () {
      final buku = BukuTrialPerBuild();
      buku.cek(
        aktif: true,
        buildId: 'r2a1-def5678',
        sekarangMillis: pada(10),
        batasJam: 48,
      );
      final sesudahInstallUlang = buku.cek(
        aktif: true,
        buildId: 'r2a1-def5678',
        sekarangMillis: pada(20),
        batasJam: 48,
      );
      expect(sesudahInstallUlang.awalMillis, pada(10));
      expect(sesudahInstallUlang.sisa, const Duration(hours: 38));

      final jamMundur = buku.cek(
        aktif: true,
        buildId: 'r2a1-def5678',
        sekarangMillis: pada(5),
        batasJam: 48,
      );
      expect(jamMundur.sisa, const Duration(hours: 38));
    });

    test('penanda rusak build aktif terkunci, build lain tidak ikut', () {
      final buku = BukuTrialPerBuild();
      buku.tandaiRusak('r3a1-9999999');
      expect(
        buku
            .cek(
              aktif: true,
              buildId: 'r3a1-9999999',
              sekarangMillis: pada(0),
              batasJam: 48,
            )
            .terkunci,
        isTrue,
      );
      expect(
        buku
            .cek(
              aktif: true,
              buildId: 'r4a1-aaaaaaa',
              sekarangMillis: pada(0),
              batasJam: 48,
            )
            .terkunci,
        isFalse,
      );
    });

    test('PATEN_AKTIF false bebas dan tidak membuat penanda', () {
      final buku = BukuTrialPerBuild();
      final mati = buku.cek(
        aktif: false,
        buildId: 'r5a1-bbbbbbb',
        sekarangMillis: pada(0),
        batasJam: 48,
      );
      expect(mati.terkunci, isFalse);

      final dinyalakan = buku.cek(
        aktif: true,
        buildId: 'r5a1-bbbbbbb',
        sekarangMillis: pada(100),
        batasJam: 48,
      );
      expect(dinyalakan.awalMillis, pada(100));
      expect(dinyalakan.sisa, const Duration(hours: 48));
    });
  });
}
