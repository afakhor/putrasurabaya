import 'package:flutter/services.dart'; // Wajib ditambahkan untuk TextInputFormatter
import 'package:intl/intl.dart';

/// ==========================================
/// 1. FORMATTER UNTUK TAMPILAN DATA (DISPLAY)
/// ==========================================

/// Fungsi standar untuk mengubah angka menjadi format Rupiah
String formatRupiah(num nominal) {
  final formatter = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 2, // [RUPIAH] lengkap: titik ribuan + koma sen (,00)
  );
  return formatter.format(nominal);
}

/// Extension opsional agar Bapak bisa memanggil langsung dari angka/variabelnya.
/// Contoh pemakaian: `text: 50000.toRupiah()` atau `tx.total.toRupiah()`
extension RupiahFormatter on num {
  String toRupiah() {
    return NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 2,
    ).format(this);
  }
}

/// ==========================================
/// 2. FORMATTER UNTUK FORM INPUT (REAL-TIME)
/// ==========================================

/// Formatter Kustom untuk TextFormField agar otomatis memformat titik ribuan saat diketik
class RupiahInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    // [RUPIAH] titik ribuan + koma desimal (maksimal 2 angka sen).
    // Ketik 1000000 -> 1.000.000; ketik 1500,5 -> 1.500,5.
    var teks = newValue.text.replaceAll(RegExp(r'[^0-9,]'), '');
    if (teks.isEmpty) return const TextEditingValue(text: '');
    final koma = teks.indexOf(',');
    String bulat;
    String? desimal;
    if (koma >= 0) {
      bulat = teks.substring(0, koma).replaceAll(',', '');
      desimal = teks.substring(koma + 1).replaceAll(',', '');
      if (desimal.length > 2) desimal = desimal.substring(0, 2);
    } else {
      bulat = teks;
    }
    bulat = bulat.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (bulat.isEmpty) bulat = '0';
    final buf = StringBuffer();
    for (var i = 0; i < bulat.length; i++) {
      if (i > 0 && (bulat.length - i) % 3 == 0) buf.write('.');
      buf.write(bulat[i]);
    }
    if (desimal != null) buf.write(',$desimal');
    final hasil = buf.toString();
    return TextEditingValue(
      text: hasil,
      selection: TextSelection.collapsed(offset: hasil.length),
    );
  }
}

/// [RUPIAH] Baca teks kolom uang berformat: "1.000.000,50" -> 1000000.5.
/// Teks polos "1000000" juga tetap terbaca benar.
double parseRupiah(String teks) =>
    double.tryParse(teks.trim().replaceAll('.', '').replaceAll(',', '.')) ?? 0;

/// [RUPIAH] Nilai awal kolom uang, sudah berformat titik/koma.
String teksRupiahInput(num nominal) =>
    nominal <= 0 ? '' : formatRupiah(nominal).substring(3);
