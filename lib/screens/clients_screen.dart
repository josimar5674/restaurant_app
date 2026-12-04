import 'dart:async';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';

class ClientsScreen extends StatefulWidget {
  final bool selectMode;
  const ClientsScreen({super.key, this.selectMode = false});

  @override
  State<ClientsScreen> createState() => _ClientsScreenState();
}

class _ClientsScreenState extends State<ClientsScreen> {
  final ApiService _api = ApiService();
  final TextEditingController _search = TextEditingController();
  Timer? _debounce;
  List<dynamic> _clients = [];
  bool _loading = true;
  String? _error;
  int _requestSequence = 0;

  @override
  void initState() {
    super.initState();
    _loadClients();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadClients({bool showLoading = true}) async {
    final requestId = ++_requestSequence;
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final clients = await _api.getClients(query: _search.text);
      if (!mounted || requestId != _requestSequence) return;
      setState(() {
        _clients = clients;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || requestId != _requestSequence) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  void _searchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _loadClients(showLoading: false);
    });
  }

  Future<void> _openForm({Map<String, dynamic>? client}) async {
    final saved = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (_) => ClientFormScreen(client: client)),
    );
    if (saved == null) return;
    if (widget.selectMode && mounted) {
      Navigator.pop(context, saved);
    } else {
      _loadClients(showLoading: false);
    }
  }

  Future<void> _deleteClient(Map<String, dynamic> client) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Eliminar cliente'),
        content: Text('¿Deseas eliminar a ${client['name']}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.deleteClient(int.parse(client['id'].toString()));
      _loadClients(showLoading: false);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = AuthSession.hasPermission('clients.create');
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        title: Text(widget.selectMode ? 'Seleccionar cliente' : 'Clientes'),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.person_add_alt_1),
              label: Text(
                widget.selectMode ? 'Nuevo cliente' : 'Nuevo cliente',
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: _searchChanged,
              decoration: InputDecoration(
                hintText: 'Buscar nombre, identidad, RTN o correo',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  onPressed: () {
                    _search.clear();
                    _loadClients();
                  },
                  icon: const Icon(Icons.close),
                  tooltip: 'Limpiar búsqueda',
                ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: _loadClients,
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  )
                : _clients.isEmpty
                ? Center(
                    child: Text(
                      _search.text.isEmpty
                          ? 'Aún no hay clientes registrados.'
                          : 'No se encontraron clientes.',
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: _clients.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final client = Map<String, dynamic>.from(
                        _clients[index] as Map,
                      );
                      final exempt =
                          client['tax_exempt'] == true ||
                          client['tax_exempt'] == 1;
                      final subtitleParts = <String>[
                        if ((client['identity'] ?? '').toString().isNotEmpty)
                          client['identity'].toString(),
                        if ((client['rtn'] ?? '').toString().isNotEmpty)
                          'RTN ${client['rtn']}',
                        if (exempt) 'Exento de impuestos',
                      ];
                      return Card(
                        color: Colors.white,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFFFFEDD5),
                            child: Text(
                              (client['name'] ?? '?')
                                  .toString()
                                  .substring(0, 1)
                                  .toUpperCase(),
                            ),
                          ),
                          title: Text(
                            client['name'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            subtitleParts.isEmpty
                                ? 'Sin datos adicionales'
                                : subtitleParts.join(' · '),
                          ),
                          trailing:
                              (AuthSession.hasPermission('clients.edit') ||
                                  AuthSession.hasPermission('clients.delete'))
                              ? PopupMenuButton<String>(
                                  onSelected: (action) {
                                    if (action == 'edit') {
                                      _openForm(client: client);
                                    } else if (action == 'delete') {
                                      _deleteClient(client);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    if (AuthSession.hasPermission(
                                      'clients.edit',
                                    ))
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Editar'),
                                      ),
                                    if (AuthSession.hasPermission(
                                      'clients.delete',
                                    ))
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Eliminar'),
                                      ),
                                  ],
                                )
                              : null,
                          onTap: AuthSession.hasPermission('clients.edit')
                              ? () => widget.selectMode
                                    ? Navigator.pop(context, client)
                                    : _openForm(client: client)
                              : widget.selectMode
                              ? () => Navigator.pop(context, client)
                              : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class ClientFormScreen extends StatefulWidget {
  final Map<String, dynamic>? client;
  const ClientFormScreen({super.key, this.client});

  @override
  State<ClientFormScreen> createState() => _ClientFormScreenState();
}

class _ClientFormScreenState extends State<ClientFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final ApiService _api = ApiService();
  late final Map<String, TextEditingController> _fields;
  String? _documentType;
  String? _gender;
  bool _taxExempt = false;
  bool _saving = false;

  bool get _editing => widget.client != null;

  @override
  void initState() {
    super.initState();
    final client = widget.client ?? {};
    _fields = {
      for (final key in [
        'name',
        'identity',
        'email',
        'document_expiry_date',
        'rtn',
        'birth_date',
        'exempt_cc_number',
        'exonerated_cr_number',
        'sag_registration_number',
      ])
        key: TextEditingController(text: client[key]?.toString() ?? ''),
    };
    _documentType = client['document_type']?.toString();
    _gender = client['gender']?.toString();
    _taxExempt = client['tax_exempt'] == true || client['tax_exempt'] == 1;
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(String field) async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate:
          DateTime.tryParse(_fields[field]!.text) ??
          (field == 'birth_date' ? DateTime(2000) : today),
      firstDate: DateTime(1900),
      lastDate: field == 'birth_date' ? today : DateTime(2100),
    );
    if (picked != null) {
      _fields[field]!.text =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    }
  }

  Widget _input(String key, String label, {TextInputType? keyboardType}) {
    final isDate = key == 'birth_date' || key == 'document_expiry_date';
    return TextFormField(
      controller: _fields[key],
      readOnly: isDate,
      onTap: isDate ? () => _pickDate(key) : null,
      keyboardType: keyboardType,
      validator: key == 'name'
          ? (value) => value == null || value.trim().isEmpty
                ? 'El nombre es requerido.'
                : null
          : key == 'email'
          ? (value) => value != null && value.isNotEmpty && !value.contains('@')
                ? 'Ingresa un correo válido.'
                : null
          : null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: isDate ? const Icon(Icons.calendar_today_outlined) : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            ...children.map(
              (child) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: child,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);
    final payload = {
      for (final entry in _fields.entries)
        entry.key: entry.value.text.trim().isEmpty
            ? null
            : entry.value.text.trim(),
      'document_type': _documentType,
      'gender': _gender,
      'tax_exempt': _taxExempt,
    };
    try {
      final saved = await _api.saveClient(
        payload,
        id: _editing ? int.parse(widget.client!['id'].toString()) : null,
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _editing
        ? AuthSession.hasPermission('clients.edit')
        : AuthSession.hasPermission('clients.create');
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        title: Text(_editing ? 'Editar cliente' : 'Nuevo cliente'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _section('Información del cliente', [
              _input('name', 'Nombre *'),
              _input('identity', 'Identidad'),
              DropdownButtonFormField<String>(
                value: _documentType,
                decoration: const InputDecoration(
                  labelText: 'Tipo de documento',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'identidad',
                    child: Text('Identidad'),
                  ),
                  DropdownMenuItem(
                    value: 'pasaporte',
                    child: Text('Pasaporte'),
                  ),
                  DropdownMenuItem(
                    value: 'carnet_residencia',
                    child: Text('Carnet de residencia'),
                  ),
                ],
                onChanged: (value) => setState(() => _documentType = value),
              ),
              _input(
                'email',
                'Correo electrónico',
                keyboardType: TextInputType.emailAddress,
              ),
              _input('document_expiry_date', 'Vencimiento del documento'),
              _input('rtn', 'RTN'),
              DropdownButtonFormField<String>(
                value: _gender,
                decoration: const InputDecoration(
                  labelText: 'Género',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'masculino',
                    child: Text('Masculino'),
                  ),
                  DropdownMenuItem(value: 'femenino', child: Text('Femenino')),
                  DropdownMenuItem(value: 'otro', child: Text('Otro')),
                ],
                onChanged: (value) => setState(() => _gender = value),
              ),
              _input('birth_date', 'Fecha de nacimiento'),
            ]),
            _section('Información fiscal', [
              _input('exempt_cc_number', 'No. de C/C exenta'),
              _input('exonerated_cr_number', 'No. C/R exonerado'),
              _input('sag_registration_number', 'No. Registro en SAG'),
            ]),
            _section('Condiciones', [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Exento de impuestos',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Se aplicará al flujo de facturación cuando esté disponible.',
                ),
                value: _taxExempt,
                onChanged: (value) => setState(() => _taxExempt = value),
              ),
            ]),
            if (canSave)
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Guardando...' : 'Guardar cliente'),
              ),
          ],
        ),
      ),
    );
  }
}
