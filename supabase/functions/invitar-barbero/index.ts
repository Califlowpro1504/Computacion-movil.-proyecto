import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";

export default {
  fetch: withSupabase({ auth: "user" }, async (req, ctx) => {
    let invitacionEnviada = false;

    try {
      const usuarioId = ctx.userClaims?.id;

      if (!usuarioId) {
        return Response.json(
          { error: "No se pudo identificar al usuario." },
          { status: 401 },
        );
      }

      const body = await req.json();

      const barberiaId = String(body.barberiaId ?? "").trim();
      const barberoId = String(body.barberoId ?? "").trim();
      const email = String(body.email ?? "").trim().toLowerCase();
      const telefono = String(body.telefono ?? "").trim();
      const redirectTo = String(body.redirectTo ?? "").trim();

      if (!barberiaId || !barberoId || !email || !telefono) {
        return Response.json(
          { error: "Faltan datos obligatorios." },
          { status: 400 },
        );
      }

      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        return Response.json(
          { error: "El correo electrónico no es válido." },
          { status: 400 },
        );
      }

      if (!/^[+0-9\s()-]{7,20}$/.test(telefono)) {
        return Response.json(
          { error: "El teléfono no es válido." },
          { status: 400 },
        );
      }

      const redireccionesPermitidas = [
        "com.example.computacionmovilproyecto://auth-callback",
        "http://localhost:5000",
      ];

      if (!redireccionesPermitidas.includes(redirectTo)) {
        return Response.json(
          { error: "La dirección de redirección no está permitida." },
          { status: 400 },
        );
      }

      // 1. Validar el perfil del propietario.
      const { data: perfil, error: perfilError } = await ctx.supabase
        .from("profiles")
        .select("rol, activo")
        .eq("id", usuarioId)
        .maybeSingle();

      if (perfilError || !perfil) {
        return Response.json(
          { error: "No se pudo validar el perfil del propietario." },
          { status: 403 },
        );
      }

      if (perfil.rol !== "propietario" || perfil.activo !== true) {
        return Response.json(
          { error: "Solo un propietario activo puede invitar barberos." },
          { status: 403 },
        );
      }

      // 2. Comprobar autorización.
      const { data: autorizacion, error: autorizacionError } =
        await ctx.supabase
          .from("propietarios_autorizados")
          .select("user_id")
          .eq("user_id", usuarioId)
          .maybeSingle();

      if (autorizacionError || !autorizacion) {
        return Response.json(
          { error: "El propietario no está autorizado." },
          { status: 403 },
        );
      }

      // 3. Verificar que la barbería pertenece al propietario.
      const { data: barberia, error: barberiaError } =
        await ctx.supabase
          .from("barberias")
          .select("id, activa")
          .eq("id", barberiaId)
          .eq("propietario_id", usuarioId)
          .maybeSingle();

      if (barberiaError || !barberia || barberia.activa !== true) {
        return Response.json(
          {
            error:
              "La barbería no existe, no te pertenece o está inactiva.",
          },
          { status: 403 },
        );
      }

      // 4. Verificar que el registro del barbero está disponible.
      const { data: barbero, error: barberoError } =
        await ctx.supabase
          .from("barberos")
          .select("id, nombre, apellido, activo, usuario_id")
          .eq("id", barberoId)
          .eq("barberia_id", barberiaId)
          .maybeSingle();

      if (barberoError || !barbero) {
        return Response.json(
          { error: "No se encontró el barbero en esta barbería." },
          { status: 404 },
        );
      }

      if (barbero.activo !== true) {
        return Response.json(
          { error: "No puedes invitar a un barbero inactivo." },
          { status: 400 },
        );
      }

      if (barbero.usuario_id) {
        return Response.json(
          { error: "Este barbero ya tiene una cuenta vinculada." },
          { status: 409 },
        );
      }

      // 5. Crear la cuenta y enviar el correo.
      const { data: invitacion, error: invitacionError } =
        await ctx.supabaseAdmin.auth.admin.inviteUserByEmail(email, {
          redirectTo,
          data: {
            nombre: barbero.nombre,
            apellido: barbero.apellido,
            telefono,
          },
        });

      if (invitacionError || !invitacion?.user) {
        throw new Error(
          invitacionError?.message ??
            "No se pudo enviar el correo de invitación.",
        );
      }

      invitacionEnviada = true;

      // 6. Asignar el rol y vincular la cuenta en una sola transacción.
      const { error: vinculacionError } =
        await ctx.supabaseAdmin.rpc("vincular_cuenta_barbero", {
          p_usuario_id: invitacion.user.id,
          p_propietario_id: usuarioId,
          p_barberia_id: barberiaId,
          p_barbero_id: barberoId,
        });

      if (vinculacionError) {
        console.error(
          "La invitación fue enviada, pero falló la vinculación:",
          vinculacionError.message,
        );

        return Response.json(
          {
            ok: false,
            invitacionEnviada: true,
            error:
              "El correo fue enviado, pero no se pudo vincular la cuenta. Se requiere revisar la vinculación antes de volver a invitar.",
          },
          { status: 502 },
        );
      }

      return Response.json({
        ok: true,
        invitacionEnviada: true,
        mensaje: "Invitación enviada y cuenta vinculada correctamente.",
        email,
      });
    } catch (error) {
      console.error("Error al invitar barbero:", error);

      return Response.json(
        {
          ok: false,
          invitacionEnviada,
          error: invitacionEnviada
            ? "La invitación fue enviada, pero ocurrió un error posterior. Se requiere revisar la vinculación."
            : error instanceof Error
              ? error.message
              : "Ocurrió un error al procesar la invitación.",
        },
        { status: invitacionEnviada ? 502 : 500 },
      );
    }
  }),
};
