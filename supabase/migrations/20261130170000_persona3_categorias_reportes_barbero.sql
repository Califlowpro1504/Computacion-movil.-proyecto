-- CUT & GO - Persona 3
-- RF-033 Categorías, RF-034 Reportes y panel del barbero.

CREATE TABLE IF NOT EXISTS public.categorias (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    nombre text NOT NULL,
    descripcion text NOT NULL DEFAULT '',
    activa boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT categorias_nombre_no_vacio CHECK (length(trim(nombre)) > 0)
);
CREATE UNIQUE INDEX IF NOT EXISTS categorias_nombre_unico ON public.categorias (lower(trim(nombre)));
ALTER TABLE public.categorias ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cg_ver_categorias ON public.categorias;
DROP POLICY IF EXISTS cg_admin_crear_categorias ON public.categorias;
DROP POLICY IF EXISTS cg_admin_editar_categorias ON public.categorias;
CREATE POLICY cg_ver_categorias ON public.categorias FOR SELECT TO authenticated USING (activa = true OR public.es_admin_activo());
CREATE POLICY cg_admin_crear_categorias ON public.categorias FOR INSERT TO authenticated WITH CHECK (public.es_admin_activo());
CREATE POLICY cg_admin_editar_categorias ON public.categorias FOR UPDATE TO authenticated USING (public.es_admin_activo()) WITH CHECK (public.es_admin_activo());
GRANT SELECT, INSERT, UPDATE ON public.categorias TO authenticated;
INSERT INTO public.categorias (nombre, descripcion)
SELECT v.nombre, v.descripcion FROM (VALUES
    ('Barbería', 'Cortes, barba y cuidado masculino.'),
    ('Peluquería', 'Cortes, color y tratamientos capilares.'),
    ('Cuidado personal', 'Productos de higiene y cuidado.'),
    ('Accesorios', 'Peines, máquinas y otros accesorios.')
) AS v(nombre, descripcion)
WHERE NOT EXISTS (SELECT 1 FROM public.categorias);

-- RF-034: reporte calculado en el servidor, solo para administradores activos.
CREATE OR REPLACE FUNCTION public.reporte_admin(p_desde timestamptz DEFAULT NULL, p_hasta timestamptz DEFAULT NULL)
RETURNS json LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_resultado json;
BEGIN
    IF NOT public.es_admin_activo() THEN
        RAISE EXCEPTION 'Solo un administrador puede consultar los reportes.' USING ERRCODE = '42501';
    END IF;
    SELECT json_build_object(
        'total_usuarios', (SELECT count(*) FROM public.profiles),
        'usuarios_activos', (SELECT count(*) FROM public.profiles WHERE activo = true),
        'total_comercios', (SELECT count(*) FROM public.barberias),
        'comercios_activos', (SELECT count(*) FROM public.barberias WHERE activa = true),
        'productos_registrados', (SELECT count(*) FROM public.products),
        'total_pedidos', (SELECT count(*) FROM public.orders o
            WHERE (p_desde IS NULL OR o.created_at >= p_desde) AND (p_hasta IS NULL OR o.created_at < p_hasta)),
        'ventas', (SELECT coalesce(sum(o.total), 0) FROM public.orders o
            WHERE o.status = 'entregado' AND (p_desde IS NULL OR o.created_at >= p_desde) AND (p_hasta IS NULL OR o.created_at < p_hasta)),
        'total_citas', (SELECT count(*) FROM public.citas c
            WHERE (p_desde IS NULL OR c.fecha_inicio >= p_desde) AND (p_hasta IS NULL OR c.fecha_inicio < p_hasta)),
        'citas_por_estado', (SELECT coalesce(json_object_agg(t.estado, t.total), '{}'::json) FROM (
            SELECT c.estado, count(*) AS total FROM public.citas c
            WHERE (p_desde IS NULL OR c.fecha_inicio >= p_desde) AND (p_hasta IS NULL OR c.fecha_inicio < p_hasta)
            GROUP BY c.estado) t),
        'pedidos_por_estado', (SELECT coalesce(json_object_agg(t.status, t.total), '{}'::json) FROM (
            SELECT o.status, count(*) AS total FROM public.orders o
            WHERE (p_desde IS NULL OR o.created_at >= p_desde) AND (p_hasta IS NULL OR o.created_at < p_hasta)
            GROUP BY o.status) t)
    ) INTO v_resultado;
    RETURN v_resultado;
END;
$$;
REVOKE ALL ON FUNCTION public.reporte_admin(timestamptz, timestamptz) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.reporte_admin(timestamptz, timestamptz) FROM anon;
GRANT EXECUTE ON FUNCTION public.reporte_admin(timestamptz, timestamptz) TO authenticated;

-- Panel del barbero: citas del barbero vinculado a la cuenta.
CREATE OR REPLACE FUNCTION public.citas_del_barbero()
RETURNS TABLE (id uuid, fecha_inicio timestamptz, fecha_fin timestamptz, estado text, cliente text, servicio text, barberia text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
    SELECT c.id, c.fecha_inicio, c.fecha_fin, c.estado,
        trim(coalesce(p.nombre, '') || ' ' || coalesce(p.apellido, '')),
        s.nombre, b.nombre
    FROM public.citas c
    JOIN public.barberos br ON br.id = c.barbero_id
    JOIN public.profiles yo ON yo.id = br.usuario_id
    LEFT JOIN public.profiles p ON p.id = c.user_id
    LEFT JOIN public.servicios s ON s.id = c.servicio_id
    LEFT JOIN public.barberias b ON b.id = c.barberia_id
    WHERE br.usuario_id = auth.uid() AND yo.rol = 'barbero' AND yo.activo = true
    ORDER BY c.fecha_inicio;
$$;
REVOKE ALL ON FUNCTION public.citas_del_barbero() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.citas_del_barbero() FROM anon;
GRANT EXECUTE ON FUNCTION public.citas_del_barbero() TO authenticated;