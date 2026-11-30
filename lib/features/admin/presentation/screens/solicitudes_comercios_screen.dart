import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// RF-010 / RF-032: Revisión de solicitudes de comercios.
class SolicitudesComerciosScreen extends StatefulWidget {
  const SolicitudesComerciosScreen({super.key});

  @override
  State<SolicitudesComerciosScreen> createState() =>
      _SolicitudesComerciosScreenState();
}

class _SolicitudesComerciosScreenState
    extends State<SolicitudesComerciosScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  late Future<List<Map<String, dynamic>>> _future;

  String _filtro = 'pendiente';

  final Set<String> _procesando = {};

  static const Map<String, String> _filtros = {
    'pendiente': 'Pendientes',
    'aprobado': 'Aprobados',
    'rechazado': 'Rechazados',
    'todos': 'Todos',
  };

  @override
  void initState() {
    super.initState();
    _future = _cargar();
  }

  Future<List<Map<String, dynamic>>> _cargar() async {
    final barberias = await _supabase
        .from('barberias')
        .select(
          'id, nombre, direccion, telefono, activa, propietario_id, '
          'estado_solicitud, observacion_admin, fecha_revision, created_at',
        )
        .order('created_at', ascending: false);

    final perfiles = await _supabase
        .from('profiles')
        .select('id, nombre, apellido, telefono');

    final perfilesPorId = <String, Map<String, dynamic>>{
      for (final p in perfiles) p['id'].toString(): Map<String, dynamic>.from(p),
    };

    return barberias.map<Map<String, dynamic>>((b) {
      final fila = Map<String, dynamic>.from(b);
      final perfil = perfilesPorId[fila['propietario_id'].toString()];
      fila['responsable'] = perfil == null
          ? 'Sin información'
          : '${perfil['nombre'] ?? ''} ${perfil['apellido'] ?? ''}'.trim();
      return fila;
    }).toList();
  }

  void _recargar() {
    setState(() {
      _future = _cargar();
    });
  }

  Future<void> _revisar(Map<String, dynamic> comercio, String decision) async {
    final aprobar = decision == 'aprobado';

    final observacion = await showDialog<String>(
      context: context,
      builder: (context) => _ObservacionDialog(
        titulo: aprobar ? 'Aprobar comercio' : 'Rechazar comercio',
        nombre: comercio['nombre']?.toString() ?? '',
        obligatoria: !aprobar,
        textoBoton: aprobar ? 'Aprobar' : 'Rechazar',
      ),
    );

    if (observacion == null || !mounted) return;

    final id = comercio['id'].toString();

    setState(() {
      _procesando.add(id);
    });

    try {
      await _supabase.rpc(
        'revisar_comercio',
        params: {
          'p_barberia_id': id,
          'p_decision': decision,
          'p_observacion': observacion,
        },
      );

      if (!mounted) return;

      _recargar();
      _mensaje(aprobar
          ? 'Comercio aprobado. Ya está activo en CUT & GO.'
          : 'Solicitud rechazada.');
    } catch (error) {
      if (!mounted) return;
      var texto = 'No se pudo guardar la revisión.';
      if (error is PostgrestException && error.message.isNotEmpty) {
        texto = error.message;
      }
      _mensaje(texto);
    } finally {
      if (mounted) {
        setState(() {
          _procesando.remove(id);
        });
      }
    }
  }

  void _mensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Solicitudes de comercios'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _recargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  for (final entrada in _filtros.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(entrada.value),
                        selected: _filtro == entrada.key,
                        onSelected: (_) {
                          setState(() {
                            _filtro = entrada.key;
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, size: 48),
                            const SizedBox(height: 12),
                            const Text(
                              'No se pudieron cargar las solicitudes.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _recargar,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Intentar nuevamente'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final todos = snapshot.data ?? const [];
                  final lista = _filtro == 'todos'
                      ? todos
                      : todos
                          .where((c) =>
                              (c['estado_solicitud'] ?? 'aprobado') == _filtro)
                          .toList();

                  if (lista.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No hay solicitudes en este estado.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: () async {
                      _recargar();
                      await _future;
                    },
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: lista.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) =>
                          _buildTarjeta(lista[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTarjeta(Map<String, dynamic> c) {
    final theme = Theme.of(context);
    final estado = (c['estado_solicitud'] ?? 'aprobado').toString();
    final color = _colorEstado(estado, theme);
    final procesando = _procesando.contains(c['id'].toString());
    final observacion = c['observacion_admin']?.toString().trim() ?? '';
    final fechaRevision = DateTime.tryParse(
      c['fecha_revision']?.toString() ?? '',
    )?.toLocal();
    final fechaSolicitud = DateTime.tryParse(
      c['created_at']?.toString() ?? '',
    )?.toLocal();

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c['nombre']?.toString() ?? '',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color),
                  ),
                  child: Text(
                    _nombreEstado(estado),
                    style: theme.textTheme.labelMedium?.copyWith(color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _dato(Icons.person_outline, 'Responsable: ${c['responsable']}'),
            _dato(Icons.place_outlined, c['direccion']?.toString() ?? ''),
            _dato(
              Icons.phone_outlined,
              (c['telefono']?.toString().trim().isNotEmpty ?? false)
                  ? c['telefono'].toString()
                  : 'Sin teléfono',
            ),
            if (fechaSolicitud != null)
              _dato(
                Icons.event_outlined,
                'Solicitud: ${_formatearFecha(fechaSolicitud)}',
              ),
            if (fechaRevision != null)
              _dato(
                Icons.fact_check_outlined,
                'Revisado: ${_formatearFecha(fechaRevision)}',
              ),
            if (observacion.isNotEmpty)
              _dato(Icons.comment_outlined, 'Observación: $observacion'),
            const SizedBox(height: 12),
            if (procesando)
              const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (estado != 'rechazado')
                    OutlinedButton.icon(
                      onPressed: () => _revisar(c, 'rechazado'),
                      icon: const Icon(Icons.close),
                      label: const Text('Rechazar'),
                    ),
                  if (estado != 'aprobado')
                    FilledButton.icon(
                      onPressed: () => _revisar(c, 'aprobado'),
                      icon: const Icon(Icons.check),
                      label: const Text('Aprobar'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _dato(IconData icono, String texto) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(texto)),
        ],
      ),
    );
  }

  static String _nombreEstado(String estado) {
    switch (estado) {
      case 'pendiente':
        return 'Pendiente';
      case 'rechazado':
        return 'Rechazado';
      default:
        return 'Aprobado';
    }
  }

  static Color _colorEstado(String estado, ThemeData theme) {
    switch (estado) {
      case 'pendiente':
        return Colors.orange;
      case 'rechazado':
        return theme.colorScheme.error;
      default:
        return Colors.green;
    }
  }

  static String _formatearFecha(DateTime f) {
    final d = f.day.toString().padLeft(2, '0');
    final m = f.month.toString().padLeft(2, '0');
    final h = f.hour.toString().padLeft(2, '0');
    final min = f.minute.toString().padLeft(2, '0');
    return '$d/$m/${f.year} $h:$min';
  }
}

class _ObservacionDialog extends StatefulWidget {
  const _ObservacionDialog({
    required this.titulo,
    required this.nombre,
    required this.obligatoria,
    required this.textoBoton,
  });

  final String titulo;
  final String nombre;
  final bool obligatoria;
  final String textoBoton;

  @override
  State<_ObservacionDialog> createState() => _ObservacionDialogState();
}

class _ObservacionDialogState extends State<_ObservacionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.titulo),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.nombre),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              maxLength: 300,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: widget.obligatoria
                    ? 'Motivo del rechazo'
                    : 'Observación (opcional)',
              ),
              validator: (valor) {
                if (widget.obligatoria && (valor?.trim().isEmpty ?? true)) {
                  return 'Indica el motivo del rechazo.';
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.pop(context, _controller.text.trim());
          },
          child: Text(widget.textoBoton),
        ),
      ],
    );
  }
}