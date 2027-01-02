import 'package:ud_putra_kasir/core/database/local_database.dart';

/// [RUANG-SALESMAN] Batas tetap Owner vs Salesman.
///
/// File ini adalah sumber aturan ruang Salesman. Izin lama di tabel user
/// tidak boleh membuka pintu belakang: diskon, void, ubah harga, stok,
/// HPP, laba, dan dashboard Owner tetap bukan hak Salesman.
class SalesmanPolicy {
  static bool isOwnerRole(String role) {
    final r = role.trim().toLowerCase();
    return r == 'owner' || r == 'superuser';
  }

  static bool isSalesmanRole(String role) =>
      role.trim().toLowerCase() == 'salesman';

  static bool isSupportedRole(String role) =>
      isOwnerRole(role) || isSalesmanRole(role);

  static bool can(UserData user, String permission) {
    if (isOwnerRole(user.role)) return true;
    if (!isSalesmanRole(user.role)) return false;

    switch (permission) {
      case 'canCreateCustomer':
        // Artinya mengajukan customer baru, bukan mengaktifkan sendiri.
        return user.canCreateCustomer;
      case 'canCollectPayment':
        return user.canCollectPayment;
      case 'canProcessReturn':
        // Artinya mengajukan retur, bukan memutuskan retur final.
        return user.canProcessReturn;
      case 'canEditSalesOrderAfterSave':
      case 'canSendSalesInvoice':
      case 'canAddProduct':
      case 'canEditProduct':
      case 'canOverridePrice':
      case 'canGiveDiscount':
      case 'canVoidTransaction':
      case 'canManageStock':
      case 'canDeleteTransaction':
      case 'canEditHpp':
      case 'canViewProfit':
      case 'canViewDashboardBos':
        return false;
      default:
        return false;
    }
  }

  static const List<String> hak = [
    'Login memakai nama dan passkey miliknya sendiri.',
    'Melihat dashboard tugasnya: faktur, omset dirinya, piutang jatuh tempo, pengajuan, dan status sinkron.',
    'Melihat katalog, harga jual sesuai tier customer, dan stok tampil.',
    'Melihat customer yang menjadi tanggung jawabnya.',
    'Membuat faktur hanya untuk customer tugas aktif, tanpa form customer baru di faktur.',
    'Faktur tersimpan sebagai draft Menunggu Owner; sesudah simpan tidak bisa edit, hanya melihat status.',
    'Katalog barang hanya bisa dilihat, tidak bisa tambah atau edit barang.',
    'Melihat riwayat faktur dan piutang customer tugasnya.',
    'Menerima pembayaran tunai/transfer bila diizinkan Owner, termasuk pembayaran sebagian.',
    'Mengajukan diskon, void, retur, customer baru, update customer, naik tier, tempo, dan plafon.',
    'Mencatat kunjungan, janji bayar, dan catatan customer.',
    'Bekerja offline dan melihat status sinkron.',
    'Logout dan mengganti passkey sendiri; reset passkey tetap oleh Owner.',
  ];

  static const List<String> kewajiban = [
    'Menjaga passkey dan tidak memakai akun Salesman lain.',
    'Sinkron sebelum berangkat dan setelah kembali bila ada internet.',
    'Menginput customer, barang, qty, harga, dan pembayaran dengan benar.',
    'Tidak menjanjikan diskon, tempo, plafon, atau stok melebihi kewenangan.',
    'Customer baru dan update identitas customer menunggu persetujuan Owner.',
    'Semua faktur sales Draft Menunggu Owner; stok belum keluar dan piutang belum lahir sampai Owner tap Kirim.',
    'Keputusan kirim atau tidak kirim ada di Owner; waktu Owner tap Kirim menjadi waktu faktur.',
    'Absen kunjungan dengan GPS Camera: lokasi dan waktu tidak bisa diedit, fake GPS ditolak.',
    'Customer blacklist, piutang telat berat, atau plafon penuh tidak diberi tempo baru tanpa Owner.',
    'Pembayaran dicatat pada hari yang sama, bukti transfer disimpan, dan uang tunai disetor sesuai aturan toko.',
    'Menagih piutang jatuh tempo dan mencatat janji bayar.',
    'Memeriksa customer dobel sebelum mengajukan customer baru.',
    'Retur dicatat kondisi dan fotonya; keputusan retur tetap Owner.',
    'Tidak mengedit, menghapus, atau memundurkan tanggal faktur final; koreksi melalui pengajuan.',
    'Tidak memakai data customer untuk jualan pribadi atau membagikannya ke pihak lain.',
    'Melaporkan HP hilang, passkey bocor, selisih uang, atau stok tidak cocok.',
    'Logout bila HP dipakai bergantian.',
  ];

  static const List<String> otoritasOwner = [
    'Semua data customer dan penugasan customer.',
    'Persetujuan customer baru dan update identitas customer.',
    'Pindah customer ke Salesman lain.',
    'Harga resmi, tier, tempo, plafon, dan blacklist.',
    'Persetujuan diskon, void, dan retur final.',
    'Stok, opname, kulak, supplier, dan hutang supplier.',
    'HPP, margin, laba, laporan Owner, dan tutup buku.',
    'User, izin, passkey, dan status Salesman.',
    'Edit faktur sales, keputusan Kirim/Tidak Kirim, dan waktu faktur saat Kirim.',
    'Tambah dan edit barang di katalog.',
  ];
}
