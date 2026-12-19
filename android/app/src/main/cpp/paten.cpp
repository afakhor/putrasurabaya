#include <jni.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

namespace {

// SHA-256 ringkas untuk HMAC penanda waktu. Tidak memakai library luar.
struct Sha256 {
  uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                   0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
  uint64_t total = 0;
  uint8_t block[64] = {};
  size_t used = 0;

  static uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

  void compress(const uint8_t* p) {
    static const uint32_t k[64] = {
        0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
        0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
        0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
        0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
        0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
        0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
        0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
        0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};
    uint32_t w[64];
    for (int i = 0; i < 16; i++) {
      w[i] = (uint32_t(p[i * 4]) << 24) | (uint32_t(p[i * 4 + 1]) << 16) |
             (uint32_t(p[i * 4 + 2]) << 8) | uint32_t(p[i * 4 + 3]);
    }
    for (int i = 16; i < 64; i++) {
      uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }
    uint32_t a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],hh=h[7];
    for (int i = 0; i < 64; i++) {
      uint32_t s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      uint32_t ch = (e & f) ^ ((~e) & g);
      uint32_t t1 = hh + s1 + ch + k[i] + w[i];
      uint32_t s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
      uint32_t t2 = s0 + maj;
      hh=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
    }
    h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=hh;
  }

  void update(const uint8_t* data, size_t len) {
    total += len;
    while (len > 0) {
      size_t take = std::min(len, sizeof(block) - used);
      std::memcpy(block + used, data, take);
      used += take;
      data += take;
      len -= take;
      if (used == sizeof(block)) {
        compress(block);
        used = 0;
      }
    }
  }

  std::array<uint8_t, 32> finish() {
    uint64_t bits = total * 8;
    uint8_t pad = 0x80;
    update(&pad, 1);
    uint8_t zero = 0;
    while (used != 56) update(&zero, 1);
    // update() menaikkan total; panjang asli sudah disimpan di bits.
    uint8_t lenBytes[8];
    for (int i = 0; i < 8; i++) lenBytes[i] = uint8_t(bits >> (56 - i * 8));
    // Tulis panjang langsung agar tidak ikut terhitung sebagai data.
    std::memcpy(block + used, lenBytes, 8);
    compress(block);
    std::array<uint8_t, 32> out{};
    for (int i = 0; i < 8; i++) {
      out[i * 4] = uint8_t(h[i] >> 24);
      out[i * 4 + 1] = uint8_t(h[i] >> 16);
      out[i * 4 + 2] = uint8_t(h[i] >> 8);
      out[i * 4 + 3] = uint8_t(h[i]);
    }
    return out;
  }
};

std::array<uint8_t, 32> sha256(const std::string& input) {
  Sha256 s;
  s.update(reinterpret_cast<const uint8_t*>(input.data()), input.size());
  return s.finish();
}

std::array<uint8_t, 32> sha256Bytes(const std::vector<uint8_t>& input) {
  Sha256 s;
  if (!input.empty()) s.update(input.data(), input.size());
  return s.finish();
}

std::string hex(const std::array<uint8_t, 32>& bytes) {
  static const char* digits = "0123456789ABCDEF";
  std::string out;
  out.reserve(64);
  for (uint8_t b : bytes) {
    out.push_back(digits[b >> 4]);
    out.push_back(digits[b & 15]);
  }
  return out;
}

std::string buka(const uint8_t* data, size_t len) {
  std::string out;
  out.reserve(len);
  for (size_t i = 0; i < len; i++) out.push_back(char(data[i] ^ 0x5a));
  return out;
}

std::string garamState() {
  static const uint8_t v[] = {42,41,56,35,119,44,104,119,41,59,54,46,119,99,60,105,107};
  return buka(v, sizeof(v));
}

std::string garamSegel() {
  static const uint8_t v[] = {42,41,56,35,119,41,63,59,54,119,41,59,54,46,119,109,107,59,62};
  return buka(v, sizeof(v));
}

std::string namaBerkas() {
  static const uint8_t v[] = {116,57,110,41,46,59,46,63};
  return buka(v, sizeof(v));
}

std::string jalurStatus() {
  static const uint8_t v[] = {117,42,40,53,57,117,41,63,54,60,117,41,46,59,46,47,41};
  return buka(v, sizeof(v));
}

std::string normalHex(std::string s) {
  std::string out;
  for (char c : s) {
    if (std::isxdigit(static_cast<unsigned char>(c))) {
      out.push_back(char(std::toupper(static_cast<unsigned char>(c))));
    }
  }
  return out;
}

bool samaTetap(const std::string& a, const std::string& b) {
  if (a.size() != b.size()) return false;
  unsigned diff = 0;
  for (size_t i = 0; i < a.size(); i++) diff |= unsigned(a[i] ^ b[i]);
  return diff == 0;
}

std::array<uint8_t, 32> hmac(const std::array<uint8_t, 32>& key,
                             const std::string& message) {
  std::string inner;
  std::string outer;
  inner.reserve(64 + message.size());
  outer.reserve(64 + 32);
  for (int i = 0; i < 64; i++) {
    uint8_t kb = i < 32 ? key[i] : 0;
    inner.push_back(char(kb ^ 0x36));
    outer.push_back(char(kb ^ 0x5c));
  }
  inner += message;
  auto innerHash = sha256(inner);
  outer.append(reinterpret_cast<const char*>(innerHash.data()), innerHash.size());
  return sha256(outer);
}

std::array<uint8_t, 32> kunciTurunan(const std::string& cert,
                                     const std::string& paket,
                                     const std::string& garam) {
  return sha256(cert + "|" + paket + "|" + garam);
}

std::string normalIdBuild(const std::string& mentah) {
  std::string out;
  for (char c : mentah) {
    unsigned char u = static_cast<unsigned char>(c);
    if (std::isalnum(u) || c == '_' || c == '-') {
      out.push_back(c);
    } else if (!out.empty() && out.back() != '-') {
      out.push_back('-');
    }
    if (out.size() >= 64) break;
  }
  while (!out.empty() && (out.front() == '_' || out.front() == '-')) {
    out.erase(out.begin());
  }
  while (!out.empty() && (out.back() == '_' || out.back() == '-')) {
    out.pop_back();
  }
  return out.empty() ? "legacy" : out;
}

bool idLegacy(const std::string& buildId) { return buildId == "legacy"; }

std::string macState(const std::string& cert, const std::string& paket,
                     const std::string& buildId, int64_t awal,
                     int64_t terbesar) {
  auto key = kunciTurunan(cert, paket, garamState());
  std::string pesan = idLegacy(buildId)
      ? "2|" + std::to_string(awal) + "|" + std::to_string(terbesar)
      : "3|" + buildId + "|" + std::to_string(awal) + "|" +
            std::to_string(terbesar);
  return hex(hmac(key, pesan));
}

std::string macSegel(const std::string& cert, const std::string& paket,
                     const std::string& payload) {
  auto key = kunciTurunan(cert, paket, garamSegel());
  return hex(hmac(key, payload));
}

bool adaDebugger() {
  std::ifstream in(jalurStatus());
  std::string line;
  while (std::getline(in, line)) {
    if (line.rfind("TracerPid:", 0) == 0) {
      return std::strtoll(line.c_str() + 10, nullptr, 10) != 0;
    }
  }
  return false;
}

std::string teksJni(JNIEnv* env, jstring value) {
  if (value == nullptr) return "";
  const char* chars = env->GetStringUTFChars(value, nullptr);
  if (chars == nullptr) return "";
  std::string out(chars);
  env->ReleaseStringUTFChars(value, chars);
  return out;
}

bool bersihkanException(JNIEnv* env) {
  if (env->ExceptionCheck()) {
    env->ExceptionClear();
    return true;
  }
  return false;
}

struct InfoAplikasi {
  std::string paket;
  std::string berkasDir;
  std::string cert;
};

bool ambilInfo(JNIEnv* env, jobject context, InfoAplikasi& info) {
  jclass contextClass = env->GetObjectClass(context);
  if (contextClass == nullptr) return false;

  jmethodID getPackageName =
      env->GetMethodID(contextClass, "getPackageName", "()Ljava/lang/String;");
  jmethodID getPackageManager = env->GetMethodID(
      contextClass, "getPackageManager", "()Landroid/content/pm/PackageManager;");
  jmethodID getFilesDir =
      env->GetMethodID(contextClass, "getFilesDir", "()Ljava/io/File;");
  if (!getPackageName || !getPackageManager || !getFilesDir) {
    bersihkanException(env);
    return false;
  }

  auto packageName = static_cast<jstring>(env->CallObjectMethod(context, getPackageName));
  info.paket = teksJni(env, packageName);
  jobject pm = env->CallObjectMethod(context, getPackageManager);
  jobject filesDir = env->CallObjectMethod(context, getFilesDir);
  if (bersihkanException(env) || pm == nullptr || filesDir == nullptr) return false;

  jclass fileClass = env->GetObjectClass(filesDir);
  jmethodID getAbsolutePath =
      env->GetMethodID(fileClass, "getAbsolutePath", "()Ljava/lang/String;");
  if (!getAbsolutePath) {
    bersihkanException(env);
    return false;
  }
  auto path = static_cast<jstring>(env->CallObjectMethod(filesDir, getAbsolutePath));
  info.berkasDir = teksJni(env, path);

  int sdk = 0;
  jclass buildVersion = env->FindClass("android/os/Build$VERSION");
  if (buildVersion != nullptr) {
    jfieldID sdkField = env->GetStaticFieldID(buildVersion, "SDK_INT", "I");
    if (sdkField != nullptr) sdk = env->GetStaticIntField(buildVersion, sdkField);
  }
  bersihkanException(env);

  jclass pmClass = env->GetObjectClass(pm);
  jmethodID getPackageInfo = env->GetMethodID(
      pmClass, "getPackageInfo",
      "(Ljava/lang/String;I)Landroid/content/pm/PackageInfo;");
  if (!getPackageInfo) {
    bersihkanException(env);
    return false;
  }
  const int flags = sdk >= 28 ? 0x08000000 : 0x00000040;
  jobject packageInfo = env->CallObjectMethod(pm, getPackageInfo, packageName, flags);
  if (bersihkanException(env) || packageInfo == nullptr) return false;

  jobjectArray signatures = nullptr;
  jclass packageInfoClass = env->GetObjectClass(packageInfo);
  if (sdk >= 28) {
    jfieldID signingInfoField = env->GetFieldID(
        packageInfoClass, "signingInfo", "Landroid/content/pm/SigningInfo;");
    if (!signingInfoField) {
      bersihkanException(env);
      return false;
    }
    jobject signingInfo = env->GetObjectField(packageInfo, signingInfoField);
    if (signingInfo == nullptr) return false;
    jclass signingInfoClass = env->GetObjectClass(signingInfo);
    jmethodID getSigners = env->GetMethodID(
        signingInfoClass, "getApkContentsSigners",
        "()[Landroid/content/pm/Signature;");
    if (!getSigners) {
      bersihkanException(env);
      return false;
    }
    signatures = static_cast<jobjectArray>(
        env->CallObjectMethod(signingInfo, getSigners));
  } else {
    jfieldID signaturesField = env->GetFieldID(
        packageInfoClass, "signatures", "[Landroid/content/pm/Signature;");
    if (!signaturesField) {
      bersihkanException(env);
      return false;
    }
    signatures = static_cast<jobjectArray>(
        env->GetObjectField(packageInfo, signaturesField));
  }
  if (bersihkanException(env) || signatures == nullptr ||
      env->GetArrayLength(signatures) == 0) {
    return false;
  }

  jobject signature = env->GetObjectArrayElement(signatures, 0);
  if (signature == nullptr) return false;
  jclass signatureClass = env->GetObjectClass(signature);
  jmethodID toByteArray = env->GetMethodID(signatureClass, "toByteArray", "()[B");
  if (!toByteArray) {
    bersihkanException(env);
    return false;
  }
  auto bytes = static_cast<jbyteArray>(env->CallObjectMethod(signature, toByteArray));
  if (bersihkanException(env) || bytes == nullptr) return false;
  jsize len = env->GetArrayLength(bytes);
  std::vector<uint8_t> certBytes(static_cast<size_t>(len));
  env->GetByteArrayRegion(bytes, 0, len,
                          reinterpret_cast<jbyte*>(certBytes.data()));
  info.cert = hex(sha256Bytes(certBytes));
  return !info.paket.empty() && !info.berkasDir.empty() && !info.cert.empty();
}

bool tulisState(const std::string& path, const std::string& cert,
                const std::string& paket, const std::string& buildId,
                int64_t awal, int64_t terbesar) {
  std::string tmp = path + ".tmp";
  {
    std::ofstream out(tmp, std::ios::trunc);
    if (!out) return false;
    if (idLegacy(buildId)) {
      out << "2|" << awal << "|" << terbesar << "|"
          << macState(cert, paket, buildId, awal, terbesar) << "\n";
    } else {
      out << "3|" << buildId << "|" << awal << "|" << terbesar << "|"
          << macState(cert, paket, buildId, awal, terbesar) << "\n";
    }
    out.flush();
    if (!out) return false;
  }
  return std::rename(tmp.c_str(), path.c_str()) == 0;
}

}  // namespace

extern "C" JNIEXPORT jlongArray JNICALL
Java_com_example_iposapk_PatenNative_nativeCek(JNIEnv* env, jobject,
                                               jobject context,
                                               jstring expected,
                                               jlong batasJam,
                                               jlong sekarangMillis,
                                               jlong awalWarisanMillis,
                                               jstring buildIdMentah) {
  const std::string buildId = normalIdBuild(teksJni(env, buildIdMentah));
  int64_t kode = 0;
  int64_t awal = 0;
  int64_t terbesar = 0;
  int64_t sisa = 0;

  InfoAplikasi info;
  if (!ambilInfo(env, context, info)) {
    kode = 4;
  } else {
    std::string harap = normalHex(teksJni(env, expected));
    if (!harap.empty() && !samaTetap(harap, info.cert)) {
      kode = 2;
    } else if (adaDebugger()) {
      kode = 3;
    } else {
      // State native dipisah per build. Legacy memakai berkas lama;
      // build ber-ID memakai suffix hash ID dan HMAC terikat ID itu.
      std::string path = info.berkasDir + "/" + namaBerkas();
      if (!idLegacy(buildId)) {
        path += "." + hex(sha256(buildId)).substr(0, 16);
      }
      std::ifstream in(path);
      bool ada = static_cast<bool>(in);
      bool sah = false;
      if (ada) {
        std::string isi;
        std::getline(in, isi);
        long long a = 0;
        long long t = 0;
        char mac[128] = {};
        char idDiBerkas[65] = {};
        bool formatSah = false;
        if (idLegacy(buildId)) {
          formatSah =
              std::sscanf(isi.c_str(), "2|%lld|%lld|%127s", &a, &t, mac) == 3;
        } else {
          formatSah = std::sscanf(isi.c_str(), "3|%64[^|]|%lld|%lld|%127s",
                                  idDiBerkas, &a, &t, mac) == 4 &&
                      buildId == idDiBerkas;
        }
        if (formatSah && a > 0 && t >= a &&
            samaTetap(macState(info.cert, info.paket, buildId, a, t), mac)) {
          awal = a;
          terbesar = t;
          sah = true;
        }
      }

      if (ada && !sah) {
        kode = 4;
      } else {
        if (!sah) {
          awal = awalWarisanMillis > 0 ? awalWarisanMillis : sekarangMillis;
          terbesar = std::max<int64_t>(awal, sekarangMillis);
        }
        if (awal > sekarangMillis + 60LL * 60LL * 1000LL &&
            awalWarisanMillis <= 0) {
          kode = 5;
        } else {
          int64_t efektif = std::max<int64_t>({sekarangMillis, terbesar, awal});
          terbesar = efektif;
          if (!tulisState(path, info.cert, info.paket, buildId, awal, terbesar)) {
            kode = 4;
          } else {
            int64_t batas = awal + batasJam * 60LL * 60LL * 1000LL;
            sisa = batas - efektif;
            if (sisa <= 0) {
              sisa = 0;
              kode = 1;
            }
          }
        }
      }
    }
  }

  jlongArray out = env->NewLongArray(4);
  jlong values[4] = {kode, awal, terbesar, sisa};
  env->SetLongArrayRegion(out, 0, 4, values);
  return out;
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_example_iposapk_PatenNative_nativeSegel(JNIEnv* env, jobject,
                                                 jobject context,
                                                 jstring payload) {
  InfoAplikasi info;
  if (!ambilInfo(env, context, info)) return nullptr;
  std::string mac = macSegel(info.cert, info.paket, teksJni(env, payload));
  return env->NewStringUTF(mac.c_str());
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_example_iposapk_PatenNative_nativeVerifikasi(JNIEnv* env, jobject,
                                                      jobject context,
                                                      jstring payload,
                                                      jstring mac) {
  InfoAplikasi info;
  if (!ambilInfo(env, context, info)) return JNI_FALSE;
  std::string harap = macSegel(info.cert, info.paket, teksJni(env, payload));
  return samaTetap(harap, normalHex(teksJni(env, mac))) ? JNI_TRUE : JNI_FALSE;
}
