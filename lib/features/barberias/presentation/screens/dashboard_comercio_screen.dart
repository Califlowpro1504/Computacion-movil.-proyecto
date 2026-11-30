import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// RF-030: Dashboard del comercio.
class DashboardComercioScreen extends StatefulWidget {
  const DashboardComercioScreen({super.key});

  @override
  State<DashboardComercioScreen> createState() =>
      _DashboardComercioScreenState();
}

class _DashboardComercioScreenState extends State<DashboardComercioScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _cargar();
  }

  Future<Map<String, dynamic>> _cargar() async {
    final dynamic respuesta = await _supabase.rpc('dashboard_comercio');
    if (respuesta is Map) return Map<String, dynamic>.from(respuesta);
    throw Exception('Respuesta inesperada del servidor.');
  }

  void _recargar() {
    setState(() {
      _future = _cargar();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard del comercio'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _recargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Map<String, dynamic>>(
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
                        'No se pudo cargar el dashboard.',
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

            final d = snapshot.data ?? const <String, dynamic>{};
            final calificacion = d['calificacion'];

            return RefreshIndicator(
              onRefresh: () async {
                _recargar();
                await _future;
              },
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _seccion('Ventas y pedidos'),
                  _grid([
                    _Metrica('Ventas', Icons.attach_money,
                        _moneda(_num(d['ventas'])), 'Pedidos entregados'),
                    _Metrica('Pedidos pendientes', Icons.pending_actions,
                        '${_int(d['pedidos_pendientes'])}', null),
                    _Metrica('Pedidos completados', Icons.task_alt,
                        '${_int(d['pedidos_completados'])}', null),
                    _Metrica(
                      'Calificación',
                      Icons.star_outline,
                      calificacion == null
                          ? 'Sin datos'
                          : _num(calificacion).toStringAsFixed(1),
                      '${_int(d['total_resenas'])} reseñas',
                    ),
                  ]),
                  const SizedBox(height: 20),
                  _seccion('Productos'),
                  _grid([
                    _Metrica('Productos', Icons.inventory_2_outlined,
                        '${_int(d['productos'])}', null),
                    _Metrica('Inventario', Icons.warehouse_outlined,
                        '${_int(d['inventario'])}', 'Unidades disponibles'),
                  ]),
                  const SizedBox(height: 20),
                  _seccion('Barbería'),
                  _grid([
                    _Metrica('Citas de hoy', Icons.today_outlined,
                        '${_int(d['citas_hoy'])}', null),
                    _Metrica('Citas pendientes', Icons.schedule,
                        '${_int(d['citas_pendientes'])}', 'Por confirmar'),
                    _Metrica('Citas completadas', Icons.check_circle_outline,
                        '${_int(d['citas_completadas'])}', null),
                    _Metrica('Barberos activos', Icons.content_cut,
                        '${_int(d['barberos_activos'])}', null),
                    _Metrica('Servicios activos', Icons.design_services_outlined,
                        '${_int(d['servicios_activos'])}', null),
                  ]),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _seccion(String titulo) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        titulo,
        style: Theme.of(context)
            .textTheme
            .titleLarge
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _grid(List<_Metrica> metricas) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = constraints.maxWidth >= 700 ? 3 : 2;
        const espacio = 12.0;
        final ancho =
            (constraints.maxWidth - espacio * (columnas - 1)) / columnas;

        return Wrap(
          spacing: espacio,
          runSpacing: espacio,
          children: [
            for (final m in metricas)
              SizedBox(width: ancho, child: _tarjeta(m)),
          ],
        );
      },
    );
  }

  Widget _tarjeta(_Metrica m) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(m.icono, color: theme.colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              m.valor,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(m.titulo, style: theme.textTheme.bodyMedium),
            if (m.detalle != null) ...[
              const SizedBox(height: 2),
              Text(m.detalle!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  static num _num(dynamic v) => v is num ? v : (num.tryParse('$v') ?? 0);

  static int _int(dynamic v) => _num(v).round();

  static String _moneda(num valor) {
    final digitos = valor.round().abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digitos.length; i++) {
      if (i > 0 && (digitos.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digitos[i]);
    }
    return '\$ $buffer';
  }
}

class _Metrica {
  const _Metrica(this.titulo, this.icono, this.valor, this.detalle);

  final String titulo;
  final IconData icono;
  final String valor;
  final String? detalle;
}