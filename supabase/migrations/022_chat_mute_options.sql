-- ============================================================
-- RIDEWISE MIGRATION 022
-- CHAT MUTE NOTIFICATIONS
-- ============================================================

BEGIN;

-- ============================================================
-- 1. CREATE MUTED_ROOMS TABLE
-- ============================================================

CREATE TABLE IF NOT EXISTS public.muted_rooms (
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    room_id UUID NOT NULL REFERENCES public.chat_rooms(id) ON DELETE CASCADE,
    muted_until TIMESTAMPTZ, -- NULL means indefinitely
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, room_id)
);

-- Enable RLS
ALTER TABLE public.muted_rooms ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- 2. RLS POLICIES
-- ============================================================

DROP POLICY IF EXISTS "muted_rooms_select_policy" ON public.muted_rooms;
CREATE POLICY "muted_rooms_select_policy"
ON public.muted_rooms
FOR SELECT
TO authenticated
USING (user_id = auth.uid());

DROP POLICY IF EXISTS "muted_rooms_insert_policy" ON public.muted_rooms;
CREATE POLICY "muted_rooms_insert_policy"
ON public.muted_rooms
FOR INSERT
TO authenticated
WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "muted_rooms_delete_policy" ON public.muted_rooms;
CREATE POLICY "muted_rooms_delete_policy"
ON public.muted_rooms
FOR DELETE
TO authenticated
USING (user_id = auth.uid());

-- ============================================================
-- 3. MUTE_ROOM RPC
-- ============================================================

CREATE OR REPLACE FUNCTION public.mute_room(
    p_room_id UUID,
    p_duration_hours INT DEFAULT NULL
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
    v_until TIMESTAMPTZ := NULL;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    IF p_duration_hours IS NOT NULL THEN
        v_until := NOW() + (p_duration_hours || ' hours')::INTERVAL;
    END IF;

    INSERT INTO public.muted_rooms (user_id, room_id, muted_until)
    VALUES (v_user_id, p_room_id, v_until)
    ON CONFLICT (user_id, room_id)
    DO UPDATE SET
        muted_until = v_until,
        created_at = NOW();
END;
$function$;

-- ============================================================
-- 4. UNMUTE_ROOM RPC
-- ============================================================

CREATE OR REPLACE FUNCTION public.unmute_room(
    p_room_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_user_id UUID := auth.uid();
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required';
    END IF;

    DELETE FROM public.muted_rooms
    WHERE user_id = v_user_id AND room_id = p_room_id;
END;
$function$;

-- ============================================================
-- 5. PERMISSIONS
-- ============================================================

REVOKE ALL ON FUNCTION public.mute_room(UUID, INT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.unmute_room(UUID) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.mute_room(UUID, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.unmute_room(UUID) TO authenticated;

COMMIT;
