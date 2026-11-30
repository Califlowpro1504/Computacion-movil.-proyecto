CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA extensions;




SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';



CREATE OR REPLACE FUNCTION "public"."cancel_order"("p_order" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_status text;
begin
  select status into v_status
  from orders
  where id = p_order and user_id = auth.uid()
  for update;

  if v_status is null then
    raise exception 'Pedido no encontrado';
  end if;
  if v_status <> 'pendiente' then
    raise exception 'Solo se pueden cancelar pedidos pendientes';
  end if;

  update products p
  set stock = p.stock + oi.quantity
  from order_items oi
  where oi.product_id = p.id and oi.order_id = p_order;

  update orders set status = 'cancelado' where id = p_order;
end;
$$;


ALTER FUNCTION "public"."cancel_order"("p_order" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."cancelar_mi_cita"("p_cita_id" "uuid") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_usuario_id uuid;
    v_activo boolean;
    v_estado text;
    v_fecha_inicio timestamptz;
BEGIN
    v_usuario_id := auth.uid();

    IF v_usuario_id IS NULL THEN
        RAISE EXCEPTION 'Debes iniciar sesiÃ³n.'
            USING ERRCODE = '42501';
    END IF;

    SELECT p.activo
    INTO v_activo
    FROM public.profiles p
    WHERE p.id = v_usuario_id;

    IF NOT FOUND OR v_activo IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Perfil inexistente o inactivo.'
            USING ERRCODE = '42501';
    END IF;

    SELECT c.estado, c.fecha_inicio
    INTO v_estado, v_fecha_inicio
    FROM public.citas c
    WHERE c.id = p_cita_id
      AND c.user_id = v_usuario_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontrÃ³ la cita o no tienes permiso.'
            USING ERRCODE = '42501';
    END IF;

    IF v_estado NOT IN ('pendiente', 'confirmada') THEN
        RAISE EXCEPTION 'Esta cita ya no se puede cancelar.'
            USING ERRCODE = '23514';
    END IF;

    IF v_fecha_inicio <= now() THEN
        RAISE EXCEPTION 'No puedes cancelar una cita que ya comenzÃ³.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.citas
    SET estado = 'cancelada'
    WHERE id = p_cita_id
      AND user_id = v_usuario_id;
END;
$$;


ALTER FUNCTION "public"."cancelar_mi_cita"("p_cita_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."crear_perfil"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  insert into public.profiles (id, nombre, apellido, telefono, rol, terminos_aceptados)
  values (
    new.id,
    new.raw_user_meta_data->>'nombre',
    new.raw_user_meta_data->>'apellido',
    new.raw_user_meta_data->>'telefono',
    'cliente',
    true
  );
  return new;
end; $$;


ALTER FUNCTION "public"."crear_perfil"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_order_from_cart"() RETURNS "uuid"[]
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_user uuid := auth.uid();
  v_cart uuid;
  v_order uuid;
  v_orders uuid[] := '{}';
  v_comercio uuid;
  v_subtotal numeric(12,2);
  v_item record;
begin
  if v_user is null then
    raise exception 'Debes iniciar sesiÃ³n';
  end if;

  select id into v_cart from carts where user_id = v_user and status = 'activo';
  if v_cart is null or not exists (select 1 from cart_items where cart_id = v_cart) then
    raise exception 'El carrito estÃ¡ vacÃ­o';
  end if;

  for v_item in
    select ci.quantity, p.name, p.stock, p.is_active
    from cart_items ci
    join products p on p.id = ci.product_id
    where ci.cart_id = v_cart
    for update of p
  loop
    if not v_item.is_active or v_item.stock < v_item.quantity then
      raise exception 'No hay stock suficiente de: %', v_item.name;
    end if;
  end loop;

  for v_comercio in
    select distinct p.comercio_id
    from cart_items ci
    join products p on p.id = ci.product_id
    where ci.cart_id = v_cart
  loop
    insert into orders (user_id, comercio_id)
    values (v_user, v_comercio)
    returning id into v_order;

    insert into order_items (order_id, product_id, quantity, unit_price)
    select v_order, ci.product_id, ci.quantity, p.price
    from cart_items ci
    join products p on p.id = ci.product_id
    where ci.cart_id = v_cart and p.comercio_id = v_comercio;

    select sum(subtotal) into v_subtotal from order_items where order_id = v_order;
    update orders set subtotal = v_subtotal, total = v_subtotal where id = v_order;

    insert into notifications (user_id, title, message, type)
    values (v_user, 'Pedido recibido',
            'Tu pedido fue creado y estÃ¡ pendiente de confirmaciÃ³n.', 'pedido');

    v_orders := v_orders || v_order;
  end loop;

  update products p
  set stock = p.stock - ci.quantity
  from cart_items ci
  where ci.product_id = p.id and ci.cart_id = v_cart;

  update carts set status = 'finalizado' where id = v_cart;

  return v_orders;
end;
$$;


ALTER FUNCTION "public"."create_order_from_cart"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."es_admin_activo"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.profiles
        WHERE id = auth.uid()
          AND activo = true
          AND (
              rol = 'admin'
              OR es_admin = true
          )
    );
$$;


ALTER FUNCTION "public"."es_admin_activo"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."gestionar_estado_cita"("p_cita_id" "uuid", "p_nuevo_estado" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
DECLARE
    v_usuario_id uuid;
    v_rol text;
    v_activo boolean;
    v_barberia_id uuid;
    v_estado_actual text;
    v_fecha_inicio timestamptz;
    v_fecha_fin timestamptz;
BEGIN
    v_usuario_id := auth.uid();

    IF v_usuario_id IS NULL THEN
        RAISE EXCEPTION 'Debes iniciar sesiÃ³n.'
            USING ERRCODE = '42501';
    END IF;

    IF p_nuevo_estado IS NULL
       OR p_nuevo_estado NOT IN (
           'confirmada',
           'cancelada',
           'completada'
       ) THEN
        RAISE EXCEPTION 'Estado solicitado no permitido.'
            USING ERRCODE = '22023';
    END IF;

    SELECT p.rol, p.activo
    INTO v_rol, v_activo
    FROM public.profiles p
    WHERE p.id = v_usuario_id;

    IF NOT FOUND OR v_activo IS DISTINCT FROM true THEN
        RAISE EXCEPTION 'Perfil inexistente o inactivo.'
            USING ERRCODE = '42501';
    END IF;

    SELECT
        c.barberia_id,
        c.estado,
        c.fecha_inicio,
        c.fecha_fin
    INTO
        v_barberia_id,
        v_estado_actual,
        v_fecha_inicio,
        v_fecha_fin
    FROM public.citas c
    WHERE c.id = p_cita_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No se encontrÃ³ la cita.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_rol = 'admin' THEN
        NULL;
    ELSIF v_rol = 'propietario' AND EXISTS (
        SELECT 1
        FROM public.barberias b
        WHERE b.id = v_barberia_id
          AND b.propietario_id = v_usuario_id
    ) THEN
        NULL;
    ELSE
        RAISE EXCEPTION 'No tienes permiso para gestionar esta cita.'
            USING ERRCODE = '42501';
    END IF;

    IF v_estado_actual = 'pendiente'
       AND p_nuevo_estado IN ('confirmada', 'cancelada') THEN

        IF p_nuevo_estado = 'confirmada'
           AND v_fecha_inicio <= now() THEN
            RAISE EXCEPTION
                'No puedes confirmar una cita que ya comenzÃ³ o pasÃ³.'
                USING ERRCODE = '23514';
        END IF;

    ELSIF v_estado_actual = 'confirmada'
       AND p_nuevo_estado IN ('completada', 'cancelada') THEN
        NULL;
    ELSE
        RAISE EXCEPTION 'TransiciÃ³n de estado no permitida.'
            USING ERRCODE = '23514';
    END IF;

    IF p_nuevo_estado = 'completada'
       AND v_fecha_fin > now() THEN
        RAISE EXCEPTION 'La cita todavÃ­a no ha terminado.'
            USING ERRCODE = '23514';
    END IF;

    IF p_nuevo_estado = 'cancelada'
       AND v_fecha_inicio <= now() THEN
        RAISE EXCEPTION
            'No puedes cancelar una cita que ya comenzÃ³ o pasÃ³.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.citas
    SET estado = p_nuevo_estado
    WHERE id = p_cita_id;
END;
$$;


ALTER FUNCTION "public"."gestionar_estado_cita"("p_cita_id" "uuid", "p_nuevo_estado" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."notify_order_status"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if new.status is distinct from old.status then
    insert into notifications (user_id, title, message, type)
    values (new.user_id, 'Tu pedido cambiÃ³ de estado',
            'Estado actual: ' || replace(new.status, '_', ' '), 'pedido');
  end if;
  return new;
end;
$$;


ALTER FUNCTION "public"."notify_order_status"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."proteger_estado_perfil"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
BEGIN
    IF OLD.activo IS DISTINCT FROM NEW.activo
       AND NOT public.es_admin_activo() THEN
        RAISE EXCEPTION
            'No tienes permiso para cambiar el estado de esta cuenta.';
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION "public"."proteger_estado_perfil"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_cart_item_price"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  select price into new.unit_price from products where id = new.product_id;
  return new;
end;
$$;


ALTER FUNCTION "public"."set_cart_item_price"() OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."update_order_status"("p_order" "uuid", "p_status" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_current text;
  v_comercio uuid;
begin
  select o.status, o.comercio_id into v_current, v_comercio
  from orders o
  where o.id = p_order
  for update;

  if v_current is null then
    raise exception 'Pedido no encontrado';
  end if;

  if not exists (
    select 1 from barberias b
    where b.id = v_comercio and b.propietario_id = auth.uid()
  ) then
    raise exception 'No tienes permiso sobre este pedido';
  end if;

  if not (
    (v_current = 'pendiente' and p_status in ('confirmado', 'cancelado')) or
    (v_current = 'confirmado' and p_status in ('en_camino', 'cancelado')) or
    (v_current = 'en_camino' and p_status = 'entregado')
  ) then
    raise exception 'No se puede pasar de % a %', v_current, p_status;
  end if;

  if p_status = 'cancelado' then
    update products p
    set stock = p.stock + oi.quantity
    from order_items oi
    where oi.product_id = p.id and oi.order_id = p_order;
  end if;

  update orders set status = p_status where id = p_order;
end;
$$;


ALTER FUNCTION "public"."update_order_status"("p_order" "uuid", "p_status" "text") OWNER TO "postgres";

SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."barberias" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "propietario_id" "uuid" DEFAULT "auth"."uid"() NOT NULL,
    "nombre" "text" NOT NULL,
    "direccion" "text" NOT NULL,
    "telefono" "text",
    "imagen" "text",
    "activa" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."barberias" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."barberos" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "barberia_id" "uuid" NOT NULL,
    "nombre" "text" NOT NULL,
    "apellido" "text" DEFAULT ''::"text" NOT NULL,
    "descripcion" "text" DEFAULT ''::"text" NOT NULL,
    "fotografia" "text",
    "activo" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "usuario_id" "uuid"
);


ALTER TABLE "public"."barberos" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."cart_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "cart_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "quantity" integer NOT NULL,
    "unit_price" numeric(12,2),
    CONSTRAINT "cart_items_quantity_check" CHECK (("quantity" > 0))
);


ALTER TABLE "public"."cart_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."carts" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "status" "text" DEFAULT 'activo'::"text" NOT NULL,
    CONSTRAINT "carts_status_check" CHECK (("status" = ANY (ARRAY['activo'::"text", 'finalizado'::"text", 'abandonado'::"text"])))
);


ALTER TABLE "public"."carts" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."citas" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "barberia_id" "uuid" NOT NULL,
    "barbero_id" "uuid" NOT NULL,
    "servicio_id" "uuid" NOT NULL,
    "fecha_inicio" timestamp with time zone NOT NULL,
    "fecha_fin" timestamp with time zone NOT NULL,
    "estado" "text" DEFAULT 'pendiente'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "citas_check" CHECK (("fecha_fin" > "fecha_inicio")),
    CONSTRAINT "citas_estado_check" CHECK (("estado" = ANY (ARRAY['pendiente'::"text", 'confirmada'::"text", 'cancelada'::"text", 'completada'::"text"])))
);


ALTER TABLE "public"."citas" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."horarios" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "barbero_id" "uuid" NOT NULL,
    "dia" integer NOT NULL,
    "hora_inicio" time without time zone NOT NULL,
    "hora_fin" time without time zone NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    CONSTRAINT "horarios_check" CHECK (("hora_fin" > "hora_inicio")),
    CONSTRAINT "horarios_dia_check" CHECK ((("dia" >= 1) AND ("dia" <= 7)))
);


ALTER TABLE "public"."horarios" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."notifications" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "title" "text" NOT NULL,
    "message" "text",
    "is_read" boolean DEFAULT false NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "type" "text" DEFAULT 'general'::"text" NOT NULL,
    CONSTRAINT "notifications_type_check" CHECK (("type" = ANY (ARRAY['pedido'::"text", 'cita'::"text", 'comercio'::"text", 'general'::"text"])))
);


ALTER TABLE "public"."notifications" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."order_items" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "order_id" "uuid" NOT NULL,
    "product_id" "uuid" NOT NULL,
    "quantity" integer NOT NULL,
    "unit_price" numeric(12,2) NOT NULL,
    "subtotal" numeric(12,2) GENERATED ALWAYS AS ((("quantity")::numeric * "unit_price")) STORED,
    CONSTRAINT "order_items_quantity_check" CHECK (("quantity" > 0))
);


ALTER TABLE "public"."order_items" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."orders" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "status" "text" DEFAULT 'pendiente'::"text" NOT NULL,
    "total" numeric(12,2) DEFAULT 0 NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "comercio_id" "uuid",
    "subtotal" numeric(12,2) DEFAULT 0 NOT NULL,
    CONSTRAINT "orders_status_check" CHECK (("status" = ANY (ARRAY['pendiente'::"text", 'confirmado'::"text", 'en_camino'::"text", 'entregado'::"text", 'cancelado'::"text"])))
);


ALTER TABLE "public"."orders" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."products" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "comercio_id" "uuid" NOT NULL,
    "name" "text" NOT NULL,
    "description" "text",
    "price" numeric(12,2) NOT NULL,
    "stock" integer DEFAULT 0 NOT NULL,
    "image_url" "text",
    "category" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "products_price_check" CHECK (("price" >= (0)::numeric)),
    CONSTRAINT "products_stock_check" CHECK (("stock" >= 0))
);


ALTER TABLE "public"."products" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."profiles" (
    "id" "uuid" NOT NULL,
    "nombre" "text" NOT NULL,
    "apellido" "text" NOT NULL,
    "telefono" "text" NOT NULL,
    "rol" "text" DEFAULT 'cliente'::"text" NOT NULL,
    "terminos_aceptados" boolean DEFAULT false NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    "fecha_registro" timestamp with time zone DEFAULT "now"(),
    "es_admin" boolean DEFAULT false NOT NULL
);


ALTER TABLE "public"."profiles" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."propietarios_autorizados" (
    "user_id" "uuid" NOT NULL,
    "autorizado_en" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."propietarios_autorizados" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."ratings" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "user_id" "uuid" NOT NULL,
    "comercio_id" "uuid" NOT NULL,
    "order_id" "uuid",
    "appointment_id" "uuid",
    "score" smallint NOT NULL,
    "comment" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "ratings_check" CHECK ((("order_id" IS NOT NULL) OR ("appointment_id" IS NOT NULL))),
    CONSTRAINT "ratings_score_check" CHECK ((("score" >= 1) AND ("score" <= 5)))
);


ALTER TABLE "public"."ratings" OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."servicios" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "barberia_id" "uuid" NOT NULL,
    "nombre" "text" NOT NULL,
    "descripcion" "text" DEFAULT ''::"text" NOT NULL,
    "precio" numeric(10,2) NOT NULL,
    "duracion_min" integer NOT NULL,
    "activo" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "servicios_duracion_min_check" CHECK (("duracion_min" > 0)),
    CONSTRAINT "servicios_precio_check" CHECK (("precio" >= (0)::numeric))
);


ALTER TABLE "public"."servicios" OWNER TO "postgres";


ALTER TABLE ONLY "public"."barberias"
    ADD CONSTRAINT "barberias_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."barberos"
    ADD CONSTRAINT "barberos_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."barberos"
    ADD CONSTRAINT "barberos_usuario_id_key" UNIQUE ("usuario_id");



ALTER TABLE ONLY "public"."cart_items"
    ADD CONSTRAINT "cart_items_cart_id_product_id_key" UNIQUE ("cart_id", "product_id");



ALTER TABLE ONLY "public"."cart_items"
    ADD CONSTRAINT "cart_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."carts"
    ADD CONSTRAINT "carts_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_sin_superposicion" EXCLUDE USING "gist" ("barbero_id" WITH =, "tstzrange"("fecha_inicio", "fecha_fin", '[)'::"text") WITH &&) WHERE (("estado" = ANY (ARRAY['pendiente'::"text", 'confirmada'::"text"])));



ALTER TABLE ONLY "public"."horarios"
    ADD CONSTRAINT "horarios_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."notifications"
    ADD CONSTRAINT "notifications_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."order_items"
    ADD CONSTRAINT "order_items_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."orders"
    ADD CONSTRAINT "orders_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."propietarios_autorizados"
    ADD CONSTRAINT "propietarios_autorizados_pkey" PRIMARY KEY ("user_id");



ALTER TABLE ONLY "public"."ratings"
    ADD CONSTRAINT "ratings_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."servicios"
    ADD CONSTRAINT "servicios_pkey" PRIMARY KEY ("id");



CREATE INDEX "idx_barberias_propietario" ON "public"."barberias" USING "btree" ("propietario_id");



CREATE INDEX "idx_barberos_barberia" ON "public"."barberos" USING "btree" ("barberia_id");



CREATE INDEX "idx_citas_barbero_fecha" ON "public"."citas" USING "btree" ("barbero_id", "fecha_inicio");



CREATE INDEX "idx_citas_cliente" ON "public"."citas" USING "btree" ("user_id", "fecha_inicio");



CREATE INDEX "idx_horarios_barbero_dia" ON "public"."horarios" USING "btree" ("barbero_id", "dia");



CREATE INDEX "idx_servicios_barberia" ON "public"."servicios" USING "btree" ("barberia_id");



CREATE UNIQUE INDEX "one_active_cart_per_user" ON "public"."carts" USING "btree" ("user_id") WHERE ("status" = 'activo'::"text");



CREATE UNIQUE INDEX "one_rating_per_order" ON "public"."ratings" USING "btree" ("user_id", "order_id") WHERE ("order_id" IS NOT NULL);



CREATE OR REPLACE TRIGGER "cart_item_price" BEFORE INSERT ON "public"."cart_items" FOR EACH ROW EXECUTE FUNCTION "public"."set_cart_item_price"();



CREATE OR REPLACE TRIGGER "cg_proteger_estado_perfil" BEFORE UPDATE ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."proteger_estado_perfil"();



CREATE OR REPLACE TRIGGER "order_status_notify" AFTER UPDATE OF "status" ON "public"."orders" FOR EACH ROW EXECUTE FUNCTION "public"."notify_order_status"();



ALTER TABLE ONLY "public"."barberias"
    ADD CONSTRAINT "barberias_propietario_id_fkey" FOREIGN KEY ("propietario_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."barberos"
    ADD CONSTRAINT "barberos_barberia_id_fkey" FOREIGN KEY ("barberia_id") REFERENCES "public"."barberias"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."barberos"
    ADD CONSTRAINT "barberos_usuario_id_fkey" FOREIGN KEY ("usuario_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."cart_items"
    ADD CONSTRAINT "cart_items_cart_id_fkey" FOREIGN KEY ("cart_id") REFERENCES "public"."carts"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."cart_items"
    ADD CONSTRAINT "cart_items_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "public"."products"("id");



ALTER TABLE ONLY "public"."carts"
    ADD CONSTRAINT "carts_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_barberia_id_fkey" FOREIGN KEY ("barberia_id") REFERENCES "public"."barberias"("id");



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_barbero_id_fkey" FOREIGN KEY ("barbero_id") REFERENCES "public"."barberos"("id");



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_servicio_id_fkey" FOREIGN KEY ("servicio_id") REFERENCES "public"."servicios"("id");



ALTER TABLE ONLY "public"."citas"
    ADD CONSTRAINT "citas_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."horarios"
    ADD CONSTRAINT "horarios_barbero_id_fkey" FOREIGN KEY ("barbero_id") REFERENCES "public"."barberos"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."notifications"
    ADD CONSTRAINT "notifications_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."order_items"
    ADD CONSTRAINT "order_items_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."orders"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."order_items"
    ADD CONSTRAINT "order_items_product_id_fkey" FOREIGN KEY ("product_id") REFERENCES "public"."products"("id");



ALTER TABLE ONLY "public"."orders"
    ADD CONSTRAINT "orders_comercio_fk" FOREIGN KEY ("comercio_id") REFERENCES "public"."barberias"("id");



ALTER TABLE ONLY "public"."orders"
    ADD CONSTRAINT "orders_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id");



ALTER TABLE ONLY "public"."products"
    ADD CONSTRAINT "products_comercio_fk" FOREIGN KEY ("comercio_id") REFERENCES "public"."barberias"("id");



ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY ("id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."propietarios_autorizados"
    ADD CONSTRAINT "propietarios_autorizados_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ratings"
    ADD CONSTRAINT "ratings_comercio_fk" FOREIGN KEY ("comercio_id") REFERENCES "public"."barberias"("id");



ALTER TABLE ONLY "public"."ratings"
    ADD CONSTRAINT "ratings_order_id_fkey" FOREIGN KEY ("order_id") REFERENCES "public"."orders"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."ratings"
    ADD CONSTRAINT "ratings_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "auth"."users"("id") ON DELETE CASCADE;



ALTER TABLE ONLY "public"."servicios"
    ADD CONSTRAINT "servicios_barberia_id_fkey" FOREIGN KEY ("barberia_id") REFERENCES "public"."barberias"("id") ON DELETE CASCADE;



ALTER TABLE "public"."barberias" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."barberos" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "calificar pedido entregado" ON "public"."ratings" FOR INSERT WITH CHECK ((("auth"."uid"() = "user_id") AND ("order_id" IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM "public"."orders" "o"
  WHERE (("o"."id" = "ratings"."order_id") AND ("o"."user_id" = "auth"."uid"()) AND ("o"."comercio_id" = "ratings"."comercio_id") AND ("o"."status" = 'entregado'::"text"))))));



ALTER TABLE "public"."cart_items" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."carts" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "cg_admin_actualizar_barberias" ON "public"."barberias" FOR UPDATE TO "authenticated" USING ("public"."es_admin_activo"()) WITH CHECK ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_actualizar_perfiles" ON "public"."profiles" FOR UPDATE TO "authenticated" USING ("public"."es_admin_activo"()) WITH CHECK ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_ver_barberias" ON "public"."barberias" FOR SELECT TO "authenticated" USING ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_ver_barberos" ON "public"."barberos" FOR SELECT TO "authenticated" USING ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_ver_perfiles" ON "public"."profiles" FOR SELECT TO "authenticated" USING ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_ver_servicios" ON "public"."servicios" FOR SELECT TO "authenticated" USING ("public"."es_admin_activo"());



CREATE POLICY "cg_admin_ver_todas_citas" ON "public"."citas" FOR SELECT TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."profiles" "p"
  WHERE (("p"."id" = ( SELECT "auth"."uid"() AS "uid")) AND ("p"."rol" = 'admin'::"text") AND ("p"."activo" = true)))));



CREATE POLICY "cg_cliente_cancelar_cita" ON "public"."citas" FOR UPDATE TO "authenticated" USING ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("estado" = ANY (ARRAY['pendiente'::"text", 'confirmada'::"text"])) AND ("fecha_inicio" > "now"()))) WITH CHECK ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("estado" = 'cancelada'::"text")));



CREATE POLICY "cg_cliente_reprogramar_cita" ON "public"."citas" FOR UPDATE TO "authenticated" USING ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("estado" = ANY (ARRAY['pendiente'::"text", 'confirmada'::"text"])) AND ("fecha_inicio" > "now"()))) WITH CHECK ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("estado" = ANY (ARRAY['pendiente'::"text", 'confirmada'::"text"])) AND ("fecha_inicio" > "now"())));



CREATE POLICY "cg_cliente_reserva" ON "public"."citas" FOR INSERT TO "authenticated" WITH CHECK ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("estado" = 'pendiente'::"text") AND ("fecha_inicio" > "now"()) AND (EXISTS ( SELECT 1
   FROM (("public"."barberias" "b"
     JOIN "public"."barberos" "br" ON (("br"."barberia_id" = "b"."id")))
     JOIN "public"."servicios" "s" ON (("s"."barberia_id" = "b"."id")))
  WHERE (("b"."id" = "citas"."barberia_id") AND ("b"."activa" = true) AND ("br"."id" = "citas"."barbero_id") AND ("br"."activo" = true) AND ("s"."id" = "citas"."servicio_id") AND ("s"."activo" = true))))));



CREATE POLICY "cg_crear_barberia" ON "public"."barberias" FOR INSERT TO "authenticated" WITH CHECK ((("propietario_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."propietarios_autorizados" "p"
  WHERE ("p"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_crear_barberos" ON "public"."barberos" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."barberias" "b"
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_crear_horarios" ON "public"."horarios" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM (("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_crear_servicios" ON "public"."servicios" FOR INSERT TO "authenticated" WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."barberias" "b"
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_editar_barberia" ON "public"."barberias" FOR UPDATE TO "authenticated" USING (("propietario_id" = ( SELECT "auth"."uid"() AS "uid"))) WITH CHECK ((("propietario_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."propietarios_autorizados" "p"
  WHERE ("p"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_editar_barberos" ON "public"."barberos" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."barberias" "b"
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_editar_horarios" ON "public"."horarios" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM (("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_editar_servicios" ON "public"."servicios" FOR UPDATE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM ("public"."barberias" "b"
     JOIN "public"."propietarios_autorizados" "p" ON (("p"."user_id" = "b"."propietario_id")))
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_eliminar_barberia" ON "public"."barberias" FOR DELETE TO "authenticated" USING ((("propietario_id" = ( SELECT "auth"."uid"() AS "uid")) AND (EXISTS ( SELECT 1
   FROM "public"."propietarios_autorizados" "p"
  WHERE ("p"."user_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_eliminar_barberos" ON "public"."barberos" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_eliminar_horarios" ON "public"."horarios" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM ("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_eliminar_servicios" ON "public"."servicios" FOR DELETE TO "authenticated" USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid"))))));



CREATE POLICY "cg_ver_autorizacion_propia" ON "public"."propietarios_autorizados" FOR SELECT TO "authenticated" USING (("user_id" = ( SELECT "auth"."uid"() AS "uid")));



CREATE POLICY "cg_ver_barberias" ON "public"."barberias" FOR SELECT TO "authenticated" USING ((("activa" = true) OR ("propietario_id" = ( SELECT "auth"."uid"() AS "uid"))));



CREATE POLICY "cg_ver_barberos" ON "public"."barberos" FOR SELECT TO "authenticated" USING (((("activo" = true) AND (EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."activa" = true))))) OR (EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "barberos"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "cg_ver_citas" ON "public"."citas" FOR SELECT TO "authenticated" USING ((("user_id" = ( SELECT "auth"."uid"() AS "uid")) OR (EXISTS ( SELECT 1
   FROM ("public"."barberias" "b"
     JOIN "public"."profiles" "p" ON (("p"."id" = "b"."propietario_id")))
  WHERE (("b"."id" = "citas"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")) AND ("p"."rol" = 'propietario'::"text") AND ("p"."activo" = true))))));



CREATE POLICY "cg_ver_horarios" ON "public"."horarios" FOR SELECT TO "authenticated" USING (((("activo" = true) AND (EXISTS ( SELECT 1
   FROM ("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("br"."activo" = true) AND ("b"."activa" = true))))) OR (EXISTS ( SELECT 1
   FROM ("public"."barberos" "br"
     JOIN "public"."barberias" "b" ON (("b"."id" = "br"."barberia_id")))
  WHERE (("br"."id" = "horarios"."barbero_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))));



CREATE POLICY "cg_ver_servicios" ON "public"."servicios" FOR SELECT TO "authenticated" USING (((("activo" = true) AND (EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."activa" = true))))) OR (EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "servicios"."barberia_id") AND ("b"."propietario_id" = ( SELECT "auth"."uid"() AS "uid")))))));



ALTER TABLE "public"."citas" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "crear productos de mi barberia" ON "public"."products" FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "products"."comercio_id") AND ("b"."propietario_id" = "auth"."uid"())))));



CREATE POLICY "editar mi calificacion" ON "public"."ratings" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK ((("auth"."uid"() = "user_id") AND ("order_id" IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM "public"."orders" "o"
  WHERE (("o"."id" = "ratings"."order_id") AND ("o"."user_id" = "auth"."uid"()) AND ("o"."comercio_id" = "ratings"."comercio_id") AND ("o"."status" = 'entregado'::"text"))))));



CREATE POLICY "editar productos de mi barberia" ON "public"."products" FOR UPDATE USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "products"."comercio_id") AND ("b"."propietario_id" = "auth"."uid"()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "products"."comercio_id") AND ("b"."propietario_id" = "auth"."uid"())))));



CREATE POLICY "editar propio perfil" ON "public"."profiles" FOR UPDATE TO "authenticated" USING (("auth"."uid"() = "id")) WITH CHECK (("auth"."uid"() = "id"));



ALTER TABLE "public"."horarios" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "items de mi carrito" ON "public"."cart_items" USING ((EXISTS ( SELECT 1
   FROM "public"."carts" "c"
  WHERE (("c"."id" = "cart_items"."cart_id") AND ("c"."user_id" = "auth"."uid"()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM "public"."carts" "c"
  WHERE (("c"."id" = "cart_items"."cart_id") AND ("c"."user_id" = "auth"."uid"())))));



CREATE POLICY "marcar mis notificaciones" ON "public"."notifications" FOR UPDATE USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



CREATE POLICY "mi carrito" ON "public"."carts" USING (("auth"."uid"() = "user_id")) WITH CHECK (("auth"."uid"() = "user_id"));



ALTER TABLE "public"."notifications" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."order_items" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."orders" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."products" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."propietarios_autorizados" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."ratings" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."servicios" ENABLE ROW LEVEL SECURITY;


CREATE POLICY "ver calificaciones" ON "public"."ratings" FOR SELECT USING (true);



CREATE POLICY "ver items de mis pedidos" ON "public"."order_items" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM "public"."orders" "o"
  WHERE (("o"."id" = "order_items"."order_id") AND ("o"."user_id" = "auth"."uid"())))));



CREATE POLICY "ver items de pedidos de mi barberia" ON "public"."order_items" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM ("public"."orders" "o"
     JOIN "public"."barberias" "b" ON (("b"."id" = "o"."comercio_id")))
  WHERE (("o"."id" = "order_items"."order_id") AND ("b"."propietario_id" = "auth"."uid"())))));



CREATE POLICY "ver mis notificaciones" ON "public"."notifications" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "ver mis pedidos" ON "public"."orders" FOR SELECT USING (("auth"."uid"() = "user_id"));



CREATE POLICY "ver pedidos de mi barberia" ON "public"."orders" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "orders"."comercio_id") AND ("b"."propietario_id" = "auth"."uid"())))));



CREATE POLICY "ver productos activos" ON "public"."products" FOR SELECT USING (("is_active" = true));



CREATE POLICY "ver productos de mi barberia" ON "public"."products" FOR SELECT USING ((EXISTS ( SELECT 1
   FROM "public"."barberias" "b"
  WHERE (("b"."id" = "products"."comercio_id") AND ("b"."propietario_id" = "auth"."uid"())))));



CREATE POLICY "ver propio perfil" ON "public"."profiles" FOR SELECT TO "authenticated" USING (("auth"."uid"() = "id"));



GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancel_order"("p_order" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancel_order"("p_order" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancel_order"("p_order" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."cancelar_mi_cita"("p_cita_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."cancelar_mi_cita"("p_cita_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."cancelar_mi_cita"("p_cita_id" "uuid") TO "service_role";



GRANT ALL ON FUNCTION "public"."crear_perfil"() TO "anon";
GRANT ALL ON FUNCTION "public"."crear_perfil"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."crear_perfil"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_order_from_cart"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_order_from_cart"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_order_from_cart"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."es_admin_activo"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."es_admin_activo"() TO "anon";
GRANT ALL ON FUNCTION "public"."es_admin_activo"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."es_admin_activo"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."gestionar_estado_cita"("p_cita_id" "uuid", "p_nuevo_estado" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."gestionar_estado_cita"("p_cita_id" "uuid", "p_nuevo_estado" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."gestionar_estado_cita"("p_cita_id" "uuid", "p_nuevo_estado" "text") TO "service_role";



GRANT ALL ON FUNCTION "public"."notify_order_status"() TO "anon";
GRANT ALL ON FUNCTION "public"."notify_order_status"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."notify_order_status"() TO "service_role";



GRANT ALL ON FUNCTION "public"."proteger_estado_perfil"() TO "anon";
GRANT ALL ON FUNCTION "public"."proteger_estado_perfil"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."proteger_estado_perfil"() TO "service_role";



GRANT ALL ON FUNCTION "public"."set_cart_item_price"() TO "anon";
GRANT ALL ON FUNCTION "public"."set_cart_item_price"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_cart_item_price"() TO "service_role";



REVOKE ALL ON FUNCTION "public"."update_order_status"("p_order" "uuid", "p_status" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."update_order_status"("p_order" "uuid", "p_status" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."update_order_status"("p_order" "uuid", "p_status" "text") TO "service_role";



GRANT ALL ON TABLE "public"."barberias" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."barberias" TO "authenticated";



GRANT ALL ON TABLE "public"."barberos" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."barberos" TO "authenticated";



GRANT ALL ON TABLE "public"."cart_items" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."cart_items" TO "authenticated";



GRANT ALL ON TABLE "public"."carts" TO "service_role";
GRANT SELECT,INSERT ON TABLE "public"."carts" TO "authenticated";



GRANT ALL ON TABLE "public"."citas" TO "service_role";
GRANT SELECT ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("user_id") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("barberia_id") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("barbero_id") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("servicio_id") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("fecha_inicio"),UPDATE("fecha_inicio") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("fecha_fin"),UPDATE("fecha_fin") ON TABLE "public"."citas" TO "authenticated";



GRANT INSERT("estado") ON TABLE "public"."citas" TO "authenticated";



GRANT ALL ON TABLE "public"."horarios" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."horarios" TO "authenticated";



GRANT ALL ON TABLE "public"."notifications" TO "service_role";
GRANT SELECT ON TABLE "public"."notifications" TO "authenticated";



GRANT UPDATE("is_read") ON TABLE "public"."notifications" TO "authenticated";



GRANT ALL ON TABLE "public"."order_items" TO "service_role";
GRANT SELECT ON TABLE "public"."order_items" TO "authenticated";



GRANT ALL ON TABLE "public"."orders" TO "service_role";
GRANT SELECT ON TABLE "public"."orders" TO "authenticated";



GRANT ALL ON TABLE "public"."products" TO "service_role";
GRANT SELECT ON TABLE "public"."products" TO "anon";
GRANT SELECT,INSERT,UPDATE ON TABLE "public"."products" TO "authenticated";



GRANT ALL ON TABLE "public"."profiles" TO "service_role";
GRANT SELECT ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("nombre") ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("apellido") ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("telefono") ON TABLE "public"."profiles" TO "authenticated";



GRANT UPDATE("activo") ON TABLE "public"."profiles" TO "authenticated";



GRANT ALL ON TABLE "public"."propietarios_autorizados" TO "service_role";
GRANT SELECT ON TABLE "public"."propietarios_autorizados" TO "authenticated";



GRANT ALL ON TABLE "public"."ratings" TO "service_role";
GRANT SELECT ON TABLE "public"."ratings" TO "anon";
GRANT SELECT,INSERT ON TABLE "public"."ratings" TO "authenticated";



GRANT ALL ON TABLE "public"."servicios" TO "service_role";
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE "public"."servicios" TO "authenticated";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";








