-- Versión final del trigger de RF-032:
-- 1) Solo restringe a usuarios de la app (anon/authenticated); el servidor y el SQL Editor no quedan bloqueados.
-- 2) Los comercios creados por un administrador (p. ej. al aprobar una solicitud del marketplace) entran aprobados.
CREATE OR REPLACE FUNCTION public.proteger_estado_solicitud()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path = '' AS $$
DECLARE
    v_es_app boolean := current_user IN ('anon', 'authenticated');
    v_es_admin boolean := NOT v_es_app OR public.es_admin_activo();
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NOT v_es_admin THEN
            NEW.estado_solicitud := 'pendiente';
            NEW.activa := false;
            NEW.observacion_admin := NULL;
            NEW.fecha_revision := NULL;
        ELSIF NEW.activa AND NEW.estado_solicitud = 'pendiente' THEN
            NEW.estado_solicitud := 'aprobado';
            NEW.fecha_revision := now();
        END IF;
    ELSIF NOT v_es_admin
          AND (NEW.estado_solicitud IS DISTINCT FROM OLD.estado_solicitud
               OR NEW.observacion_admin IS DISTINCT FROM OLD.observacion_admin
               OR NEW.fecha_revision IS DISTINCT FROM OLD.fecha_revision) THEN
        RAISE EXCEPTION 'Solo un administrador puede revisar solicitudes.' USING ERRCODE = '42501';
    ELSIF NOT v_es_admin
          AND NEW.activa AND NOT OLD.activa
          AND NEW.estado_solicitud <> 'aprobado' THEN
        RAISE EXCEPTION 'El comercio debe ser aprobado antes de activarse.' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF to_regclass('public.solicitudes_comercio') IS NOT NULL THEN
        UPDATE public.barberias b
        SET estado_solicitud = 'aprobado', fecha_revision = coalesce(b.fecha_revision, now())
        WHERE b.estado_solicitud = 'pendiente' AND b.activa
          AND EXISTS (SELECT 1 FROM public.solicitudes_comercio s
                      WHERE s.comercio_id = b.id AND s.estado = 'aprobada');
    END IF;
END;
$$;

NOTIFY pgrst, 'reload schema';