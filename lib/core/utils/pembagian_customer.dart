/// [PEMBAGIAN-CUSTOMER] Logika murni pembagian customer Owner–Salesman.
///
/// Semua customer Sales adalah customer Owner; customer Owner belum
/// tentu customer Sales (boleh belum dibagi). Satu customer satu Sales
/// penanggung jawab. Tambahan Sales menunggu persetujuan Owner.
library;

const String kSumberOwner = 'owner';
const String kSumberSales = 'sales';
const String kPersetujuanAktif = 'aktif';
const String kPersetujuanMenunggu = 'menunggu_owner';
const String kPersetujuanDitolak = 'ditolak';

/// Customer tugas aktif Sales: sudah dibagi ke dia dan disetujui aktif.
/// Customer Sales lain / belum dibagi / menunggu tidak bocor.
bool customerTugasSales({
  required String? assignedSalesId,
  required String statusPersetujuan,
  required String status,
  required String salesId,
}) =>
    assignedSalesId == salesId &&
    statusPersetujuan == kPersetujuanAktif &&
    status.toLowerCase() == 'aktif';

/// Pengajuan customer baru milik Sales itu sendiri (menunggu/ditolak).
bool pengajuanCustomerSales({
  required String? requestedBySalesId,
  required String statusPersetujuan,
  required String salesId,
}) =>
    requestedBySalesId == salesId &&
    (statusPersetujuan == kPersetujuanMenunggu ||
        statusPersetujuan == kPersetujuanDitolak);

/// Boleh dipilih untuk faktur/surat pesanan/tagihan: hanya yang aktif
/// disetujui. Menunggu Owner dan ditolak tidak bisa difaktur.
bool customerBisaDifaktur({
  required String statusPersetujuan,
  required String status,
}) =>
    statusPersetujuan == kPersetujuanAktif &&
    status.toLowerCase() == 'aktif';

String labelPersetujuan(String statusPersetujuan) {
  switch (statusPersetujuan) {
    case kPersetujuanMenunggu:
      return 'Menunggu Owner';
    case kPersetujuanDitolak:
      return 'Ditolak Owner';
    default:
      return 'Aktif';
  }
}

/// Normalisasi nomor HP/WA untuk cek dobel: hanya digit, awalan 62
/// disamakan ke 0.
String normalisasiNomor(String? nomor) {
  var d = (nomor ?? '').replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('62')) d = '0${d.substring(2)}';
  return d;
}

String normalisasiNama(String nama) =>
    nama.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Dobel bila nama sama persis (ternormalisasi) atau nomor HP/WA sama.
bool customerDobel({
  required String namaBaru,
  String? nomorBaru,
  required String namaLama,
  String? phoneLama,
  String? waLama,
}) {
  if (normalisasiNama(namaBaru) == normalisasiNama(namaLama)) return true;
  final baru = normalisasiNomor(nomorBaru);
  if (baru.isEmpty) return false;
  return baru == normalisasiNomor(phoneLama) ||
      baru == normalisasiNomor(waLama);
}

/// Aksi riwayat dari perpindahan penanggung jawab.
String aksiPembagian(String? dari, String? ke) {
  if (dari == null && ke != null) return 'bagi';
  if (dari != null && ke == null) return 'tarik';
  return 'pindah';
}

/// [TB-LEVEL] Label customer yang terlihat. Nilai tierHarga yang
/// tersimpan TIDAK diubah ('Umum', 'Tier1 - Member', dst) karena
/// pemilihan harga membaca teks itu; yang diganti hanya tampilannya:
/// Normal = TB Level 3, Tier 1 = TB Level 2, Tier 2 = TB Level 1,
/// Tier 3 = TB Top Level.
String labelTierTb(String tierHarga) {
  final t = tierHarga.toLowerCase();
  if (t.contains('tier3') || t.contains('tier 3')) return 'TB Top Level';
  if (t.contains('tier2') || t.contains('tier 2')) return 'TB Level 1';
  if (t.contains('tier1') || t.contains('tier 1')) return 'TB Level 2';
  return 'TB Level 3';
}

/// Label harga per tingkat: 0 normal, 1/2/3 tier.
String labelHargaTb(int tingkat) => switch (tingkat) {
      1 => 'TB Level 2',
      2 => 'TB Level 1',
      3 => 'TB Top Level',
      _ => 'TB Level 3',
    };
