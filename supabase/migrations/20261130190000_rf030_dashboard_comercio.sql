-- RF-030: Dashboard del comercio (métricas de las barberías del propietario).
CREATE OR REPLACE FUNCTION public.dashboard_comercio()
RETURNS json LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
    v_ids uuid[];
    v_resultado json;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Debes iniciar sesión.' USING ERRCODE = '42501';
    END IF;
    SELECT coalesce(array_agg(b.id), '{}') INTO v_ids
    FROM public.barberias b WHERE b.propietario_id = auth.uid();
    SELECT json_build_object(
        'comercios', cardinality(v_ids),
        'ventas', (SELECT coalesce(sum(o.total), 0) FROM public.orders o WHERE o.comercio_id = ANY(v_ids) AND o.status = 'entregado'),
        'pedidos_pendientes', (SELECT count(*) FROM public.orders o WHERE o.comercio_id = ANY(v_ids) AND o.status IN ('pendiente', 'confirmado', 'en_camino')),
        'pedidos_completados', (SELECT count(*) FROM public.orders o WHERE o.comercio_id = ANY(v_ids) AND o.status = 'entregado'),
        'productos', (SELECT count(*) FROM public.products p WHERE p.comercio_id = ANY(v_ids)),
        'inventario', (SELECT coalesce(sum(p.stock), 0) FROM public.products p WHERE p.comercio_id = ANY(v_ids) AND p.is_active = true),
        'calificacion', (SELECT round(avg(r.score)::numeric, 1) FROM public.ratings r WHERE r.comercio_id = ANY(v_ids)),
        'total_resenas', (SELECT count(*) FROM public.ratings r WHERE r.comercio_id = ANY(v_ids)),
        'citas_hoy', (SELECT count(*) FROM public.citas c WHERE c.barberia_id = ANY(v_ids) AND c.estado IN ('pendiente', 'confirmada')
            AND (c.fecha_inicio AT TIME ZONE 'America/Bogota')::date = (now() AT TIME ZONE 'America/Bogota')::date),
        'citas_pendientes', (SELECT count(*) FROM public.citas c WHERE c.barberia_id = ANY(v_ids) AND c.estado = 'pendiente' AND c.fecha_inicio > now()),
        'citas_completadas', (SELECT count(*) FROM public.citas c WHERE c.barberia_id = ANY(v_ids) AND c.estado = 'completada'),
        'barberos_activos', (SELECT count(*) FROM public.barberos br WHERE br.barberia_id = ANY(v_ids) AND br.activo = true),
        'servicios_activos', (SELECT count(*) FROM public.servicios s WHERE s.barberia_id = ANY(v_ids) AND s.activo = true)
    ) INTO v_resultado;
    RETURN v_resultado;
END;
$$;
REVOKE ALL ON FUNCTION public.dashboard_comercio() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.dashboard_comercio() FROM anon;
GRANT EXECUTE ON FUNCTION public.dashboard_comercio() TO authenticated;