import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:ud_putra_kasir/core/database/local_database.dart';
import 'package:ud_putra_kasir/core/services/bskr_service.dart';

class BackupBskrPage extends ConsumerStatefulWidget {
  final String app;
  const BackupBskrPage({super.key, required this.app});

  @override
  ConsumerState<BackupBskrPage> createState() => _BackupBskrPageState();
}

class _BackupBskrPageState extends ConsumerState<BackupBskrPage> {
  bool _sibuk = false;

  BskrService get _layanan =>
      BskrService(ref.read(localDatabaseProvider), app: widget.app);

  void _pesan(String teks) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(teks)));
    }
  }

  Future<void> _ekspor() async {
    setState(() => _sibuk = true);
    try {
      final isi = await _layanan.ekspor();
      final dir = await getTemporaryDirectory();
      final nama =
          '${widget.app}-${DateTime.now().toIso8601String().substring(0, 10)}.bskr';
      final file = File('${dir.path}/$nama');
      await file.writeAsString(isi);
      await Share.shareXFiles([XFile(file.path)], text: nama);
    } catch (e) {
      _pesan('Gagal ekspor: $e');
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  Future<void> _impor() async {
    final hasil = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['bskr'],
      withData: true,
    );
    final berkas = hasil?.files.singleOrNull;
    if (berkas == null) return;
    final isi = berkas.bytes != null
        ? utf8.decode(berkas.bytes!)
        : await File(berkas.path!).readAsString();
    final BskrInfo info;
    try {
      info = await _layanan.periksa(isi);
    } on FormatException catch (e) {
      _pesan(e.message);
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Impor .bskr?'),
        content: Text(
          'Aplikasi: ${info.app}\n'
          'Dibuat: ${info.dibuat}\n'
          'Tabel: ${info.jumlahPerTabel.length}\n'
          'Total baris: ${info.totalBaris}\n\n'
          'Data sekarang akan diganti seluruhnya.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal')),
          ElevatedButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Impor')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _sibuk = true);
    try {
      await _layanan.impor(isi);
      _pesan('Impor selesai. Tutup dan buka lagi aplikasi.');
    } catch (e) {
      _pesan('Gagal impor, data tidak berubah: $e');
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup .bskr')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.upload_file_rounded),
            title: const Text('Ekspor .bskr'),
            subtitle: const Text('Satu file, seluruh data aplikasi'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _sibuk ? null : _ekspor,
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Impor .bskr'),
            subtitle: const Text('Ganti seluruh data dari file .bskr'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _sibuk ? null : _impor,
          ),
        ),
        if (_sibuk)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
      ]),
    );
  }
}
