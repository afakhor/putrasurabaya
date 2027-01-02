import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/utils/bukti_bayar_thermal.dart';

/// [GPS-CAMERA] Absen kunjungan salesman. Tanpa radius: jarak
/// berapa pun diterima. Kamera langsung, bukan galeri. Fake GPS
/// (mock location) ditolak, waktu dari fix GPS satelit (jam HP
/// diabaikan), alamat reverse geocode dibakar ke watermark dan
/// disegel HMAC. Tidak ada field edit waktu/lokasi/alamat.
/// Batas jujur: HP root bisa mengakali deteksi mock, foto layar
/// tidak bisa dicegah mutlak; editan foto ketahuan segelnya.
const _kunciSegelAbsen = 'babe-info-gps-absen-putra-surabaya-v1';

String hashFotoAbsen(List<int> bytes) => sha256.convert(bytes).toString();

String segelAbsen({
  required String hashFoto,
  required String customerId,
  required String salesId,
  required double latitude,
  required double longitude,
  required String alamat,
  required DateTime waktuGps,
}) {
  final isi = '$hashFoto|$customerId|$salesId|'
      '${latitude.toStringAsFixed(6)}|${longitude.toStringAsFixed(6)}|'
      '$alamat|${waktuGps.toUtc().toIso8601String()}';
  return Hmac(sha256, utf8.encode(_kunciSegelAbsen))
      .convert(utf8.encode(isi))
      .toString();
}

bool segelAbsenCocok(KunjunganAbsenData a, List<int> bytesFoto) {
  final hash = hashFotoAbsen(bytesFoto);
  if (hash != a.hashFoto) return false;
  return segelAbsen(
        hashFoto: hash,
        customerId: a.customerId,
        salesId: a.salesId,
        latitude: a.latitude,
        longitude: a.longitude,
        alamat: a.alamat,
        waktuGps: a.waktuGps,
      ) ==
      a.segel;
}

double _jarakMeter(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  final dLat = (lat2 - lat1) * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180) *
          math.cos(lat2 * math.pi / 180) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

String _tglJam(DateTime t) =>
    '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year} '
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

Future<Position?> _posisiAsli(BuildContext context) async {
  final izin = await Permission.locationWhenInUse.request();
  if (!izin.isGranted) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Izin lokasi wajib untuk absen kunjungan.')));
    }
    return null;
  }
  if (!await Geolocator.isLocationServiceEnabled()) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('GPS mati. Nyalakan GPS dulu.')));
    }
    return null;
  }
  final pos = await Geolocator.getCurrentPosition(
    locationSettings:
        const LocationSettings(accuracy: LocationAccuracy.high),
  );
  if (pos.isMocked) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Theme.of(ctx).colorScheme.surface,
          title: const Text('⛔ FAKE GPS'),
          content: const Text(
              'Lokasi palsu terdeteksi. Matikan aplikasi fake GPS, absen ditolak.'),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK')),
          ],
        ),
      );
    }
    return null;
  }
  return pos;
}

/// Jepret absen. Mengembalikan baris tersimpan, null bila batal/gagal.
Future<KunjunganAbsenData?> absenKunjunganGps(
  BuildContext context, {
  required LocalDatabase db,
  required CustomerData toko,
  required UserData user,
}) async {
  // Retensi 90 hari: foto + baris lama dibersihkan.
  final batas = DateTime.now().subtract(const Duration(days: 90));
  final lama = await (db.select(db.kunjunganAbsens)
        ..where((t) => t.createdAt.isSmallerThanValue(batas)))
      .get();
  for (final a in lama) {
    try {
      await File(a.fotoPath).delete();
    } catch (_) {}
    await (db.delete(db.kunjunganAbsens)..where((t) => t.id.equals(a.id)))
        .go();
  }

  final sebelum = await _posisiAsli(context);
  if (sebelum == null) return null;

  final picker = ImagePicker();
  final foto = await picker.pickImage(
    source: ImageSource.camera,
    maxWidth: 1280,
    imageQuality: 80,
  );
  if (foto == null) return null;

  // Posisi sesudah jepret: waktu fix satelit inilah yang dipakai,
  // jam HP tidak dipakai sama sekali.
  if (!context.mounted) return null;
  final pos = await _posisiAsli(context);
  if (pos == null) return null;
  final waktuGps = pos.timestamp.toLocal();

  var alamat = '';
  try {
    final marks = await placemarkFromCoordinates(pos.latitude, pos.longitude);
    if (marks.isNotEmpty) {
      final m = marks.first;
      alamat = [
        m.street,
        m.subLocality,
        m.locality,
        m.subAdministrativeArea,
        m.administrativeArea,
      ].where((e) => e != null && e.isNotEmpty).join(', ');
    }
  } catch (_) {}
  if (alamat.isEmpty) {
    alamat =
        '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
  }

  // Lompatan tidak wajar dari absen sebelumnya ditandai, bukan ditolak.
  String? catatan;
  final terakhir = await (db.select(db.kunjunganAbsens)
        ..where((t) => t.salesId.equals(user.id))
        ..orderBy([(t) => OrderingTerm.desc(t.waktuGps)])
        ..limit(1))
      .getSingleOrNull();
  if (terakhir != null) {
    final jarak = _jarakMeter(terakhir.latitude, terakhir.longitude,
        pos.latitude, pos.longitude);
    final jam =
        waktuGps.difference(terakhir.waktuGps).inSeconds.abs() / 3600.0;
    if (jam > 0 && jarak / 1000 / jam > 120) {
      catatan = 'Lompatan lokasi tidak wajar';
    }
  }

  // Watermark dibakar ke piksel foto.
  final mentah = await foto.readAsBytes();
  var gambar = img.decodeImage(mentah);
  if (gambar == null) return null;
  if (gambar.width > 1024) {
    gambar = img.copyResize(gambar, width: 1024);
  }
  final baris = <String>[
    'ABSEN KUNJUNGAN',
    '${user.name} · ${toko.name}',
    _tglJam(waktuGps),
    alamat,
    '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)} · akurasi ${pos.accuracy.round()} m',
  ];
  const tinggiBaris = 30;
  final tinggiKotak = baris.length * tinggiBaris + 16;
  img.fillRect(gambar,
      x1: 0,
      y1: gambar.height - tinggiKotak,
      x2: gambar.width,
      y2: gambar.height,
      color: img.ColorRgba8(0, 0, 0, 190));
  for (var i = 0; i < baris.length; i++) {
    img.drawString(gambar, baris[i],
        font: img.arial24,
        x: 12,
        y: gambar.height - tinggiKotak + 8 + i * tinggiBaris,
        color: img.ColorRgb8(255, 255, 255));
  }
  var bytes = img.encodeJpg(gambar, quality: 65);
  var kualitas = 55;
  while (bytes.length > 300 * 1024 && kualitas >= 35) {
    bytes = img.encodeJpg(gambar, quality: kualitas);
    kualitas -= 10;
  }

  final dir = await getApplicationDocumentsDirectory();
  final folder = Directory('${dir.path}/absen_kunjungan');
  await folder.create(recursive: true);
  final id = 'ABS-${DateTime.now().microsecondsSinceEpoch}';
  final path = '${folder.path}/$id.jpg';
  await File(path).writeAsBytes(bytes, flush: true);

  final hash = hashFotoAbsen(bytes);
  final segel = segelAbsen(
    hashFoto: hash,
    customerId: toko.id,
    salesId: user.id,
    latitude: pos.latitude,
    longitude: pos.longitude,
    alamat: alamat,
    waktuGps: waktuGps,
  );
  final row = KunjunganAbsensCompanion.insert(
    id: id,
    customerId: toko.id,
    customerName: Value(toko.name),
    salesId: Value(user.id),
    salesName: Value(user.name),
    fotoPath: Value(path),
    latitude: Value(pos.latitude),
    longitude: Value(pos.longitude),
    akurasi: Value(pos.accuracy),
    alamat: Value(alamat),
    waktuGps: waktuGps,
    segel: Value(segel),
    hashFoto: Value(hash),
    catatan: Value(catatan),
  );
  await db.into(db.kunjunganAbsens).insert(row);
  // [LOG-AKTIVITAS] Absen GPS + kunjungan selesai ke LOG AUDIT.
  await db.auditLogDao.catat(
    userId: user.id,
    userRole: 'salesman',
    aksi: 'ABSEN_GPS',
    judul: 'Salesman ${user.name} absen GPS ${toko.name}',
    deskripsi:
        '${formatWaktuLengkap(waktuGps)} · $alamat · ${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}',
    referensi: id,
  );
  await db.auditLogDao.catat(
    userId: user.id,
    userRole: 'salesman',
    aksi: 'KUNJUNGAN_SELESAI',
    judul: 'Kunjungan selesai ${toko.name}',
    deskripsi: 'Salesman ${user.name} · ${formatWaktuLengkap(waktuGps)}',
    referensi: id,
  );
  return (db.select(db.kunjunganAbsens)..where((t) => t.id.equals(id)))
      .getSingle();
}

/// Bukti absen untuk owner/sales: foto + verifikasi segel.
/// Foto diubah / hilang = papan merah FOTO DIUBAH.
class BuktiAbsenSheet extends StatelessWidget {
  final KunjunganAbsenData absen;
  const BuktiAbsenSheet({super.key, required this.absen});

  @override
  Widget build(BuildContext context) {
    final file = File(absen.fotoPath);
    return FutureBuilder<bool>(
      future: () async {
        if (!await file.exists()) return false;
        return segelAbsenCocok(absen, await file.readAsBytes());
      }(),
      builder: (context, snap) {
        final cocok = snap.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (cocok == false)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                color: Colors.red,
                child: const Text('FOTO DIUBAH',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.white,
                        fontFamily: 'Poppins',
                        fontWeight: FontWeight.w900)),
              ),
            if (cocok == true)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text('✓ Segel cocok',
                    style: TextStyle(
                        color: Colors.green,
                        fontFamily: 'Poppins',
                        fontWeight: FontWeight.w900)),
              ),
            if (file.existsSync())
              Image.file(file, fit: BoxFit.contain)
            else
              const Text('Foto tidak ada di HP ini.'),
            const SizedBox(height: 8),
            Text('${absen.salesName} · ${absen.customerName}',
                style: const TextStyle(
                    fontFamily: 'Poppins', fontWeight: FontWeight.w800)),
            Text(_tglJam(absen.waktuGps),
                style: const TextStyle(fontFamily: 'Poppins')),
            Text(absen.alamat,
                style: const TextStyle(fontFamily: 'Poppins')),
            Text(
                '${absen.latitude.toStringAsFixed(6)}, ${absen.longitude.toStringAsFixed(6)} · akurasi ${absen.akurasi.round()} m',
                style: const TextStyle(fontFamily: 'Poppins')),
            if (absen.catatan != null)
              Text('⚠ ${absen.catatan}',
                  style: const TextStyle(
                      fontFamily: 'Poppins', color: Colors.red)),
          ],
        );
      },
    );
  }
}
