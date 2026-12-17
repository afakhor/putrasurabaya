// [DRAFT-KILAT] Parser draft teks tambah/edit barang Putra Surabaya.
// Dicangkok dari draft_kilat.dart kalkulatorwingchun, diperluas # dan tier.
//
// Format draft:
//   Kanal C7570
//   @Putih 12166 btg
//   #10000
//   +12000
//   ++11800
//   +++11500
//   +ikat x10 btg
//   +dus x50 btg = 580000
//   @Hitam 12500 btg
//   #10300
//   +ikat x10 btg
//
// Baris 1 = nama barang. '@' = varian + Jual Umum + satuan dasar.
// '#' = HPP varian di atasnya. '+angka' = Tier 1, '++angka' = Tier 2,
// '+++angka' = Tier 3. '+namaSatuan xIsi satuanDasar [= hargaManual]' =
// satuan tambahan (ops x atau ÷). Parser ini hanya mengurai teks;
// simpan tetap lewat jalur lama (createProductQuick + update baris yang
// sama seperti form manual Kasir Terpadu), bukan jalur simpan kedua.

class DraftSatuanKilat {
  DraftSatuanKilat({
    required this.nama,
    required this.op,
    required this.isi,
    required this.unit,
    this.nominalManual,
  });

  String nama;
  String op; // 'x' atau '÷'
  double isi;
  String unit;
  double? nominalManual;

  /// Berapa satuan dasar dalam 1 satuan ini. x10 -> 10, ÷10 -> 0,1.
  double get faktor => op == '÷' ? (isi == 0 ? 1 : 1 / isi) : isi;
}

class DraftVarianKilat {
  DraftVarianKilat({
    required this.nama,
    required this.harga,
    required this.satuanDasar,
    this.hpp,
    this.tier1,
    this.tier2,
    this.tier3,
    List<DraftSatuanKilat>? satuan,
  }) : satuan = satuan ?? [];

  String nama;
  double harga; // Jual Umum per satuan dasar
  String satuanDasar;
  double? hpp; // dari baris '#'
  double? tier1; // dari baris '+angka'
  double? tier2; // dari baris '++angka'
  double? tier3; // dari baris '+++angka'
  final List<DraftSatuanKilat> satuan;
}

class DraftKilat {
  DraftKilat({required this.nama, List<DraftVarianKilat>? varian})
      : varian = varian ?? [];

  String nama;
  final List<DraftVarianKilat> varian;
}

/// Angka Indonesia: titik ribuan dibuang, koma jadi titik desimal,
/// 'Rp' dan spasi ditoleransi. Contoh: '12.166' -> 12166, '2,5' -> 2.5.
double? angkaKilat(String s) {
  var t = s.trim().replaceAll(RegExp(r'[Rr][Pp]'), '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', '');
  }
  return double.tryParse(t);
}

bool _tokenAngka(String s) =>
    RegExp(r'^(rp)?[\d][\d.,]*$', caseSensitive: false).hasMatch(s);

/// Baris tier murni angka: '+12000', '++ 11.800', '+++Rp11.500'.
bool _murniAngka(String s) => _tokenAngka(s.replaceAll(' ', ''));

DraftKilat parseDraftKilat(String teks) {
  final baris = teks
      .split('\n')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final draft = DraftKilat(nama: '');
  DraftVarianKilat? varianAktif;

  DraftVarianKilat pastikanVarian() {
    if (varianAktif == null) {
      varianAktif = DraftVarianKilat(nama: '', harga: 0, satuanDasar: 'pcs');
      draft.varian.add(varianAktif!);
    }
    return varianAktif!;
  }

  for (final line in baris) {
    if (line.startsWith('@')) {
      final token = line.substring(1).trim().split(RegExp(r'\s+'));
      final idxHarga = token.indexWhere(_tokenAngka);
      String nama;
      double harga;
      String dasar;
      if (idxHarga < 0) {
        nama = token.join(' ');
        harga = 0;
        dasar = 'pcs';
      } else {
        nama = token.sublist(0, idxHarga).join(' ');
        harga = angkaKilat(token[idxHarga]) ?? 0;
        dasar = idxHarga + 1 < token.length ? token[idxHarga + 1] : 'pcs';
      }
      varianAktif = DraftVarianKilat(
        nama: nama,
        harga: harga,
        satuanDasar: dasar.isEmpty ? 'pcs' : dasar,
      );
      draft.varian.add(varianAktif!);
    } else if (line.startsWith('#')) {
      // HPP varian di atasnya: '#10000' atau '# 10.000'.
      final sisa = line.substring(1).trim();
      final token = sisa.split(RegExp(r'\s+'));
      final idx = token.indexWhere(_tokenAngka);
      if (idx >= 0) pastikanVarian().hpp = angkaKilat(token[idx]);
    } else if (line.startsWith('+++')) {
      final sisa = line.substring(3).trim();
      if (_murniAngka(sisa)) pastikanVarian().tier3 = angkaKilat(sisa);
    } else if (line.startsWith('++')) {
      final sisa = line.substring(2).trim();
      if (_murniAngka(sisa)) pastikanVarian().tier2 = angkaKilat(sisa);
    } else if (line.startsWith('+')) {
      final sisa = line.substring(1).trim();
      if (_murniAngka(sisa)) {
        // '+angka' = Tier 1. '+namaSatuan ...' = satuan (di bawah).
        pastikanVarian().tier1 = angkaKilat(sisa);
        continue;
      }
      final v = pastikanVarian();
      final m = RegExp(
        r'^(.+?)\s*([xX×÷/])\s*([\d][\d.,]*)\s*(\S+)?\s*(?:=\s*(.+))?$',
      ).firstMatch(sisa);
      if (m == null) continue;
      final opMentah = m.group(2)!;
      v.satuan.add(
        DraftSatuanKilat(
          nama: m.group(1)!.trim(),
          op: (opMentah == '÷' || opMentah == '/') ? '÷' : 'x',
          isi: angkaKilat(m.group(3)!) ?? 1,
          unit: (m.group(4) ?? v.satuanDasar).trim(),
          nominalManual: m.group(5) == null ? null : angkaKilat(m.group(5)!),
        ),
      );
    } else if (draft.nama.isEmpty && draft.varian.isEmpty) {
      draft.nama = line;
    }
  }
  return draft;
}

String _angkaTeks(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : '$v'.replaceAll('.', ',');

/// Tulis balik draft ke teks (sesudah edit lewat input field di atas
/// baris, atau saat membuka barang lama sebagai draft).
String draftKilatKeTeks(DraftKilat draft) {
  final baris = <String>[draft.nama];
  for (final v in draft.varian) {
    baris.add('@${v.nama} ${_angkaTeks(v.harga)} ${v.satuanDasar}');
    if (v.hpp != null && v.hpp! > 0) baris.add('#${_angkaTeks(v.hpp!)}');
    if (v.tier1 != null && v.tier1! > 0) {
      baris.add('+${_angkaTeks(v.tier1!)}');
    }
    if (v.tier2 != null && v.tier2! > 0) {
      baris.add('++${_angkaTeks(v.tier2!)}');
    }
    if (v.tier3 != null && v.tier3! > 0) {
      baris.add('+++${_angkaTeks(v.tier3!)}');
    }
    for (final s in v.satuan) {
      final manual = s.nominalManual == null
          ? ''
          : ' = ${_angkaTeks(s.nominalManual!)}';
      baris.add('+${s.nama} ${s.op}${_angkaTeks(s.isi)} ${s.unit}$manual');
    }
  }
  return baris.join('\n');
}
