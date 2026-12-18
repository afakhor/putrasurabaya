import 'package:flutter_test/flutter_test.dart';
import 'package:ud_putra_kasir/core/utils/cermin_laba.dart';

void main() {
  group('Cermin Laba', () {
    test('perbandingan parsial adil 1-18 Des vs 1-18 Nov', () {
      final selected = RentangCermin(
        DateTime(2026, 12),
        DateTime(2026, 12, 19),
      );
      final previous = rentangPeriodeLaluCermin(selected);
      expect(previous.start, DateTime(2026, 11));
      expect(previous.endExclusive, DateTime(2026, 11, 19));

      final fair = rentangBandingAdilCermin(selected, DateTime(2025, 12));
      expect(fair.endExclusive, DateTime(2025, 12, 19));
    });

    test('bucket grafik sejajar dan kumulatif', () {
      final range =
          RentangCermin(DateTime(2026, 12, 18), DateTime(2026, 12, 19));
      final series = seriKumulatifCermin(
        [
          TitikNilaiCermin(DateTime(2026, 12, 18, 2), 10),
          TitikNilaiCermin(DateTime(2026, 12, 18, 7), 5),
          TitikNilaiCermin(DateTime(2026, 12, 18, 23), 3),
          TitikNilaiCermin(DateTime(2026, 12, 19), 100),
        ],
        range,
        4,
      );
      expect(series, [10, 15, 15, 18]);
      expect(ujungBucketCermin(range, 4).last, range.endExclusive);
    });

    test('selisih persen dan batas periode terkunci', () {
      expect(selisihPersenCermin(110, 100), 10);
      expect(selisihPersenCermin(90, 100), -10);
      expect(selisihPersenCermin(0, 0), 0);

      final locked = [rentangBulanCermin(2026, 11)];
      expect(tanggalDalamKunciCermin(DateTime(2026, 11, 1), locked), isTrue);
      expect(
        tanggalDalamKunciCermin(DateTime(2026, 11, 30, 23, 59), locked),
        isTrue,
      );
      expect(tanggalDalamKunciCermin(DateTime(2026, 12, 1), locked), isFalse);
    });

    test('rekonstruksi sisa piutang/hutang historis', () {
      final end = DateTime(2026, 12);
      final remaining = sisaPosisiHistorisCermin(
        remainingNow: 400,
        payments: [
          TitikNilaiCermin(DateTime(2026, 11, 20), 100),
          TitikNilaiCermin(DateTime(2026, 12, 5), 250),
          TitikNilaiCermin(DateTime(2026, 12, 10), 50),
        ],
        endExclusive: end,
      );
      expect(remaining, 700);
    });

    test('rekonstruksi nilai dan jumlah stok historis', () {
      final mutations = [
        MutasiPosisiCermin(
          date: DateTime(2026, 11, 10),
          stockBefore: 0,
          stockAfter: 10,
          hppBefore: 0,
          hppAfter: 1000,
        ),
        MutasiPosisiCermin(
          date: DateTime(2026, 12, 5),
          stockBefore: 10,
          stockAfter: 7,
          hppBefore: 1000,
          hppAfter: 1100,
        ),
      ];
      final end = DateTime(2026, 12);
      expect(
        stokHistorisCermin(
          mutations: mutations,
          currentStock: 7,
          endExclusive: end,
        ),
        10,
      );
      expect(
        nilaiStokHistorisCermin(
          mutations: mutations,
          currentStock: 7,
          currentHpp: 1100,
          endExclusive: end,
        ),
        10000,
      );

      // Sebelum mutasi pertama, posisi adalah stockBefore/HPP sebelum.
      expect(
        nilaiStokHistorisCermin(
          mutations: mutations,
          currentStock: 7,
          currentHpp: 1100,
          endExclusive: DateTime(2026, 11, 5),
        ),
        0,
      );
    });
  });
}
