import 'dart:convert';

import 'format_rupiah.dart';
import 'permission_helper.dart';

/// [PRINT-BAYAR-2PLY] Bukti pembayaran thermal owner + sales,
/// piutang customer dan hutang supplier. Dua rangkap: customer/
/// supplier dan arsip. Waktu lengkap hari tanggal bulan tahun
/// jam menit detik.

const _namaHari = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];
const _namaBulan = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

String _dua(int v) => v.toString().padLeft(2, '0');

/// Sabtu, 02 Januari 2027 15:44:08
String formatWaktuLengkap(DateTime t) =>
    '${_namaHari[t.weekday - 1]}, ${_dua(t.day)} ${_namaBulan[t.month - 1]} '
    '${t.year} ${_dua(t.hour)}:${_dua(t.minute)}:${_dua(t.second)}';

/// Tanggal kalender hari ini = waktu input sungguhan (jam menit
/// detik saat Selesai ditekan). Tanggal lain tetap tanggal pilihan.
DateTime waktuBayarEfektif(DateTime pilihan, DateTime sekarang) {
  final hariIni = pilihan.year == sekarang.year &&
      pilihan.month == sekarang.month &&
      pilihan.day == sekarang.day;
  return hariIni ? sekarang : pilihan;
}

class BuktiBayar {
  final String namaToko;
  final String jenis; // PIUTANG CUSTOMER / HUTANG SUPPLIER
  final String nama;
  final String invoice;
  final DateTime waktu;
  final double nominal;
  final String metode;
  final double total;
  final double dibayarSesudah;
  final double sisaSesudah;
  const BuktiBayar({
    required this.namaToko,
    required this.jenis,
    required this.nama,
    required this.invoice,
    required this.waktu,
    required this.nominal,
    required this.metode,
    required this.total,
    required this.dibayarSesudah,
    required this.sisaSesudah,
  });
}

String _ascii(String s) =>
    s.replaceAll(RegExp(r'[^\x20-\x7E]'), '?');

List<String> _bungkus(String teks, [int lebar = 32]) {
  final kata = _ascii(teks).split(' ');
  final baris = <String>[];
  var kini = '';
  for (final k in kata) {
    if (kini.isEmpty) {
      kini = k;
    } else if (kini.length + 1 + k.length <= lebar) {
      kini = '$kini $k';
    } else {
      baris.add(kini);
      kini = k;
    }
  }
  if (kini.isNotEmpty) baris.add(kini);
  return baris.isEmpty ? [''] : baris;
}

String _kiriKanan(String kiri, String kanan, [int lebar = 32]) {
  final k = _ascii(kiri);
  final r = _ascii(kanan);
  if (k.length + 1 + r.length > lebar) return '$k\n${r.padLeft(lebar)}';
  return k + ' ' * (lebar - k.length - r.length) + r;
}

/// Bytes ESC/POS satu rangkap, kertas 58mm 32 kolom.
List<int> bytesBuktiBayar(BuktiBayar b, String rangkap) {
  final out = <int>[];
  void perintah(List<int> p) => out.addAll(p);
  void teks(String s) => out.addAll(latin1.encode('${_ascii(s)}\n'));
  void tengah(String s) {
    perintah([0x1B, 0x61, 0x01]);
    for (final baris in _bungkus(s)) {
      teks(baris);
    }
    perintah([0x1B, 0x61, 0x00]);
  }

  perintah([0x1B, 0x40]); // init
  perintah([0x1B, 0x45, 0x01]); // bold
  tengah(b.namaToko);
  tengah('BUKTI PEMBAYARAN');
  perintah([0x1B, 0x45, 0x00]);
  tengah(b.jenis);
  tengah(rangkap);
  teks('-' * 32);
  for (final baris in _bungkus('Nama   : ${b.nama}')) {
    teks(baris);
  }
  for (final baris in _bungkus('Faktur : ${b.invoice}')) {
    teks(baris);
  }
  for (final baris in _bungkus(formatWaktuLengkap(b.waktu))) {
    teks(baris);
  }
  teks('-' * 32);
  teks(_kiriKanan('Bayar (${b.metode})', formatRupiah(b.nominal)));
  teks(_kiriKanan('Total', formatRupiah(b.total)));
  teks(_kiriKanan('Dibayar', formatRupiah(b.dibayarSesudah)));
  perintah([0x1B, 0x45, 0x01]);
  teks(_kiriKanan('Sisa', formatRupiah(b.sisaSesudah)));
  tengah(b.sisaSesudah <= 0 ? 'LUNAS' : 'BELUM LUNAS');
  perintah([0x1B, 0x45, 0x00]);
  teks('-' * 32);
  tengah('Terima kasih');
  perintah([0x1B, 0x64, 0x04]); // feed 4
  perintah([0x1D, 0x56, 0x42, 0x00]); // potong sebagian
  return out;
}

/// Cetak 2ply: rangkap 1 pihak lawan, rangkap 2 arsip.
/// Mengembalikan jumlah rangkap yang berhasil terkirim.
Future<int> cetakBuktiBayar2Ply(
  BuktiBayar b, {
  PrinterService? printer,
}) async {
  final service = printer ?? PrinterService();
  if (!await service.isConnected()) return 0;
  var berhasil = 0;
  for (final rangkap in const ['Rangkap 1 - Customer/Supplier', 'Rangkap 2 - Arsip']) {
    if (await service.printBytes(bytesBuktiBayar(b, rangkap))) {
      berhasil++;
    }
    if (berhasil == 1) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
  return berhasil;
}
