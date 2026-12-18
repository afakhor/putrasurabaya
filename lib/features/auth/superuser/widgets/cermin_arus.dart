import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:ud_putra_kasir/core/utils/format_rupiah.dart';

// [CERMIN-ARUS] Kata kunci hutang-piutang: grafik + pintu pembayaran.
// Alatnya sama, arah uangnya berlawanan:
// - Piutang (uang masuk): donut aging, kalender tagih, treemap grade, top 5.
// - Hutang (uang keluar): arus kas, kalender bayar, donut ketergantungan,
//   treemap, top 5.
// Upgrade: kalender tagih/bayar BUKAN grafik saja, melainkan pintu input
// pembayaran: tap tanggal -> SEMUA faktur sisi itu (jatuh tempo, belum
// jatuh tempo, lunas, belum lunas, riwayat COD/TITIP; chip status) ->
// tap faktur -> tanggal bayar = tanggal terpilih -> TUNAI/TF -> Selesai.
// Pintu kedua sama kuat: tap Customer/Supplier (nama daftar, treemap,
// top 5) -> semua faktur pihak itu -> bayar dari sheet yang sama.
// Tap faktur
// menampilkan LOG PEMBAYARAN sistem COD (lunas saat dibuat) maupun TITIP
// (tempo/DP/angsuran): tanggal, nominal, TUNAI/TF, DP/Angsuran/Pelunasan/COD.
// Core cangkok: file ini (grafik + KalenderPanas) + sheet_bayar_kalender.dart
// (sheet bayar + loader log) + daftar_faktur_arus.dart (daftar semua
// faktur + chip status) + bayar_kalender.dart (logika murni).
// Adapter repo tujuan: beri data aging/perNama/perTanggal, sambungkan
// onTapTanggal ke filter daftar, tap faktur ke sheet, simpan lewat DAO
// pembayaran repo tujuan yang menerima paymentDate + paymentMethod.

const warnaAging = [
  ('belum_jt', 'Belum JT', Color(0xFF00A65A)),
  ('telat_30', 'Telat ≤30', Color(0xFFF9A825)),
  ('telat_45', '31-45', Color(0xFFEF6C00)),
  ('telat_60', '46-60', Color(0xFFE64A19)),
  ('telat_90', '61-90', Color(0xFFE53935)),
  ('telat_90plus', '>90', Color(0xFFB71C1C)),
];

const paletNama = [
  Color(0xFF1565C0), Color(0xFF00897B), Color(0xFFF9A825),
  Color(0xFF8E24AA), Color(0xFF6D4C41), Color(0xFF3949AB),
];

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> segmen;
  _DonutPainter(this.segmen);
  @override
  void paint(Canvas canvas, Size size) {
    final total = segmen.fold<double>(0, (a, s) => a + s.$1);
    final rect = Offset.zero & size;
    final cat = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.16;
    if (total <= 0) {
      cat.color = Colors.grey.shade300;
      canvas.drawArc(rect.deflate(size.width * 0.08), 0, math.pi * 2,
          false, cat);
      return;
    }
    var mulai = -math.pi / 2;
    for (final (nilai, warna) in segmen) {
      if (nilai <= 0) continue;
      final sapu = nilai / total * math.pi * 2;
      cat.color = warna;
      canvas.drawArc(
          rect.deflate(size.width * 0.08), mulai, sapu, false, cat);
      mulai += sapu;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter lama) => lama.segmen != segmen;
}

Widget _donut(List<(double, Color)> segmen, String tengah, String bawah) {
  return SizedBox(
    width: 130,
    height: 130,
    child: Stack(alignment: Alignment.center, children: [
      CustomPaint(size: const Size(130, 130), painter: _DonutPainter(segmen)),
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tengah,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
        Text(bawah, style: const TextStyle(fontSize: 9)),
      ]),
    ]),
  );
}

Widget _legenda(List<(String, String, Color)> baris) {
  return Expanded(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (label, nilai, warna) in baris)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Container(width: 10, height: 10, color: warna),
            const SizedBox(width: 5),
            Expanded(
                child: Text('$label $nilai',
                    style: const TextStyle(fontSize: 11))),
          ]),
        ),
    ]),
  );
}

/// Donut aging piutang: uang nyangkut di umur berapa.
class DonutAging extends StatelessWidget {
  final Map<String, double> aging;
  final double total;
  final int jumlahBelum;
  const DonutAging(
      {super.key,
      required this.aging,
      required this.total,
      required this.jumlahBelum});
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Total Uang Nyangkut — Aging',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          Row(children: [
            _donut(
              [for (final (k, _, w) in warnaAging) (aging[k] ?? 0, w)],
              formatRupiah(total),
              '$jumlahBelum belum lunas',
            ),
            const SizedBox(width: 14),
            _legenda([
              for (final (k, label, w) in warnaAging)
                (label, formatRupiah(aging[k] ?? 0), w),
            ]),
          ]),
        ]),
      ),
    );
  }
}

/// Donut ketergantungan hutang per supplier.
class DonutKetergantungan extends StatelessWidget {
  final Map<String, double> perNama;
  final double total;
  const DonutKetergantungan(
      {super.key, required this.perNama, required this.total});
  @override
  Widget build(BuildContext context) {
    final urut = perNama.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final tampil = urut.take(5).toList();
    final lainnya =
        urut.skip(5).fold<double>(0, (a, e) => a + e.value);
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Ketergantungan Supplier',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          Row(children: [
            _donut(
              [
                for (var i = 0; i < tampil.length; i++)
                  (tampil[i].value, paletNama[i % paletNama.length]),
                if (lainnya > 0) (lainnya, Colors.blueGrey),
              ],
              formatRupiah(total),
              '${perNama.length} supplier',
            ),
            const SizedBox(width: 14),
            _legenda([
              for (var i = 0; i < tampil.length; i++)
                (
                  tampil[i].key,
                  total > 0
                      ? '${(tampil[i].value / total * 100).round()}%'
                      : '0%',
                  paletNama[i % paletNama.length],
                ),
              if (lainnya > 0)
                (
                  'Lainnya',
                  total > 0 ? '${(lainnya / total * 100).round()}%' : '0%',
                  Colors.blueGrey,
                ),
            ]),
          ]),
        ]),
      ),
    );
  }
}

/// Arus kas hutang: uang masuk vs kewajiban keluar 30 hari.
class GrafikArusKas extends StatelessWidget {
  final double masuk30;
  final double keluar30;
  const GrafikArusKas(
      {super.key, required this.masuk30, required this.keluar30});
  @override
  Widget build(BuildContext context) {
    final maks = math.max(masuk30, keluar30);
    final selisih = masuk30 - keluar30;
    Widget bar(String label, double nilai, Color warna) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(label, style: const TextStyle(fontSize: 12)),
              Text(formatRupiah(nilai),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 3),
            LinearProgressIndicator(
              value: maks <= 0 ? 0 : nilai / maks,
              minHeight: 12,
              borderRadius: BorderRadius.circular(6),
              color: warna,
            ),
          ]),
        );
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Arus Kas 30 Hari',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          bar('Piutang masuk ≤30 hari', masuk30, const Color(0xFF00A65A)),
          bar('Hutang jatuh tempo ≤30 hari', keluar30,
              const Color(0xFFB71C1C)),
          Text(
            selisih >= 0
                ? 'Aman, lebih ${formatRupiah(selisih)}.'
                : 'Kurang ${formatRupiah(-selisih)} dalam 30 hari. Siapkan kas / tagih yang merah dulu.',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: selisih >= 0 ? Colors.green : Colors.red),
          ),
        ]),
      ),
    );
  }
}

/// Kalender panas jatuh tempo bulan berjalan. Tap tanggal memfilter daftar.
class KalenderPanas extends StatelessWidget {
  final String judul;
  final Map<int, double> perTanggal;
  final ValueChanged<DateTime> onTapTanggal;
  // [BAYAR-KALENDER] Tanggal bayar terpilih ditandai jelas.
  final DateTime? tanggalTerpilih;
  const KalenderPanas(
      {super.key,
      required this.judul,
      required this.perTanggal,
      required this.onTapTanggal,
      this.tanggalTerpilih});
  @override
  Widget build(BuildContext context) {
    final sekarang = DateTime.now();
    final hariTerakhir =
        DateTime(sekarang.year, sekarang.month + 1, 0).day;
    final maks = perTanggal.values.isEmpty
        ? 1.0
        : perTanggal.values.reduce(math.max);
    Color warna(double v) {
      if (v <= 0) return Colors.grey.withOpacity(0.15);
      final r = v / maks;
      if (r < 0.25) return const Color(0xFFFFECB3);
      if (r < 0.5) return const Color(0xFFFFB300);
      if (r < 0.75) return const Color(0xFFEF6C00);
      return const Color(0xFFB71C1C);
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judul,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7, mainAxisSpacing: 4, crossAxisSpacing: 4),
            itemCount: hariTerakhir,
            itemBuilder: (_, i) {
              final hari = i + 1;
              final nilai = perTanggal[hari] ?? 0;
              return InkWell(
                onTap: () => onTapTanggal(
                    DateTime(sekarang.year, sekarang.month, hari)),
                child: Container(
                  decoration: BoxDecoration(
                      color: warna(nilai),
                      border: tanggalTerpilih != null &&
                              tanggalTerpilih!.year == sekarang.year &&
                              tanggalTerpilih!.month == sekarang.month &&
                              tanggalTerpilih!.day == hari
                          ? Border.all(color: Colors.black, width: 2.5)
                          : null,
                      borderRadius: BorderRadius.circular(6)),
                  alignment: Alignment.center,
                  child: Text('$hari',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: nilai / maks >= 0.5
                              ? Colors.white
                              : null)),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          const Text(
              'Tap tanggal: faktur jatuh tempo hari itu tampil, tanggal itu jadi tanggal bayar.',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
        ]),
      ),
    );
  }
}

/// Treemap sederhana: kotak terbesar = sisa terbesar.
class TreemapGrade extends StatelessWidget {
  final String judul;
  final List<(String, String, double, Color)> kotak;
  // [CERMIN-ARUS] Tap nama = pintu faktur pihak itu.
  final ValueChanged<String>? onTapNama;
  const TreemapGrade(
      {super.key, required this.judul, required this.kotak, this.onTapNama});
  @override
  Widget build(BuildContext context) {
    final tampil = kotak.take(6).toList();
    if (tampil.isEmpty) return const SizedBox.shrink();
    Widget sel((String, String, double, Color) k, double tinggi) => InkWell(
          onTap: onTapNama == null ? null : () => onTapNama!(k.$1),
          child: Container(
          height: tinggi,
          decoration: BoxDecoration(
              color: k.$4, borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.all(8),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k.$1,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold),
                    overflow: TextOverflow.ellipsis),
                Text(k.$2,
                    style:
                        const TextStyle(color: Colors.white, fontSize: 10),
                    overflow: TextOverflow.ellipsis),
              ]),
        ));
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judul,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 4, child: sel(tampil[0], 112)),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: Column(children: [
                if (tampil.length > 1) sel(tampil[1], 54),
                const SizedBox(height: 4),
                if (tampil.length > 3) sel(tampil[3], 54),
              ]),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: Column(children: [
                if (tampil.length > 2) sel(tampil[2], 54),
                const SizedBox(height: 4),
                if (tampil.length > 4) sel(tampil[4], 54),
              ]),
            ),
          ]),
          if (tampil.length > 5) ...[
            const SizedBox(height: 4),
            sel(tampil[5], 40),
          ],
        ]),
      ),
    );
  }
}

/// Top 5 batang horizontal.
class Top5Batang extends StatelessWidget {
  final String judul;
  final Map<String, double> perNama;
  final ValueChanged<String>? onTapNama;
  const Top5Batang(
      {super.key, required this.judul, required this.perNama, this.onTapNama});
  @override
  Widget build(BuildContext context) {
    final urut = (perNama.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .take(5)
        .toList();
    if (urut.isEmpty) return const SizedBox.shrink();
    final maks = urut.first.value;
    return Card(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(judul,
              style:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 10),
          for (final e in urut)
            InkWell(
              onTap: onTapNama == null ? null : () => onTapNama!(e.key),
              child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                              child: Text(e.key,
                                  style: const TextStyle(fontSize: 12),
                                  overflow: TextOverflow.ellipsis)),
                          Text(formatRupiah(e.value),
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold)),
                        ]),
                    const SizedBox(height: 3),
                    LinearProgressIndicator(
                      value: maks <= 0 ? 0 : e.value / maks,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ]),
            )),
        ]),
      ),
    );
  }
}
