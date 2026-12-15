# Alur Aplikasi SkinSight (Page 1 sampai Akhir) & Daftar File Terkait

Dokumen ini merangkum alur aplikasi **SkinSight** secara berurutan dari halaman pembuka hingga halaman pengaturan/pendukung, lengkap dengan daftar file **Frontend (Flutter)**, **Backend (FastAPI)**, dan **AI/ML** yang digunakan pada setiap alur.

---

## 0. Inisialisasi & Splash Screen (Startup)
* **Alur:** Saat aplikasi dibuka, sistem memuat preferensi font, mengecek sesi login tersimpan (`AuthSession`), menginisialisasi **Supabase**, serta menyambungkan **CloudSync** (profil, riwayat scan, journey, notifikasi). Jika sesi Supabase masih aktif → langsung ke `/home`. Jika belum login → masuk ke halaman awal (`/`).
* **File yang dipakai:**
  * Entry point: `mobile/lib/main.dart`
  * Bootstrap & init Supabase/Sync: `mobile/lib/app/skin_sight_bootstrap.dart`
  * Tampilan Splash: `mobile/lib/app/skin_sight_splash_screen.dart`
  * Router & Provider utama: `mobile/lib/app/skin_sight_app.dart`
  * Sinkronisasi & Sesi: `mobile/lib/core/api/cloud_sync.dart`, `mobile/lib/features/auth/models/auth_session.dart`

---

## 1. Halaman Pembuka / Landing (`/` — `SkinStartPage`)
* **Alur:** Menampilkan tampilan pembuka (di HP berupa layar hero penuh `OnboardingHero`; di layar lebar/tablet berupa etalase `SkinShowcase`). User menekan tombol **Mulai** atau **Masuk** → diarahkan ke `/login`.
* **File yang dipakai:**
  * Halaman utama: `mobile/lib/features/start/presentation/skin_start_page.dart`
  * Widget tampilan:
    * `mobile/lib/features/onboarding/presentation/widgets/onboarding_hero.dart`
    * `mobile/lib/shared/widgets/skin_showcase.dart`
    * `mobile/lib/shared/widgets/slide_to_start_button.dart`

---

## 2. Halaman Login & Register (`/login`, `/register` — `SkinLoginPage`)
* **Alur:** User bisa **Masuk** (email + password), **Daftar** (nama + email + password), atau **Lanjut dengan Google**. Setelah autentikasi sukses di Supabase, data profil disinkronkan (`CloudSync.instance.refresh()`). Jika user baru / belum selesai onboarding → diarahkan ke `/onboarding`; jika sudah → langsung ke `/home`.
* **File yang dipakai:**
  * UI Login/Register: `mobile/lib/features/auth/presentation/skin_login_page.dart`
  * Layanan Auth (Supabase / Fake fallback): `mobile/lib/features/auth/data/auth_service.dart`
  * Manajemen Sesi: `mobile/lib/features/auth/models/auth_session.dart`
  * Backend terkait (Verifikasi JWT & Profil):
    * `backend/app/core/security.py`
    * `backend/app/api/routes/users.py`

---

## 3. Halaman Onboarding (`/onboarding` — `SkinOnboardingPage`)
* **Alur:** Menampilkan 3 slide pengenalan fitur (*Analisis Visual*, *Skin Journey*, *Check-in Mingguan*). User bisa tekan **Lewati** atau geser sampai slide terakhir → status onboarding ditandai selesai dan masuk ke `/home`.
* **File yang dipakai:**
  * UI Onboarding: `mobile/lib/features/onboarding/presentation/skin_onboarding_page.dart`
  * Aset gambar: `mobile/lib/core/app_assets.dart`

---

## 4. Halaman Utama / Dashboard (`/home` — `SkinHomePage`)
* **Alur:** Menjadi wadah utama dengan **Bottom Navigation Bar** (`IndexedStack`) berisi 3 tab utama (**Home**, **Edukasi**, **Profil**) ditambah tombol **Pindai (Scan)** di tengah dan tombol **Perjalanan (Journey)**. Di tab Home terdapat ringkasan kondisi kulit, aktivitas terbaru, shortcut check-in, notifikasi, dan *interactive coach-mark tutorial* saat pertama kali membuka aplikasi.
* **File yang dipakai:**
  * Halaman Home: `mobile/lib/features/home/presentation/skin_home_page.dart`
  * Bottom Navigation Bar: `mobile/lib/shared/widgets/navigation/skin_bottom_nav.dart`
  * Shortcut Check-in: `mobile/lib/features/checkin/presentation/widgets/skin_checkin_shortcut.dart`
  * Tutorial / Coach Marks:
    * `mobile/lib/features/tutorial/presentation/home_tutorial.dart`
    * `mobile/lib/features/tutorial/presentation/skin_coach_marks.dart`
    * `mobile/lib/features/tutorial/data/skin_tutorial_store.dart`

---

## 5. Alur Pindai Wajah (Scan) — Inti Fitur AI
Saat user menekan tombol **Pindai (tengah)** di Bottom Nav:

### 5a. Kuesioner & Persetujuan (`SkinQuizPage`)
* **Alur:** Jika user belum pernah mengisi kuesioner kulit & belum menyetujui *consent* kamera/data, sistem mengarahkan ke halaman kuesioner terlebih dahulu. Setelah selesai → lanjut ke halaman kamera (`SkinScanPage`).
* **File yang dipakai:**
  * UI Kuesioner: `mobile/lib/features/scan/presentation/skin_quiz_page.dart`
  * Backend Kuesioner: `backend/app/api/routes/quiz.py`, `backend/app/models/quiz.py`

### 5b. Kamera & Deteksi Wajah (`SkinScanPage` / `SkinInitialScanPage`)
* **Alur:** Membuka kamera dengan panduan posisi wajah real-time (*live face guide*) dan fitur **Face Lock** (memastikan wajah yang dipindai konsisten milik pengguna yang sama). Setelah foto diambil, aplikasi menjalankan analisis AI **on-device (TFLite)** + analisis warna lesi & kemerahan, serta menyinkronkan ke backend/Supabase Storage.
* **File yang dipakai:**
  * UI Kamera Scan:
    * `mobile/lib/features/scan/presentation/skin_scan_page.dart`
    * `mobile/lib/features/scan/presentation/skin_initial_scan_page.dart`
  * Overlay Kamera & Loading:
    * `mobile/lib/shared/widgets/skin_face_detection_overlay.dart`
    * `mobile/lib/shared/widgets/skin_analyzing_overlay.dart`
  * AI On-Device & Face Guide/Lock:
    * `mobile/lib/features/scan/data/skin_on_device_analyzer.dart`
    * `mobile/lib/features/scan/data/skin_live_face_guide.dart`
    * `mobile/lib/features/scan/data/face_lock.dart`
    * `mobile/lib/features/scan/data/face_identity.dart`
  * Analisis Warna Kulit/Lesi/Kemerahan:
    * `mobile/lib/features/scan/data/lesion_color_analyzer.dart`
    * `mobile/lib/features/scan/data/redness_color_analyzer.dart`
    * `mobile/lib/features/scan/data/skin_color.dart`
  * Backend Scan, ML & Storage:
    * `backend/app/api/routes/scan.py`
    * `backend/app/services/ml_service.py`
    * `backend/app/services/storage_service.py`
    * Model TFLite: `backend/models/all_conditions_detect_float32.tflite`

### 5c. Halaman Hasil Analisis (`/result` — `SkinResultPage`)
* **Alur:** Menampilkan foto hasil scan beserta bounding box/deteksi kondisi kulit, skor/tingkat keparahan, penjelasan edukasi kondisi yang terdeteksi, serta tombol menuju rekomendasi perawatan/edukasi dan simpan ke *Skin Journey*.
* **File yang dipakai:**
  * UI Hasil:
    * `mobile/lib/features/scan/presentation/skin_result_page.dart`
    * `mobile/lib/features/scan/presentation/widgets/skin_analysis_view.dart`
  * Model Data Analisis: `mobile/lib/features/scan/models/skin_analysis.dart`
  * Layar Edukasi Hasil & Rekomendasi AI/LLM:
    * `mobile/lib/features/education/presentation/education_result_screen.dart`
    * `mobile/lib/features/education/data/recommendation_service.dart`
  * Backend Rekomendasi & LLM:
    * `backend/app/api/routes/recommendation.py`
    * `backend/app/services/recommendation.py`
    * `backend/app/services/llm_service.py`

---

## 6. Halaman Edukasi & Katalog (`/education`, `/catalog` — `SkinEducationPage`)
* **Alur:** Menampilkan artikel edukasi kesehatan kulit, referensi medis (termasuk bagian Halodoc), dan katalog informasi kondisi kulit/perawatan.
* **File yang dipakai:**
  * UI Edukasi & Katalog:
    * `mobile/lib/features/education/presentation/skin_education_page.dart`
    * `mobile/lib/features/education/presentation/skin_catalog_page.dart`
  * Widget Artikel & Halodoc:
    * `mobile/lib/features/education/presentation/widgets/skin_article_widgets.dart`
    * `mobile/lib/features/education/presentation/widgets/halodoc_education_section.dart`
  * Data Edukasi:
    * `mobile/lib/features/education/data/skin_education_content.dart`
    * `mobile/lib/features/education/data/halodoc_education.dart`
  * Backend Edukasi & Katalog:
    * `backend/app/api/routes/education.py`
    * `backend/app/api/routes/catalog.py`

---

## 7. Halaman Perjalanan Kulit, Progres & Check-in (`/journeys`)
* **Alur:**
  1. **Daftar Journey (`SkinJourneysPage`):** User melihat daftar perjalanan perawatan kulitnya atau membuat journey baru.
  2. **Progres & Timeline (`SkinProgressPage`):** Menampilkan grafik/timeline perkembangan kulit dari minggu ke minggu berdasarkan hasil scan & check-in.
  3. **Galeri Foto Journey (`SkinJourneyPhotosPage`):** Perbandingan foto pemantauan dari waktu ke waktu.
  4. **Check-in Rutin (`SkinCheckinPage` & `SkinCheckinQuizPage`):** User mengisi kuesioner singkat kondisi kulit harian/mingguan dan mengunggah foto pemantauan.
* **File yang dipakai:**
  * UI Journey & Foto:
    * `mobile/lib/features/journeys/presentation/skin_journeys_page.dart`
    * `mobile/lib/features/journeys/presentation/skin_journey_photos_page.dart`
  * State Store Journey: `mobile/lib/features/journeys/data/skin_journey_store.dart`
  * UI & Engine Timeline Progres:
    * `mobile/lib/features/progress/presentation/skin_progress_page.dart`
    * `mobile/lib/features/progress/domain/skin_timeline_engine.dart`
    * `mobile/lib/features/progress/domain/skin_timeline_policy.dart`
  * UI Check-in:
    * `mobile/lib/features/checkin/presentation/skin_checkin_page.dart`
    * `mobile/lib/features/checkin/presentation/skin_checkin_quiz_page.dart`
  * Backend Journey:
    * `backend/app/api/routes/journeys.py`
    * `backend/app/models/journey.py`

---

## 8. Halaman Riwayat (`/history`) & Notifikasi (`/notifications`)
* **Alur:**
  * **Riwayat (`SkinHistoryPage`):** Menampilkan seluruh arsip hasil scan kulit sebelumnya; bisa diklik untuk melihat ulang detail hasilnya.
  * **Notifikasi (`SkinNotificationsPage`):** Menampilkan pengingat check-in rutin dan pembaruan aktivitas kulit.
* **File yang dipakai:**
  * Riwayat:
    * `mobile/lib/features/history/presentation/skin_history_page.dart`
    * `mobile/lib/features/history/data/skin_history_repository.dart`
  * Notifikasi:
    * `mobile/lib/features/notifications/presentation/skin_notifications_page.dart`
    * `mobile/lib/features/notifications/data/skin_notification_center.dart`

---

## 9. Halaman Profil, Akun, Pengaturan & Pendukung (Akhir)
Dari tab **Profil** (`/profile`), user bisa mengakses seluruh halaman pengaturan dan informasi:
* **Profil Utama (`/profile`):** Ringkasan user, menu navigasi ke Akun, Pengaturan, Bantuan, Tentang, Legal, dan tombol **Keluar (Logout)**.
  * File: `mobile/lib/features/profile/presentation/skin_profile_page.dart`, `mobile/lib/features/profile/models/profile_data.dart`
* **Edit Akun (`/account`):** Ubah nama, email/data profil pengguna.
  * File: `mobile/lib/features/profile/presentation/skin_account_page.dart`
* **Pengaturan (`/settings`):** Pengaturan ukuran teks/font (`SkinFontSettings`), ulangi tutorial, dll.
  * File: `mobile/lib/features/settings/presentation/skin_settings_page.dart`, `mobile/lib/core/settings/font_settings.dart`
* **Bantuan (`/help`), Tentang (`/about`), Kebijakan Privasi & Ketentuan (`/privacy`, `/terms`):**
  * File:
    * `mobile/lib/features/support/presentation/skin_help_page.dart`
    * `mobile/lib/features/about/presentation/skin_about_page.dart`
    * `mobile/lib/features/legal/presentation/skin_legal_pages.dart`

---

## Ringkasan Komunikasi Data (Arsitektur)
* **Frontend → Backend API (FastAPI):**
  * `mobile/lib/core/api/api_client.dart` → `backend/app/api/api.py` & `backend/app/main.py`
* **Frontend → Supabase langsung (Auth, Database, Storage):**
  * `mobile/lib/core/api/supabase_direct.dart` & `mobile/lib/core/api/cloud_storage.dart`
* **Cache Offline Lokal:**
  * `mobile/lib/core/cache/local_cache.dart`
