-- RF-032 / RF-010: revisión de solicitudes de comercios.
ALTER TABLE public.barberias
    ADD COLUMN IF NOT EXISTS estado_solicitud text NOT NULL DEFAULT 'aprobado',
    ADD COLUMN IF NOT EXISTS observacion_admin text,
    ADD COLUMN IF NOT EXISTS fecha_revision timestamptz;
ALTER TABLE public.barberias DROP CONSTRAINT IF EXISTS barberias_estado_solicitud_check;
ALTER TABLE public.barberias ADD CONSTRAINT barberias_estado_solicitud_check
    CHECK (estado_solicitud IN ('pendiente', 'aprobado', 'rechazado'));
-- Las existentes quedan aprobadas; las nuevas entran pendientes.
ALTER TABLE public.barberias ALTER COLUMN estado_solicitud SET DEFAULT 'pendiente';

-- La versión final del trigger está en 20261130200000_rf032_compatibilidad_marketplace.sql
CREATE OR REPLACE FUNCTION public.proteger_estado_solicitud()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
BEGIN
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_proteger_estado_solicitud ON public.barberias;
CREATE TRIGGER trg_proteger_estado_solicitud
    BEFORE INSERT OR UPDATE ON public.barberias
    FOR EACH ROW EXECUTE FUNCTION public.proteger_estado_solicitud();

-- El administrador aprueba o rechaza. Aprobar activa el comercio; rechazar lo desactiva.
CREATE OR REPLACE FUNCTION public.revisar_comercio(p_barberia_id uuid, p_decision text, p_observacion text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF NOT public.es_admin_activo() THEN
        RAISE EXCEPTION 'Solo un administrador puede revisar solicitudes.' USING ERRCODE = '42501';
    END IF;
    IF p_decision NOT IN ('aprobado', 'rechazado') THEN
        RAISE EXCEPTION 'Decisión no válida.' USING ERRCODE = '22023';
    END IF;
    IF p_decision = 'rechazado' AND coalesce(trim(p_observacion), '') = '' THEN
        RAISE EXCEPTION 'Indica el motivo del rechazo.' USING ERRCODE = '22023';
    END IF;
    UPDATE public.barberias
    SET estado_solicitud = p_decision,
        observacion_admin = nullif(trim(coalesce(p_observacion, '')), ''),
        fecha_revision = now(),
        activa = (p_decision = 'aprobado')
    WHERE id = p_barberia_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontró el comercio.' USING ERRCODE = 'P0002';
    END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.revisar_comercio(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.revisar_comercio(uuid, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.revisar_comercio(uuid, text, text) TO authenticated;