-- Initial Schema for SkinSight Backend Database (PostgreSQL / Supabase)
-- Dapat dijalankan langsung di Supabase SQL Editor jika tidak memakai CLI Alembic

-- 1. Profiles (Sinkron dengan auth.users)
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email VARCHAR(255) UNIQUE NOT NULL,
    full_name VARCHAR(255),
    gender VARCHAR(20),
    birth_date DATE,
    dominant_skin_type VARCHAR(50),
    skin_concerns JSONB NOT NULL DEFAULT '[]'::jsonb,
    allergies JSONB NOT NULL DEFAULT '[]'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_profiles_email ON public.profiles(email);

-- 2. Quiz Submissions (Gaya Hidup & Kuis Awal)
CREATE TABLE IF NOT EXISTS public.quiz_submissions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    answers JSONB NOT NULL DEFAULT '{}'::jsonb,
    lifestyle_score INTEGER,
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_quiz_submissions_user_id ON public.quiz_submissions(user_id);

-- 3. Scan Records (Riwayat Deteksi ML Kulit Wajah)
CREATE TABLE IF NOT EXISTS public.scan_records (
    id VARCHAR(64) PRIMARY KEY,
    user_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    image_url VARCHAR(1024),
    score INTEGER NOT NULL DEFAULT 0,
    title VARCHAR(255) NOT NULL,
    skin_type VARCHAR(50) NOT NULL,
    oil INTEGER NOT NULL DEFAULT 0,
    pores INTEGER NOT NULL DEFAULT 0,
    acne INTEGER NOT NULL DEFAULT 0,
    redness INTEGER NOT NULL DEFAULT 0,
    visual_findings JSONB NOT NULL DEFAULT '[]'::jsonb,
    recommended_ingredients JSONB NOT NULL DEFAULT '[]'::jsonb,
    avoid_ingredients JSONB NOT NULL DEFAULT '[]'::jsonb,
    detection_counts JSONB NOT NULL DEFAULT '{}'::jsonb,
    segmentation_areas JSONB NOT NULL DEFAULT '{}'::jsonb,
    class_confidences JSONB NOT NULL DEFAULT '{}'::jsonb,
    model_version VARCHAR(50) DEFAULT 'v1.0.0',
    model_connected BOOLEAN NOT NULL DEFAULT true,
    is_demo BOOLEAN NOT NULL DEFAULT false,
    analyzed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_scan_records_user_id ON public.scan_records(user_id);

-- 4. Skin Journeys (Pelacakan Perjalanan Skincare)
CREATE TABLE IF NOT EXISTS public.skin_journeys (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title VARCHAR(255) NOT NULL,
    target_concern VARCHAR(100) NOT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    start_date DATE NOT NULL DEFAULT CURRENT_DATE,
    end_date DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_skin_journeys_user_id ON public.skin_journeys(user_id);

-- 5. Journey Checkins (Foto & Catatan Harian/Mingguan)
CREATE TABLE IF NOT EXISTS public.journey_checkins (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    journey_id UUID NOT NULL REFERENCES public.skin_journeys(id) ON DELETE CASCADE,
    checkin_date DATE NOT NULL DEFAULT CURRENT_DATE,
    photo_url VARCHAR(1024),
    notes TEXT,
    condition_rating INTEGER,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_journey_checkins_journey_id ON public.journey_checkins(journey_id);

-- 6. Ingredients (Master Data Bahan Aktif)
CREATE TABLE IF NOT EXISTS public.ingredients (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(100) UNIQUE NOT NULL,
    description TEXT,
    good_for JSONB NOT NULL DEFAULT '[]'::jsonb,
    cautions JSONB NOT NULL DEFAULT '[]'::jsonb
);
CREATE INDEX IF NOT EXISTS ix_ingredients_name ON public.ingredients(name);

-- 7. Products (Katalog Produk Skincare dengan Filter Harga)
CREATE TABLE IF NOT EXISTS public.products (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(255) NOT NULL,
    brand VARCHAR(100) NOT NULL,
    category VARCHAR(50) NOT NULL,
    price INTEGER NOT NULL,
    image_url VARCHAR(1024),
    purchase_url VARCHAR(1024),
    description TEXT
);
CREATE INDEX IF NOT EXISTS ix_products_brand ON public.products(brand);
CREATE INDEX IF NOT EXISTS ix_products_category ON public.products(category);
CREATE INDEX IF NOT EXISTS ix_products_name ON public.products(name);

-- 8. Product Ingredients (Many-to-Many Pivot Table)
CREATE TABLE IF NOT EXISTS public.product_ingredients (
    product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    ingredient_id UUID NOT NULL REFERENCES public.ingredients(id) ON DELETE CASCADE,
    PRIMARY KEY (product_id, ingredient_id)
);

-- ============================================================
-- 0002: Dukungan CRUD (aman dijalankan ulang / idempotent)
-- ============================================================
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone VARCHAR(30);
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS avatar_url VARCHAR(1024);

ALTER TABLE public.scan_records ADD COLUMN IF NOT EXISTS meta JSONB NOT NULL DEFAULT '{}'::jsonb;

ALTER TABLE public.skin_journeys ADD COLUMN IF NOT EXISTS is_pinned BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE public.skin_journeys ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
ALTER TABLE public.skin_journeys ADD COLUMN IF NOT EXISTS meta JSONB NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.journey_checkins ADD COLUMN IF NOT EXISTS meta JSONB NOT NULL DEFAULT '{}'::jsonb;

-- 9. Articles (Edukasi)
CREATE TABLE IF NOT EXISTS public.articles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug VARCHAR(150) UNIQUE NOT NULL,
    topic VARCHAR(50) NOT NULL,
    title VARCHAR(255) NOT NULL,
    summary TEXT NOT NULL DEFAULT '',
    body TEXT NOT NULL DEFAULT '',
    key_points JSONB NOT NULL DEFAULT '[]'::jsonb,
    read_time VARCHAR(30),
    source VARCHAR(255),
    image_url VARCHAR(1024),
    is_published BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_articles_slug ON public.articles(slug);
CREATE INDEX IF NOT EXISTS ix_articles_topic ON public.articles(topic);

-- Row Level Security: backend memakai koneksi langsung (role postgres, melewati RLS).
-- RLS tanpa policy memblokir akses langsung lewat Data API (anon key) ke data pribadi.
ALTER TABLE public.profiles            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quiz_submissions    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.scan_records        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.skin_journeys       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.journey_checkins    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ingredients         ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.products            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.product_ingredients ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.articles            ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- 0003: Satu akun satu wajah (aman dijalankan ulang / idempotent)
-- ============================================================
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS face_embedding JSONB;
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS face_registered_at TIMESTAMPTZ;

-- Sidik wajah hanya boleh diisi sekali dari aplikasi. Pengguna (role
-- authenticated/anon lewat Data API) tidak bisa mengganti atau menghapusnya;
-- admin di SQL Editor (role postgres) tetap bisa mengatur ulang bila perlu.
CREATE OR REPLACE FUNCTION public.protect_face_embedding()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF OLD.face_embedding IS NOT NULL
     AND NEW.face_embedding IS DISTINCT FROM OLD.face_embedding
     AND current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION 'face_embedding sudah terdaftar dan tidak bisa diganti'
      USING ERRCODE = '42501';
  END IF;
  IF OLD.face_embedding IS NULL AND NEW.face_embedding IS NOT NULL THEN
    NEW.face_registered_at := now();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_face_embedding ON public.profiles;
CREATE TRIGGER trg_protect_face_embedding
  BEFORE UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.protect_face_embedding();
