-- ============================================================================
-- RideWise: Fix Identity Verification Table & Storage
-- Run this in Supabase SQL Editor to ensure all columns and policies exist.
-- ============================================================================

-- 1. Ensure columns from Migration 003 and 004 exist
DO $$
BEGIN
    -- Ensure the table exists
    CREATE TABLE IF NOT EXISTS public.identity_verifications (
        id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
        user_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
        id_document_type text NOT NULL,
        id_card_storage_path text NOT NULL,
        id_face_storage_path text,
        live_face_storage_path text,
        similarity_score double precision,
        liveness_verified boolean NOT NULL DEFAULT false,
        verified_at timestamptz,
        created_at timestamptz NOT NULL DEFAULT now(),
        updated_at timestamptz NOT NULL DEFAULT now()
    );

    -- Add columns from Migration 004 if they don't exist
    IF NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'identity_verifications' AND COLUMN_NAME = 'id_card_sha256') THEN
        ALTER TABLE public.identity_verifications ADD COLUMN id_card_sha256 text;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'identity_verifications' AND COLUMN_NAME = 'id_card_dhash') THEN
        ALTER TABLE public.identity_verifications ADD COLUMN id_card_dhash text;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'identity_verifications' AND COLUMN_NAME = 'id_face_embedding') THEN
        ALTER TABLE public.identity_verifications ADD COLUMN id_face_embedding double precision[];
    END IF;

    IF NOT EXISTS (SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = 'identity_verifications' AND COLUMN_NAME = 'live_face_embedding') THEN
        ALTER TABLE public.identity_verifications ADD COLUMN live_face_embedding double precision[];
    END IF;
END $$;

-- 2. Ensure RLS is enabled and policies are correct
ALTER TABLE public.identity_verifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own identity verification" ON public.identity_verifications;
CREATE POLICY "Users can view own identity verification" ON public.identity_verifications FOR SELECT TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can insert own identity verification" ON public.identity_verifications;
CREATE POLICY "Users can insert own identity verification" ON public.identity_verifications FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can update own identity verification" ON public.identity_verifications;
CREATE POLICY "Users can update own identity verification" ON public.identity_verifications FOR UPDATE TO authenticated USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);

GRANT ALL ON TABLE public.identity_verifications TO authenticated;

-- 3. Ensure Storage Bucket exists
INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('identity-verifications', 'identity-verifications', false, 10485760)
ON CONFLICT (id) DO NOTHING;

-- 4. Ensure Storage Policies are correct (CRITICAL FOR UPLOAD)
DROP POLICY IF EXISTS "Users can upload own identity verification media" ON storage.objects;
CREATE POLICY "Users can upload own identity verification media"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'identity-verifications'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "Users can view own identity verification media" ON storage.objects;
CREATE POLICY "Users can view own identity verification media"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'identity-verifications'
  AND (storage.foldername(name))[1] = auth.uid()::text
);

DROP POLICY IF EXISTS "Users can delete own identity verification media" ON storage.objects;
CREATE POLICY "Users can delete own identity verification media"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'identity-verifications'
  AND (storage.foldername(name))[1] = auth.uid()::text
);
