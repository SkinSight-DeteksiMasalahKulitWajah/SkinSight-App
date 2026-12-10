"""0003_face_lock

Revision ID: 0003_face_lock
Revises: 0002_crud_support
"""
from typing import Sequence, Union
from alembic import op

revision: str = '0003_face_lock'
down_revision: Union[str, None] = '0002_crud_support'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

SQL = r"""-- ============================================================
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
"""


def upgrade() -> None:
    op.execute(SQL)


def downgrade() -> None:
    op.execute("DROP TRIGGER IF EXISTS trg_protect_face_embedding ON public.profiles")
    op.execute("DROP FUNCTION IF EXISTS public.protect_face_embedding()")
    op.execute("ALTER TABLE public.profiles DROP COLUMN IF EXISTS face_registered_at")
    op.execute("ALTER TABLE public.profiles DROP COLUMN IF EXISTS face_embedding")
