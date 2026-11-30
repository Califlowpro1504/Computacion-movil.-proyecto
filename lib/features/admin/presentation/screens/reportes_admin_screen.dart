import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// RF-034: Reportes administrativos.
class ReportesAdminScreen extends StatefulWidget {
  const ReportesAdminScreen({super.key});

  @override
  State<ReportesAdminScreen> createState() => _ReportesAdminScreenState();
}

class _ReportesAdminScreenState extends State<ReportesAdminScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  late Future<Map<String, dynamic>> _reporteFuture;

  DateTimeRange? _rango;

  static const Map<String, String> _nombresEstadoCita = {
    'pendiente': 'Pendientes',
    'confirmada': 'Confirmadas',
    'completada': 'Completadas',
    'cancelada': 'Canceladas',
  };

  static const Map<String, String> _nombresEstadoPedido = {
    'pendiente': 'Pendientes',
    'confirmado': 'Confirmados',
    'en_camino': 'En camino',
    'entregado': 'Entregados',
    'cancelado': 'Cancelados',
  };

  @override
  void initState() {
    super.initState();
    _reporteFuture = _cargarReporte();
  }

  Future<Map<String, dynamic>> _cargarReporte() async {
    final params = <String, dynamic>{};

    final rango = _rango;
    if (rango != null) {
      final desde = DateTime(rango.start.year, rango.start.month, rango.start.day);
      final hasta = DateTime(rango.end.year, rango.end.month, rango.end.day)
          .add(const Duration(days: 1));

      params['p_desde'] = desde.toUtc().toIso8601String();
      params['p_hasta'] = hasta.toUtc().toIso8601String();
    }

    final dynamic respuesta = await _supabase.rpc('reporte_admin', params: params);

    if (respuesta is Map) {
      return Map<String, dynamic>.from(respuesta);
    }

    throw Exception('Respuesta inesperada del servidor.');
  }

  void _recargar() {
    setState(() {
      _reporteFuture = _cargarReporte();
    });
  }

  Future<void> _seleccionarRango() async {
    final ahora = DateTime.now();

    final rango = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 3),
      lastDate: DateTime(ahora.year + 1, 12, 31),
      initialDateRange: _rango,
      helpText: 'Filtrar por fechas',
      cancelText: 'Cancelar',
      confirmText: 'Aplicar',
      saveText: 'Aplicar',
    );

    if (rango == null || !mounted) return;

    setState(() {
      _rango = rango;
      _reporteFuture = _cargarReporte();
    });
  }

  void _limpiarFiltros() {
    setState(() {
      _rango = null;
      _reporteFuture = _cargarReporte();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes administrativos'),
        actions: [
          IconButton(
            tooltip: 'Consultar reporte',
            onPressed: _recargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _reporteFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            if (snapshot.hasError) {
              return _buildError(snapshot.error);
            }

            final datos = snapshot.data ?? const <String, dynamic>{};

            return RefreshIndicator(
              onRefresh: () async {
                _recargar();
                await _reporteFuture;
              },
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _buildFiltros(),
                  const SizedBox(height: 20),
                  _buildIndicadores(datos),
                  const SizedBox(height: 24),
                  _buildDesglose('Citas por estado', Icons.calendar_month_outlined,
                      datos['citas_por_estado'], _nombresEstadoCita),
                  const SizedBox(height: 16),
                  _buildDesglose('Pedidos por estado', Icons.receipt_long_outlined,
                      datos['pedidos_por_estado'], _nombresEstadoPedido),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFiltros() {
    final theme = Theme.of(context);
    final rango = _rango;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              rango == null
                  ? 'Mostrando todo el historial'
                  : 'Del ${_formatearFecha(rango.start)} al ${_formatearFecha(rango.end)}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text('El filtro aplica a pedidos, ventas y citas.',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _seleccionarRango,
                  icon: const Icon(Icons.filter_alt_outlined),
                  label: const Text('Filtrar'),
                ),
                if (rango != null)
                  TextButton.icon(
                    onPressed: _limpiarFiltros,
                    icon: const Icon(Icons.clear),
                    label: const Text('Limpiar filtros'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIndicadores(Map<String, dynamic> datos) {
    final indicadores = <_Indicador>[
      _Indicador('Total de usuarios', Icons.people_outline,
          _entero(datos['total_usuarios']).toString(),
          '${_entero(datos['usuarios_activos'])} activos'),
      _Indicador('Total de comercios', Icons.store_outlined,
          _entero(datos['total_comercios']).toString(), null),
      _Indicador('Comercios activos', Icons.storefront,
          _entero(datos['comercios_activos']).toString(), null),
      _Indicador('Productos registrados', Icons.inventory_2_outlined,
          _entero(datos['productos_registrados']).toString(), null),
      _Indicador('Total de pedidos', Icons.receipt_long_outlined,
          _entero(datos['total_pedidos']).toString(), null),
      _Indicador('Ventas', Icons.attach_money,
          _formatearMoneda(_numero(datos['ventas'])), 'Pedidos entregados'),
      _Indicador('Total de citas', Icons.calendar_month_outlined,
          _entero(datos['total_citas']).toString(), null),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columnas = constraints.maxWidth >= 700 ? 3 : 2;
        const espacio = 12.0;
        final ancho = (constraints.maxWidth - espacio * (columnas - 1)) / columnas;

        return Wrap(
          spacing: espacio,
          runSpacing: espacio,
          children: [
            for (final indicador in indicadores)
              SizedBox(width: ancho, child: _buildTarjeta(indicador)),
          ],
        );
      },
    );
  }

  Widget _buildTarjeta(_Indicador indicador) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(indicador.icono, color: theme.colorScheme.primary),
            const SizedBox(height: 10),
            Text(
              indicador.valor,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(indicador.titulo, style: theme.textTheme.bodyMedium),
            if (indicador.detalle != null) ...[
              const SizedBox(height: 2),
              Text(indicador.detalle!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDesglose(String titulo, IconData icono, dynamic valores,
      Map<String, String> nombres) {
    final theme = Theme.of(context);
    final mapa = valores is Map
        ? Map<String, dynamic>.from(valores)
        : const <String, dynamic>{};

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: Icon(icono),
              title: Text(titulo,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            ),
            if (mapa.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text('No hay registros en este periodo.'),
              )
            else
              for (final entrada in nombres.entries)
                if (mapa.containsKey(entrada.key))
                  ListTile(
                    dense: true,
                    title: Text(entrada.value),
                    trailing: Text(_entero(mapa[entrada.key]).toString(),
                        style: theme.textTheme.titleMedium),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _buildError(Object? error) {
    var mensaje = 'No se pudo cargar el reporte.';

    if (error is PostgrestException && error.code == '42501') {
      mensaje = 'Solo un administrador puede consultar los reportes.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(mensaje, textAlign: TextAlign.center),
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

  static num _numero(dynamic valor) {
    if (valor is num) return valor;
    return num.tryParse('$valor') ?? 0;
  }

  static int _entero(dynamic valor) => _numero(valor).round();

  static String _formatearFecha(DateTime fecha) {
    final dia = fecha.day.toString().padLeft(2, '0');
    final mes = fecha.month.toString().padLeft(2, '0');
    return '$dia/$mes/${fecha.year}';
  }

  static String _formatearMoneda(num valor) {
    final digitos = valor.round().abs().toString();
    final buffer = StringBuffer();

    for (var i = 0; i < digitos.length; i++) {
      if (i > 0 && (digitos.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digitos[i]);
    }

    final signo = valor < 0 ? '-' : '';
    return '$signo\$ $buffer';
  }
}

class _Indicador {
  const _Indicador(this.titulo, this.icono, this.valor, this.detalle);

  final String titulo;
  final IconData icono;
  final String valor;
  final String? detalle;
}