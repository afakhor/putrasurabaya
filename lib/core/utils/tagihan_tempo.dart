/// [TAGIHAN-TEMPO] Tanda warna jatuh tempo, owner dan sales sama:
/// hijau belum tempo (>15 hari), kuning tempo <=15 hari,
/// merah jatuh tempo hari ini / lewat. Lunas tidak ditandai.
enum WarnaTempo { hijau, kuning, merah, lunas }

WarnaTempo warnaTempo(DateTime? dueDate, {DateTime? sekarang, double sisa = 1}) {
  if (sisa <= 0) return WarnaTempo.lunas;
  if (dueDate == null) return WarnaTempo.hijau;
  final n = sekarang ?? DateTime.now();
  final hariIni = DateTime(n.year, n.month, n.day);
  final jt = DateTime(dueDate.year, dueDate.month, dueDate.day);
  final selisih = jt.difference(hariIni).inDays;
  if (selisih <= 0) return WarnaTempo.merah;
  if (selisih <= 15) return WarnaTempo.kuning;
  return WarnaTempo.hijau;
}

String labelTempo(DateTime? dueDate, {DateTime? sekarang, double sisa = 1}) {
  if (sisa <= 0) return 'Lunas';
  if (dueDate == null) return 'Belum tempo';
  final n = sekarang ?? DateTime.now();
  final hariIni = DateTime(n.year, n.month, n.day);
  final jt = DateTime(dueDate.year, dueDate.month, dueDate.day);
  final selisih = jt.difference(hariIni).inDays;
  if (selisih < 0) return 'Lewat tempo ${-selisih} hari';
  if (selisih == 0) return 'Jatuh tempo hari ini';
  if (selisih <= 15) return 'Tempo $selisih hari lagi';
  return 'Belum tempo';
}

bool jatuhTempoHariIni(DateTime? dueDate, {DateTime? sekarang}) {
  if (dueDate == null) return false;
  final n = sekarang ?? DateTime.now();
  return dueDate.year == n.year && dueDate.month == n.month && dueDate.day == n.day;
}
