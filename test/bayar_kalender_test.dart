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
    expect(metodeBayarKalender, ['TUNAI', 'TF', 'QRIS']);
  });

  test('label metode TUNAI/TF, lama cash/transfer dipetakan', () {
    expect(labelMetodeBayar('cash'), 'TUNAI');
    expect(labelMetodeBayar('CASH'), 'TUNAI');
    expect(labelMetodeBayar('tunai'), 'TUNAI');
    expect(labelMetodeBayar('transfer'), 'TF');
    expect(labelMetodeBayar('TF'), 'TF');
    expect(labelMetodeBayar('DP TF'), 'TF');
    expect(labelMetodeBayar('credit'), '');
    expect(labelMetodeBayar('tempo'), '');
  });

  test('log COD diturunkan dari header, TITIP DP tidak dobel', () {
    final cod = susunLogPembayaran(
      sistem: sistemBayar(100, 100),
      total: 100,
      dibayarAwal: 100,
      tanggalAwal: DateTime(2026, 12, 18),
      metodeAwal: 'cash',
      tercatat: const [],
    );
    expect(cod.length, 1);
    expect(cod.single.jenis, 'COD');
    expect(cod.single.keterangan, 'TUNAI');

    final titip = susunLogPembayaran(
      sistem: sistemBayar(100, 30),
      total: 100,
      dibayarAwal: 30,
      tanggalAwal: DateTime(2026, 12, 1),
      metodeAwal: 'transfer',
      tercatat: [
        (tanggal: DateTime(2026, 12, 10), nominal: 20.0, metode: 'TUNAI', notes: 'Angsuran'),
        (tanggal: DateTime(2026, 12, 18), nominal: 50.0, metode: 'TF', notes: 'Pelunasan'),
      ],
    );
    expect(titip.map((e) => e.jenis), ['DP', 'Angsuran', 'Pelunasan']);
    expect(titip.first.keterangan, 'TF');

    final dpTercatat = susunLogPembayaran(
      sistem: 'TITIP',
      total: 100,
      dibayarAwal: 30,
      tanggalAwal: DateTime(2026, 12, 1),
      metodeAwal: 'tunai',
      tercatat: [
        (tanggal: DateTime(2026, 12, 1), nominal: 30.0, metode: 'TUNAI', notes: 'Uang Muka / DP'),
      ],
    );
    expect(dpTercatat.length, 1);
  });
}
