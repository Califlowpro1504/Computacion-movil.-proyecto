import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// RF-033: Administración de categorías.
class CategoriasAdminScreen extends StatefulWidget {
  const CategoriasAdminScreen({super.key});

  @override
  State<CategoriasAdminScreen> createState() => _CategoriasAdminScreenState();
}

class _CategoriasAdminScreenState extends State<CategoriasAdminScreen> {
  final SupabaseClient _supabase = Supabase.instance.client;

  late Future<List<Map<String, dynamic>>> _categoriasFuture;

  final Set<String> _actualizandoIds = {};

  @override
  void initState() {
    super.initState();
    _categoriasFuture = _cargarCategorias();
  }

  Future<List<Map<String, dynamic>>> _cargarCategorias() async {
    final filas = await _supabase
        .from('categorias')
        .select('id, nombre, descripcion, activa, created_at')
        .order('nombre');

    return filas
        .map<Map<String, dynamic>>((fila) => Map<String, dynamic>.from(fila))
        .toList();
  }

  void _recargar() {
    setState(() {
      _categoriasFuture = _cargarCategorias();
    });
  }

  Future<void> _abrirFormulario({Map<String, dynamic>? categoria}) async {
    final resultado = await showDialog<_DatosCategoria>(
      context: context,
      builder: (context) => _CategoriaDialog(
        nombreInicial: categoria?['nombre']?.toString() ?? '',
        descripcionInicial: categoria?['descripcion']?.toString() ?? '',
        esEdicion: categoria != null,
      ),
    );

    if (resultado == null || !mounted) return;

    try {
      if (categoria == null) {
        await _supabase.from('categorias').insert({
          'nombre': resultado.nombre,
          'descripcion': resultado.descripcion,
        });
      } else {
        await _supabase.from('categorias').update({
          'nombre': resultado.nombre,
          'descripcion': resultado.descripcion,
        }).eq('id', categoria['id']);
      }

      if (!mounted) return;

      _recargar();
      _mostrarMensaje(categoria == null
          ? 'Categoría agregada correctamente.'
          : 'Categoría actualizada correctamente.');
    } catch (error) {
      if (!mounted) return;
      _mostrarMensaje(_mensajeError(error));
    }
  }

  Future<void> _cambiarEstado(Map<String, dynamic> categoria) async {
    final id = categoria['id'].toString();
    final nuevoEstado = categoria['activa'] != true;

    setState(() {
      _actualizandoIds.add(id);
    });

    try {
      await _supabase.from('categorias').update({'activa': nuevoEstado}).eq('id', id);

      if (!mounted) return;

      _recargar();
      _mostrarMensaje(nuevoEstado
          ? 'La categoría fue activada.'
          : 'La categoría fue desactivada.');
    } catch (error) {
      if (!mounted) return;
      _mostrarMensaje(_mensajeError(error));
    } finally {
      if (mounted) {
        setState(() {
          _actualizandoIds.remove(id);
        });
      }
    }
  }

  String _mensajeError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '23505') {
        return 'Ya existe una categoría con ese nombre.';
      }
      if (error.code == '42501') {
        return 'No tienes permiso para administrar categorías.';
      }
    }
    return 'No se pudo guardar la categoría. Intenta nuevamente.';
  }

  void _mostrarMensaje(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categorías'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _recargar,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _abrirFormulario(),
        icon: const Icon(Icons.add),
        label: const Text('Agregar categoría'),
      ),
      body: SafeArea(
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _categoriasFuture,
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
                      const Text('No se pudieron cargar las categorías.',
                          textAlign: TextAlign.center),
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

            final categorias = snapshot.data ?? const [];

            if (categorias.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Aún no hay categorías. Usa "Agregar categoría".',
                      textAlign: TextAlign.center),
                ),
              );
            }

            return RefreshIndicator(
              onRefresh: () async {
                _recargar();
                await _categoriasFuture;
              },
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: categorias.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final categoria = categorias[index];
                  final id = categoria['id'].toString();
                  final activa = categoria['activa'] == true;
                  final descripcion = categoria['descripcion']?.toString().trim() ?? '';
                  final actualizando = _actualizandoIds.contains(id);

                  return Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(Icons.category_outlined,
                          color: activa ? theme.colorScheme.primary : theme.disabledColor),
                      title: Text(categoria['nombre']?.toString() ?? ''),
                      subtitle: Text([
                        if (descripcion.isNotEmpty) descripcion,
                        activa ? 'Activa' : 'Inactiva',
                      ].join('\n')),
                      isThreeLine: descripcion.isNotEmpty,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Editar',
                            onPressed: actualizando
                                ? null
                                : () => _abrirFormulario(categoria: categoria),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          actualizando
                              ? const SizedBox(
                                  width: 48,
                                  child: Center(
                                    child: SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                  ),
                                )
                              : Switch(
                                  value: activa,
                                  onChanged: (_) => _cambiarEstado(categoria),
                                ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DatosCategoria {
  const _DatosCategoria(this.nombre, this.descripcion);

  final String nombre;
  final String descripcion;
}

class _CategoriaDialog extends StatefulWidget {
  const _CategoriaDialog({
    required this.nombreInicial,
    required this.descripcionInicial,
    required this.esEdicion,
  });

  final String nombreInicial;
  final String descripcionInicial;
  final bool esEdicion;

  @override
  State<_CategoriaDialog> createState() => _CategoriaDialogState();
}

class _CategoriaDialogState extends State<_CategoriaDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombreController;
  late final TextEditingController _descripcionController;

  @override
  void initState() {
    super.initState();
    _nombreController = TextEditingController(text: widget.nombreInicial);
    _descripcionController = TextEditingController(text: widget.descripcionInicial);
  }

  @override
  void dispose() {
    _nombreController.dispose();
    _descripcionController.dispose();
    super.dispose();
  }

  void _guardar() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    Navigator.pop(
      context,
      _DatosCategoria(_nombreController.text.trim(), _descripcionController.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.esEdicion ? 'Editar categoría' : 'Agregar categoría'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nombreController,
                autofocus: true,
                maxLength: 50,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nombre'),
                validator: (valor) {
                  final texto = valor?.trim() ?? '';
                  if (texto.isEmpty) return 'El nombre es obligatorio.';
                  if (texto.length < 3) return 'Usa al menos 3 caracteres.';
                  return null;
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _descripcionController,
                maxLength: 200,
                minLines: 2,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Descripción'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _guardar, child: const Text('Guardar')),
      ],
    );
  }
}