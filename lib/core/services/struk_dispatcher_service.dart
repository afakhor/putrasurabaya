import 'dart:typed_data';
import 'package:share_plus/share_plus.dart';
import 'package:ud_putra_kasir/core/utils/bukti_bayar_thermal.dart';
import 'package:ud_putra_kasir/core/utils/permission_helper.dart';

class StrukDispatcherService {
  
  // ===========================================================================
  // 1. 3-PLAY WHATSAPP (Kirim Gambar ke Owner, Sales, Customer)
  // ===========================================================================
  static Future<void> sendToWhatsApp({
    required Uint8List imageBytes,
    required List<String> phoneNumbers,
  }) async {
    // 1. Konversi bytes ke file yang bisa dishare
    final xFile = XFile.fromData(
      imageBytes,
      mimeType: 'image/png',
      name: 'struk_transaksi_${DateTime.now().millisecondsSinceEpoch}.png',
    );

    // 2. Share ke list nomor
    // Catatan: Share Plus akan membuka dialog sharing sistem Android.
    // User memilih WhatsApp, lalu aplikasi akan meminta memilih chat/kontak.
    // Ini cara paling aman dan stabil di Android modern.
    await Share.shareXFiles(
      [xFile],
      text: "PUTRA SURABAYA: Berikut adalah struk transaksi Anda.",
    );
  }

  // ===========================================================================
  // 2. 2-PLAY THERMAL (Cetak 2x Opsional)
  // ===========================================================================
  static Future<int> printThermal({
    required List<int> bytes,
    required PrinterService printerService,
    int copies = 2,
  }) async {
    if (!await printerService.isConnected()) return 0;
    var berhasil = 0;
    for (int i = 0; i < copies; i++) {
      if (await printerService.printBytes(bytes)) berhasil++;
      if (i < copies - 1) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    return berhasil;
  }

  /// [PRINT-BAYAR-2PLY] Bukti pembayaran dua rangkap.
  static Future<int> printBuktiBayar2Ply(BuktiBayar bukti,
          {PrinterService? printerService}) =>
      cetakBuktiBayar2Ply(bukti, printer: printerService);
}
