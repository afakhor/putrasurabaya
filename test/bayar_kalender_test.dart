import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/bayar_kalender.dart';

void main() {
  test('nominal dibatasi sisa, lunas saat sisa 0', () {
    expect(nominalEfektifBayar(150, 100), 100);
    expect(nominalEfektifBayar(40, 100), 40);
    expect(nominalEfektifBayar(0, 100), 0);
    expect(sisaSesudahBayar(100, 40), 60);
    expect(sisaSesudahBayar(100, 150), 0);
    expect(lunasSesudahBayar(100, 100), isTrue);
    expect(lunasSesudahBayar(100, 40), isFalse);
    expect(metodeBayarKalender, ['TUNAI', 'TRANSFER', 'QRIS']);
  });
}
