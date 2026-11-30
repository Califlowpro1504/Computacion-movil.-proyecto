CREATE OR REPLACE FUNCTION public.vincular_cuenta_barbero(
    p_usuario_id uuid,
    p_propietario_id uuid,
    p_barberia_id uuid,
    p_barbero_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    -- 1. Validar y bloquear el registro del propietario.
    PERFORM 1
    FROM public.profiles
    WHERE id = p_propietario_id
      AND rol = 'propietario'
      AND activo = true
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El propietario no está activo o no es válido.';
    END IF;

    -- 2. Verificar autorización.
    IF NOT EXISTS (
        SELECT 1
        FROM public.propietarios_autorizados
        WHERE user_id = p_propietario_id
    ) THEN
        RAISE EXCEPTION 'El propietario no está autorizado.';
    END IF;

    -- 3. Validar barbería.
    IF NOT EXISTS (
        SELECT 1
        FROM public.barberias
        WHERE id = p_barberia_id
          AND propietario_id = p_propietario_id
          AND activa = true
    ) THEN
        RAISE EXCEPTION 'La barbería no pertenece al propietario o está inactiva.';
    END IF;

    -- 4. Bloquear el registro del barbero y comprobar disponibilidad.
    PERFORM 1
    FROM public.barberos
    WHERE id = p_barbero_id
      AND barberia_id = p_barberia_id
      AND activo = true
      AND usuario_id IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'El registro del barbero no está disponible.';
    END IF;

    -- 5. Comprobar que el perfil nuevo existe y tiene rol cliente.
    PERFORM 1
    FROM public.profiles
    WHERE id = p_usuario_id
      AND rol = 'cliente'
      AND activo = true
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró el perfil nuevo con rol cliente activo.';
    END IF;

    -- 6. Evitar que la cuenta ya esté vinculada a otro barbero.
    IF EXISTS (
        SELECT 1
        FROM public.barberos
        WHERE usuario_id = p_usuario_id
    ) THEN
        RAISE EXCEPTION 'Esta cuenta ya está vinculada a un barbero.';
    END IF;

    -- 7. Asignar el rol.
    UPDATE public.profiles
    SET rol = 'barbero'
    WHERE id = p_usuario_id
      AND rol = 'cliente';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se pudo asignar el rol de barbero.';
    END IF;

    -- 8. Vincular la cuenta.
    UPDATE public.barberos
    SET usuario_id = p_usuario_id
    WHERE id = p_barbero_id
      AND barberia_id = p_barberia_id
      AND activo = true
      AND usuario_id IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se pudo vincular la cuenta al barbero.';
    END IF;
END;
$$;

-- Restringir la ejecución al rol de servicio.
REVOKE ALL ON FUNCTION public.vincular_cuenta_barbero(uuid, uuid, uuid, uuid)
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.vincular_cuenta_barbero(uuid, uuid, uuid, uuid)
TO service_role;
