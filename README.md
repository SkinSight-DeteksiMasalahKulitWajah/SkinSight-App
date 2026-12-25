# SkinSight

> **Aplikasi pemantau kondisi kulit wajah berbasis Machine Learning**

SkinSight adalah aplikasi mobile yang membantu pengguna mengenali dan memantau kondisi kulit wajah. Foto wajah dianalisis langsung di HP, lalu hasilnya disimpan ke Skin Journey supaya perubahannya bisa dilihat dari minggu ke minggu lewat check-in, grafik, dan timeline.

---

## Tim Pengembang (Kelompok 2 - PBL Semester 5, 2026)
Proyek ini dikembangkan oleh mahasiswa Program Studi Teknik Informatika, Politeknik Negeri Malang:

| Nama | NIM | Peran |
| :--- | :--- | :--- |
| **Moch. Adam Arsyad F.** | 244107020164 | Project Manager |
| **Bintang Pancahaya P.** | 244107020115 | Mobile Developer |
| **Rafazl Radana D.** | 244107020082 | ML Engineer |
| **Muchammad Ibrahim A. A** | 244107020062 | Backend Dev |
| **Anthea Amodia Syaffah A.**| 244107020024 | UI/UX Designer |

**Dosen Pembimbing:**
* Titis Octary Satrio, S.ST., M.MT. (Penjaminan Mutu Perangkat Lunak)
* Muhammad Afif Hendrawan, S.Kom., M.T. (Pembelajaran Mesin)
* Agung Nugroho Pramudhita, S.T., M.T. (Pemrograman Mobile)

---

## Fitur Utama
- **Kuesioner awal**: pertanyaan singkat tentang kondisi dan perawatan kulit sebelum scan pertama.
- **Scan wajah**: foto dari kamera atau galeri, dengan panduan posisi wajah.
- **Deteksi 5 kondisi**: jerawat (Acne), noda bekas jerawat (PIH), lingkar mata (Dark Circle), kemerahan (Redness), dan garis halus (Wrinkle). Jumlah temuan bisa dikoreksi pengguna.
- **Jenis kulit**: diperkirakan dari foto (kering, normal, berminyak, kombinasi) dan bisa dipilih sendiri bila kurang cocok.
- **Skin Journey**: riwayat, grafik, dan timeline perubahan kulit.
- **Check-in mingguan**: kuis singkat dan foto lanjutan untuk mencatat perubahan.
- **Edukasi**: panduan perawatan sesuai temuan dan artikel dengan sumber rujukan.

---

## Teknologi yang Digunakan
* **Aplikasi mobile:** [Flutter](https://flutter.dev/) (Dart)
* **Machine Learning:** YOLO11n untuk deteksi 5 kondisi dan EfficientNet-B0 untuk jenis kulit, dalam format LiteRT / TensorFlow Lite, dijalankan di perangkat
* **Deteksi wajah:** Google ML Kit Face Detection
* **Backend:** FastAPI (Python), SQLAlchemy, Alembic
* **Database, autentikasi, dan penyimpanan foto:** Supabase
* **Dataset:** [Google Drive](https://drive.google.com/drive/folders/1ApXxdt1RROElUlyw7yfVWyMNm6LQxAMP?usp=sharing)

---

## Cara Menjalankan Proyek Secara Lokal

### Prasyarat
1. [Flutter SDK](https://docs.flutter.dev/get-started/install) 3.44 atau lebih baru
2. [Android Studio](https://developer.android.com/studio) atau [VS Code](https://code.visualstudio.com/) dengan ekstensi Flutter dan Dart
3. JDK 17
4. Emulator atau perangkat Android
5. Python 3.12 (hanya untuk backend)

### Aplikasi Mobile
```bash
git clone https://github.com/SkinSight-DeteksiMasalahKulitWajah/SkinSight-App.git
cd SkinSight-App/mobile
flutter pub get
flutter run
```

Analisis foto berjalan di perangkat, jadi aplikasi bisa dipakai tanpa menyalakan backend. Untuk menghubungkannya ke backend lokal, lihat [backend/DEPLOY.md](backend/DEPLOY.md).

Membuat APK:
```bash
flutter build apk --release --split-per-abi
```

### Backend (opsional)
```bash
cd backend
python -m venv .venv
.venv\Scripts\activate        # macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
copy .env.example .env        # macOS/Linux: cp .env.example .env
uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Isi `backend/.env` dengan nilai milikmu sendiri sebelum menjalankan server. Dokumentasi API tersedia di `http://127.0.0.1:8000/docs`.

### Pengujian
```bash
cd mobile
flutter test
```

Pengujian backend yang dijalankan otomatis tercantum di [.github/workflows/backend-ci.yml](.github/workflows/backend-ci.yml).

---

## Keamanan Konfigurasi
- Berkas `.env` diabaikan oleh Git. Repositori hanya memuat `backend/.env.example` yang berisi nilai contoh.
- Kunci Supabase di aplikasi mobile adalah *publishable key*, yaitu kunci yang memang dirancang untuk dipakai di sisi klien. Kunci *service role*, JWT secret, kata sandi database, dan kunci Gemini tidak disimpan di repositori.

---

## Struktur Folder Utama
```text
SkinSight-App/
├── mobile/               # Aplikasi Flutter
│   ├── lib/              # Kode Dart (app, core, features, shared)
│   ├── assets/           # Gambar, font, dan model ML
│   └── test/             # Pengujian aplikasi
├── backend/              # REST API FastAPI
│   ├── app/              # Route, model, schema, dan service
│   ├── alembic/          # Migrasi database
│   ├── models/           # Model ML untuk server
│   └── tests/            # Pengujian backend
├── machine-learning/     # Prototipe Gradio untuk mencoba model
├── docs/                 # Dokumentasi proyek
├── infrastructure/       # Catatan infrastruktur
├── tests/                # Tempat pengujian lintas komponen
└── .github/workflows/    # CI
```

---

## Batasan dan Penafian (Disclaimer)
Aplikasi **SkinSight** dirancang murni sebagai alat bantu edukasi dan pemantauan awal. Analisis yang dihasilkan **bukan** merupakan diagnosis medis, resep klinis, atau pengganti dari anjuran dokter spesialis kulit (Dermatolog). Segala bentuk risiko iritasi atau masalah kulit lanjutan akibat penggunaan produk tetap menjadi tanggung jawab pengguna.

---

## Lisensi
Proyek ini dikembangkan dalam rangka *Project Based Learning (PBL)* Politeknik Negeri Malang Tahun 2026. Semua hak cipta atas laporan dan kode sumber mengikuti kebijakan institusi terkait.
