
-- ============================================================
-- RIDEWISE MIGRATION 021
-- REUSABLE MESSAGE DELETION
-- Delete for Me / Delete for Everyone
-- Safe to rerun
-- ============================================================

BEGIN;

-- ============================================================
-- 1. ADD REQUIRED COLUMNS
-- ============================================================

ALTER TABLE public.messages
ADD COLUMN IF NOT EXISTS deleted_for UUID[] NOT NULL DEFAULT '{}';

ALTER TABLE public.messages
ADD COLUMN IF NOT EXISTS is_deleted BOOLEAN NOT NULL DEFAULT FALSE;

-- Normalize existing NULL values if columns existed previously.
UPDATE public.messages
SET
    deleted_for = COALESCE(deleted_for, '{}'),
    is_deleted = COALESCE(is_deleted, FALSE)
WHERE deleted_for IS NULL
   OR is_deleted IS NULL;


-- ============================================================
-- 2. DELETE FOR ME RPC
-- ============================================================

CREATE OR REPLACE FUNCTION public.delete_message_for_me(
    p_message_id UUID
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

    UPDATE public.messages AS m
    SET deleted_for = array_append(
        COALESCE(m.deleted_for, '{}'::UUID[]),
        v_user_id
    )
    WHERE m.id = p_message_id
      AND public.is_room_participant(m.room_id)
      AND NOT (
          v_user_id = ANY(
              COALESCE(m.deleted_for, '{}'::UUID[])
          )
      );
END;
$function$;


-- ============================================================
-- 3. DELETE FOR EVERYONE RPC
-- Only the original sender can delete their message.
-- ============================================================

CREATE OR REPLACE FUNCTION public.delete_message_for_everyone(
    p_message_id UUID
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

    UPDATE public.messages AS m
    SET
        is_deleted = TRUE,
        content = 'This message was deleted'
    WHERE m.id = p_message_id
      AND m.sender_id = v_user_id
      AND public.is_room_participant(m.room_id)
      AND m.is_deleted = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Message not found or deletion not allowed';
    END IF;
END;
$function$;


-- ============================================================
-- 4. SECURE RPC PERMISSIONS
-- ============================================================

REVOKE ALL ON FUNCTION public.delete_message_for_me(UUID)
FROM PUBLIC, anon;

REVOKE ALL ON FUNCTION public.delete_message_for_everyone(UUID)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.delete_message_for_me(UUID)
TO authenticated;

GRANT EXECUTE ON FUNCTION public.delete_message_for_everyone(UUID)
TO authenticated;


-- ============================================================
-- 5. RECREATE SELECT POLICY
-- Hide messages deleted for the current user.
-- ============================================================

DROP POLICY IF EXISTS "messages_select_policy"
ON public.messages;

CREATE POLICY "messages_select_policy"
ON public.messages
FOR SELECT
TO authenticated
USING (
    public.is_room_participant(room_id)
    AND NOT (
        (SELECT auth.uid()) = ANY(
            COALESCE(deleted_for, '{}'::UUID[])
        )
    )
);


-- ============================================================
-- 6. RECREATE UPDATE POLICY
-- ============================================================

DROP POLICY IF EXISTS "messages_update_delete_policy"
ON public.messages;

CREATE POLICY "messages_update_delete_policy"
ON public.messages
FOR UPDATE
TO authenticated
USING (
    sender_id = (SELECT auth.uid())
    AND public.is_room_participant(room_id)
)
WITH CHECK (
    sender_id = (SELECT auth.uid())
    AND public.is_room_participant(room_id)
);


-- ============================================================
-- 7. RECREATE DELETE POLICY
-- ============================================================

DROP POLICY IF EXISTS "messages_delete_policy"
ON public.messages;

CREATE POLICY "messages_delete_policy"
ON public.messages
FOR DELETE
TO authenticated
USING (
    sender_id = (SELECT auth.uid())
    AND public.is_room_participant(room_id)
);


-- ============================================================
-- 8. FINISH
-- ============================================================

COMMIT;

-- ============================================================
-- END MIGRATION 021
-- ============================================================
