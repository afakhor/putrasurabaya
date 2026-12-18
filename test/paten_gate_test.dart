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
}
