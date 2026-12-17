// [AUTO%] Persen margin & BEP di samping harga. HANYA menampilkan
// persen, tidak pernah mengisi harga otomatis.
//
// Konvensi yang sudah ada di Putra Surabaya (badge EDIT HARGA):
// margin% = (jual - HPP) / jual * 100.
// Konvensi tombol BEP kalkulator: BEP = HPP x 110%.
// Harga di bawah BEP ditandai merah di tampilan.

/// Margin persen dari harga jual. 0 bila HPP/jual belum ada.
double marginPersen(double jual, double hpp) =>
    (hpp <= 0 || jual <= 0) ? 0 : ((jual - hpp) / jual) * 100;

/// Titik impas: HPP x 110%.
double bepDariHpp(double hpp) => hpp * 1.1;

/// true bila harga jual di bawah BEP (dan HPP memang ada).
bool diBawahBep(double jual, double hpp) =>
    hpp > 0 && jual > 0 && jual < bepDariHpp(hpp);

/// Teks persen gaya Indonesia: 17.8 -> "17,8%".
String teksPersen(double persen) =>
    '${persen.toStringAsFixed(1).replaceAll('.', ',')}%';
