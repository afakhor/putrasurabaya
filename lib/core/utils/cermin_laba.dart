/// [CERMIN-LABA] Hitungan murni rentang, grafik, dan posisi historis.
///
/// Dipisah dari database/UI supaya aturan perbandingan adil dan
/// rekonstruksi posisi bisa dites tanpa Flutter/Drift.
class RentangCermin {
  final DateTime start;

  /// Batas akhir eksklusif: [start, endExclusive).
  final DateTime endExclusive;

  const RentangCermin(this.start, this.endExclusive);

  Duration get duration => endExclusive.difference(start);

  bool contains(DateTime date) =>
      !date.isBefore(start) && date.isBefore(endExclusive);

  RentangCermin copyWith({DateTime? start, DateTime? endExclusive}) =>
      RentangCermin(start ?? this.start, endExclusive ?? this.endExclusive);
}

class TitikNilaiCermin {
  final DateTime date;
  final double value;
  const TitikNilaiCermin(this.date, this.value);
}

class MutasiPosisiCermin {
  final DateTime date;
  final double stockBefore;
  final double stockAfter;
  final double hppBefore;
  final double hppAfter;

  const MutasiPosisiCermin({
    required this.date,
    required this.stockBefore,
    required this.stockAfter,
    required this.hppBefore,
    required this.hppAfter,
  });
}

DateTime awalHariCermin(DateTime date) =>
    DateTime(date.year, date.month, date.day);

RentangCermin rentangHariCermin(DateTime date) {
  final start = awalHariCermin(date);
  return RentangCermin(start, start.add(const Duration(days: 1)));
}

RentangCermin rentangBulanCermin(int year, int month) =>
    RentangCermin(DateTime(year, month), DateTime(year, month + 1));

RentangCermin rentangBulanDariCermin(DateTime date) =>
    rentangBulanCermin(date.year, date.month);

DateTime geserBulanCermin(DateTime date, int months) {
  final targetMonth = DateTime(date.year, date.month + months);
  final lastDay = DateTime(targetMonth.year, targetMonth.month + 1, 0).day;
  final day = date.day > lastDay ? lastDay : date.day;
  return DateTime(
    targetMonth.year,
    targetMonth.month,
    day,
    date.hour,
    date.minute,
    date.second,
    date.millisecond,
    date.microsecond,
  );
}

RentangCermin geserRentangBulanCermin(RentangCermin range, int months) {
  final start = geserBulanCermin(range.start, months);
  return RentangCermin(start, start.add(range.duration));
}

/// Rentang pembanding dengan durasi persis sama, dimulai dari
/// [comparisonStart]. Inilah inti perbandingan parsial yang adil:
/// 1-18 Des dibandingkan dengan 1-18 Nov, bukan Nov penuh.
RentangCermin rentangBandingAdilCermin(
  RentangCermin selected,
  DateTime comparisonStart,
) =>
    RentangCermin(comparisonStart, comparisonStart.add(selected.duration));

/// Periode sebelumnya yang adil.
///
/// Bila periode terpilih mulai tanggal 1, pembandingnya mulai tanggal 1
/// bulan sebelumnya dengan durasi sama. Selain itu pembandingnya adalah
/// rentang berdurasi sama tepat sebelum periode terpilih.
RentangCermin rentangPeriodeLaluCermin(RentangCermin selected) {
  if (selected.start.day == 1 &&
      selected.start.hour == 0 &&
      selected.start.minute == 0 &&
      selected.start.second == 0) {
    return geserRentangBulanCermin(selected, -1);
  }
  return RentangCermin(
    selected.start.subtract(selected.duration),
    selected.start,
  );
}

RentangCermin rentangTahunLaluCermin(RentangCermin selected) =>
    geserRentangBulanCermin(selected, -12);

/// Ujung tiap bucket grafik. Bucket terakhir selalu tepat di akhir rentang.
List<DateTime> ujungBucketCermin(RentangCermin range, int bucketCount) {
  if (bucketCount <= 0) return const [];
  final totalMicros = range.duration.inMicroseconds;
  return List<DateTime>.generate(bucketCount, (i) {
    if (i == bucketCount - 1) return range.endExclusive;
    final micros = (totalMicros * (i + 1) / bucketCount).round();
    return range.start.add(Duration(microseconds: micros));
  });
}

/// Seri kumulatif sejajar bucket: nilai pada bucket ke-i adalah total
/// semua event sejak awal rentang sampai ujung bucket ke-i.
List<double> seriKumulatifCermin(
  Iterable<TitikNilaiCermin> events,
  RentangCermin range,
  int bucketCount,
) {
  final ends = ujungBucketCermin(range, bucketCount);
  final sorted = events.where((e) => range.contains(e.date)).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  final result = <double>[];
  var index = 0;
  var total = 0.0;
  for (final end in ends) {
    while (index < sorted.length && sorted[index].date.isBefore(end)) {
      total += sorted[index].value;
      index++;
    }
    result.add(total);
  }
  return result;
}

double selisihPersenCermin(double selected, double comparison) {
  if (comparison == 0) return selected == 0 ? 0 : 100;
  return (selected - comparison) / comparison.abs() * 100;
}

bool tanggalDalamKunciCermin(
  DateTime date,
  Iterable<RentangCermin> lockedRanges,
) =>
    lockedRanges.any((range) => range.contains(date));

/// Sisa piutang/hutang pada akhir rentang historis.
///
/// Sisa sekarang ditambah pembayaran yang terjadi sesudah batas akhir,
/// karena pembayaran sesudah batas itu belum mengurangi sisa pada
/// tanggal historis tersebut.
double sisaPosisiHistorisCermin({
  required double remainingNow,
  required Iterable<TitikNilaiCermin> payments,
  required DateTime endExclusive,
}) {
  var result = remainingNow;
  for (final payment in payments) {
    if (!payment.date.isBefore(endExclusive)) result += payment.value;
  }
  return result < 0 ? 0 : result;
}

/// Nilai stok satu barang pada batas akhir historis dari ledger mutasi.
double nilaiStokHistorisCermin({
  required Iterable<MutasiPosisiCermin> mutations,
  required double currentStock,
  required double currentHpp,
  required DateTime endExclusive,
  DateTime? productCreatedAt,
}) {
  final sorted = mutations.toList()..sort((a, b) => a.date.compareTo(b.date));
  MutasiPosisiCermin? latestBeforeEnd;
  MutasiPosisiCermin? firstAtOrAfterEnd;
  for (final mutation in sorted) {
    if (mutation.date.isBefore(endExclusive)) {
      latestBeforeEnd = mutation;
    } else {
      firstAtOrAfterEnd ??= mutation;
    }
  }
  if (latestBeforeEnd != null) {
    return latestBeforeEnd.stockAfter * latestBeforeEnd.hppAfter;
  }
  if (firstAtOrAfterEnd != null) {
    return firstAtOrAfterEnd.stockBefore * firstAtOrAfterEnd.hppBefore;
  }
  if (productCreatedAt != null && !productCreatedAt.isBefore(endExclusive)) {
    return 0;
  }
  return currentStock * currentHpp;
}

/// Jumlah stok satu barang pada batas akhir historis dari ledger mutasi.
double stokHistorisCermin({
  required Iterable<MutasiPosisiCermin> mutations,
  required double currentStock,
  required DateTime endExclusive,
  DateTime? productCreatedAt,
}) {
  final sorted = mutations.toList()..sort((a, b) => a.date.compareTo(b.date));
  MutasiPosisiCermin? latestBeforeEnd;
  MutasiPosisiCermin? firstAtOrAfterEnd;
  for (final mutation in sorted) {
    if (mutation.date.isBefore(endExclusive)) {
      latestBeforeEnd = mutation;
    } else {
      firstAtOrAfterEnd ??= mutation;
    }
  }
  if (latestBeforeEnd != null) return latestBeforeEnd.stockAfter;
  if (firstAtOrAfterEnd != null) return firstAtOrAfterEnd.stockBefore;
  if (productCreatedAt != null && !productCreatedAt.isBefore(endExclusive)) {
    return 0;
  }
  return currentStock;
}
