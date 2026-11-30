import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Panel del barbero: consulta de sus citas asignadas.
class CitasBarberoScreen extends StatefulWidget {
  const CitasBarberoScreen({super.key, required this.onSignOut});

  final Future<void> Function() onSignOut;

  @override
  State<CitasBarberoScreen> createState() => _CitasBarberoScreenState();
}

class _CitasBarberoScreenState extends State<CitasBarberoScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  late Future<List<_CitaBarbero>> _citasFuture;

  @override
  void initState() {
    super.initState();
    _citasFuture = _cargarCitas();
  }

  Future<List<_CitaBarbero>> _cargarCitas() async {
    final dynamic respuesta = await _supabase.rpc('citas_del_barbero');

    if (respuesta is! List) return const <_CitaBarbero>[];

    return List<dynamic>.from(respuesta)
        .whereType<Map>()
        .map((fila) => _CitaBarbero.fromMap(Map<String, dynamic>.from(fila)))
        .toList();
  }

  void _recargar() {
    setState(() {
      _citasFuture = _cargarCitas();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Panel del barbero'),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _recargar,
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Cerrar sesión',
              onPressed: () => widget.onSignOut(),
              icon: const Icon(Icons.logout),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Próximas'),
              Tab(text: 'Historial'),
            ],
          ),
        ),
        body: SafeArea(
          child: FutureBuilder<List<_CitaBarbero>>(
            future: _citasFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              if (snapshot.hasError) {
                return _buildMensaje(Icons.error_outline,
                    'No se pudieron cargar tus citas.', mostrarReintentar: true);
              }

              final citas = snapshot.data ?? const <_CitaBarbero>[];
              final ahora = DateTime.now();

              final proximas = citas
                  .where((c) =>
                      c.fechaFin.isAfter(ahora) &&
                      (c.estado == 'pendiente' || c.estado == 'confirmada'))
                  .toList();

              final historial = citas.where((c) => !proximas.contains(c)).toList()
                ..sort((a, b) => b.fechaInicio.compareTo(a.fechaInicio));

              return TabBarView(
                children: [
                  _buildLista(proximas, 'No tienes citas próximas asignadas.'),
                  _buildLista(historial, 'Todavía no tienes citas en el historial.'),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLista(List<_CitaBarbero> citas, String mensajeVacio) {
    return RefreshIndicator(
      onRefresh: () async {
        _recargar();
        await _citasFuture;
      },
      child: citas.isEmpty
          ? ListView(
              children: [
                const SizedBox(height: 120),
                _buildMensaje(Icons.content_cut, mensajeVacio),
              ],
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: citas.length,
              separatorBuilder: (context, index) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _buildTarjeta(citas[index]),
            ),
    );
  }

  Widget _buildTarjeta(_CitaBarbero cita) {
    final theme = Theme.of(context);
    final colorEstado = _colorEstado(cita.estado, theme);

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
                  child: Text(cita.servicio,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: colorEstado.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colorEstado),
                  ),
                  child: Text(_nombreEstado(cita.estado),
                      style: theme.textTheme.labelMedium?.copyWith(color: colorEstado)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildDato(Icons.person_outline, cita.cliente),
            _buildDato(
              Icons.event_outlined,
              '${_formatearFecha(cita.fechaInicio)} · '
              '${_formatearHora(cita.fechaInicio)} - ${_formatearHora(cita.fechaFin)}',
            ),
            _buildDato(Icons.store_outlined, cita.barberia),
          ],
        ),
      ),
    );
  }

  Widget _buildDato(IconData icono, String texto) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(icono, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(texto)),
        ],
      ),
    );
  }

  Widget _buildMensaje(IconData icono, String mensaje, {bool mostrarReintentar = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 48),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center),
            if (mostrarReintentar) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _recargar,
                icon: const Icon(Icons.refresh),
                label: const Text('Intentar nuevamente'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _nombreEstado(String estado) {
    switch (estado) {
      case 'pendiente':
        return 'Pendiente';
      case 'confirmada':
        return 'Confirmada';
      case 'completada':
        return 'Completada';
      case 'cancelada':
        return 'Cancelada';
      default:
        return estado;
    }
  }

  static Color _colorEstado(String estado, ThemeData theme) {
    switch (estado) {
      case 'pendiente':
        return Colors.orange;
      case 'confirmada':
        return Colors.lightBlue;
      case 'completada':
        return Colors.green;
      case 'cancelada':
        return theme.colorScheme.error;
      default:
        return theme.colorScheme.primary;
    }
  }

  static String _formatearFecha(DateTime fecha) {
    final dia = fecha.day.toString().padLeft(2, '0');
    final mes = fecha.month.toString().padLeft(2, '0');
    return '$dia/$mes/${fecha.year}';
  }

  static String _formatearHora(DateTime fecha) {
    final hora = fecha.hour.toString().padLeft(2, '0');
    final minuto = fecha.minute.toString().padLeft(2, '0');
    return '$hora:$minuto';
  }
}

class _CitaBarbero {
  const _CitaBarbero({
    required this.id,
    required this.fechaInicio,
    required this.fechaFin,
    required this.estado,
    required this.cliente,
    required this.servicio,
    required this.barberia,
  });

  factory _CitaBarbero.fromMap(Map<String, dynamic> mapa) {
    String texto(dynamic valor, String porDefecto) {
      final t = valor?.toString().trim() ?? '';
      return t.isEmpty ? porDefecto : t;
    }

    return _CitaBarbero(
      id: mapa['id'].toString(),
      fechaInicio: DateTime.parse(mapa['fecha_inicio'].toString()).toLocal(),
      fechaFin: DateTime.parse(mapa['fecha_fin'].toString()).toLocal(),
      estado: texto(mapa['estado'], 'pendiente'),
      cliente: texto(mapa['cliente'], 'Cliente'),
      servicio: texto(mapa['servicio'], 'Servicio'),
      barberia: texto(mapa['barberia'], 'Barbería'),
    );
  }

  final String id;
  final DateTime fechaInicio;
  final DateTime fechaFin;
  final String estado;
  final String cliente;
  final String servicio;
  final String barberia;
}