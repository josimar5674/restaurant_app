import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';

class CashRegisterScreen extends StatefulWidget {
  const CashRegisterScreen({super.key});

  @override
  State<CashRegisterScreen> createState() => _CashRegisterScreenState();
}

class _CashRegisterScreenState extends State<CashRegisterScreen> {
  final ApiService _api = ApiService();
  final PrinterService _printer = PrinterService();
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _state = {};

  bool get _blockedAfterZ => _state['blocked_after_z'] == true;
  List<Map<String, dynamic>> get _methods =>
      (_state['payment_methods'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
  List<Map<String, dynamic>> get _movements =>
      (_state['movements'] as List? ?? [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final value = await _api.getCashRegisterState();
      if (!mounted) return;
      setState(() {
        _state = value;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _movement({required bool entry}) async {
    final completed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CashMovementFormScreen(
          entry: entry,
          methods: _methods,
          session: Map<String, dynamic>.from(_state['session'] as Map? ?? {}),
        ),
      ),
    );
    if (completed == true) await _load();
  }

  Future<void> _closing(String type) async {
    final drawerMessage = await _printer.openCashDrawer(context: context);
    if (!mounted) return;
    final completed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CashClosingScreen(type: type, drawerMessage: drawerMessage),
      ),
    );
    if (completed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final session = _state['session'] is Map
        ? Map<String, dynamic>.from(_state['session'] as Map)
        : null;
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Caja'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _load,
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _errorView()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_blockedAfterZ)
                  _notice(
                    'El arqueo Z de hoy ya está cerrado. La caja abrirá en el siguiente día operativo.',
                    color: const Color(0xFFFFF7ED),
                    textColor: const Color(0xFF9A3412),
                  ),
                if (session != null) _sessionCard(session),
                if (_movements.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'Movimientos de este arqueo',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  ..._movements.map(_movementCard),
                ],
                if (session == null && !_blockedAfterZ)
                  _notice(
                    'No hay una sesión de caja abierta.',
                    color: Colors.white,
                    textColor: const Color(0xFF475569),
                  ),
                if (AuthSession.hasPermission('pos.cash.entry')) ...[
                  const SizedBox(height: 12),
                  _actionCard(
                    title: 'Entrada de caja',
                    description: 'Registrar dinero que ingresa a la caja.',
                    icon: Icons.south_west_rounded,
                    color: const Color(0xFF16A34A),
                    onTap: _blockedAfterZ ? null : () => _movement(entry: true),
                  ),
                ],
                if (AuthSession.hasPermission('pos.cash.exit')) ...[
                  const SizedBox(height: 12),
                  _actionCard(
                    title: 'Salida de caja',
                    description:
                        'Registrar un retiro o pago realizado desde caja.',
                    icon: Icons.north_east_rounded,
                    color: const Color(0xFFDC2626),
                    onTap: _blockedAfterZ
                        ? null
                        : () => _movement(entry: false),
                  ),
                ],
                if (AuthSession.hasPermission('pos.cash.close_x')) ...[
                  const SizedBox(height: 12),
                  _actionCard(
                    title: 'Arqueo X · Cambio de turno',
                    description:
                        'Cierra el turno y entrega el saldo al siguiente cajero.',
                    icon: Icons.sync_alt_rounded,
                    color: const Color(0xFF2563EB),
                    onTap: session == null ? null : () => _closing('X'),
                  ),
                ],
                if (AuthSession.hasPermission('pos.cash.close_z')) ...[
                  const SizedBox(height: 12),
                  _actionCard(
                    title: 'Arqueo Z · Cierre del día',
                    description:
                        'Revisa las ventas y cierra la caja del día operativo.',
                    icon: Icons.lock_clock_rounded,
                    color: const Color(0xFF7C3AED),
                    onTap: session == null ? null : () => _closing('Z'),
                  ),
                ],
                if (!AuthSession.hasPermission('pos.cash.entry') &&
                    !AuthSession.hasPermission('pos.cash.exit') &&
                    !AuthSession.hasPermission('pos.cash.close_x') &&
                    !AuthSession.hasPermission('pos.cash.close_z'))
                  _notice(
                    'Tu perfil no tiene permisos para operar la caja.',
                    color: Colors.white,
                    textColor: const Color(0xFF475569),
                  ),
              ],
            ),
    );
  }

  Widget _errorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 44),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );

  Widget _sessionCard(Map<String, dynamic> session) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFFDCFCE7),
                child: Icon(
                  Icons.point_of_sale_rounded,
                  color: Color(0xFF16A34A),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  session['register_name']?.toString() ?? 'Caja principal',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Text(
                'ABIERTA',
                style: TextStyle(
                  color: Color(0xFF15803D),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const Divider(height: 28),
          _infoRow('Número de arqueo', '#${session['number'] ?? '—'}'),
          _infoRow('Día operativo', _date(session['business_date'])),
          _infoRow('Abierta', _dateTime(session['opened_at'])),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Color(0xFF64748B))),
        ),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );

  Widget _movementCard(Map<String, dynamic> movement) {
    final isEntry = movement['type'] == 'entry';
    final method = movement['payment_method'] is Map
        ? movement['payment_method']['name']?.toString() ?? 'Método'
        : 'Método';
    final user = movement['user'] is Map
        ? '${movement['user']['first_name'] ?? ''} ${movement['user']['last_name'] ?? ''}'
              .trim()
        : 'Usuario';
    final amount = double.tryParse(movement['amount']?.toString() ?? '0') ?? 0;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isEntry
              ? const Color(0xFFDCFCE7)
              : const Color(0xFFFEE2E2),
          child: Icon(
            isEntry ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: isEntry ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          ),
        ),
        title: Text(
          '${isEntry ? 'Entrada' : 'Salida'} · $method',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${movement['description'] ?? ''} · $user'),
        trailing: Text(
          '${isEntry ? '+' : '−'}L ${amount.toStringAsFixed(2)}',
          style: TextStyle(
            color: isEntry ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _actionCard({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required VoidCallback? onTap,
  }) => Card(
    color: Colors.white,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    child: ListTile(
      enabled: onTap != null,
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .1),
        child: Icon(icon, color: color),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(description),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );

  Widget _notice(
    String text, {
    required Color color,
    required Color textColor,
  }) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Text(
      text,
      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
    ),
  );
}

class CashMovementFormScreen extends StatefulWidget {
  final bool entry;
  final List<Map<String, dynamic>> methods;
  final Map<String, dynamic> session;

  const CashMovementFormScreen({
    super.key,
    required this.entry,
    required this.methods,
    required this.session,
  });

  @override
  State<CashMovementFormScreen> createState() => _CashMovementFormScreenState();
}

class _CashMovementFormScreenState extends State<CashMovementFormScreen> {
  final ApiService _api = ApiService();
  final _amount = TextEditingController();
  final _delivered = TextEditingController();
  final _description = TextEditingController();
  int? _methodId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.methods.isNotEmpty) {
      _methodId = int.tryParse(widget.methods.first['id'].toString());
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _delivered.dispose();
    _description.dispose();
    super.dispose();
  }

  double get _change =>
      ((double.tryParse(_delivered.text.trim()) ?? 0) -
              (double.tryParse(_amount.text.trim()) ?? 0))
          .clamp(0, double.infinity)
          .toDouble();

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.trim());
    final delivered = double.tryParse(_delivered.text.trim());
    if (_methodId == null ||
        amount == null ||
        amount <= 0 ||
        _description.text.trim().length < 3 ||
        (widget.entry && (delivered == null || delivered < amount))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Revisa el método, el importe, la descripción y el efectivo entregado.',
          ),
        ),
      );

      return;
    }
    setState(() => _saving = true);
    try {
      await _api.registerCashMovement(
        entry: widget.entry,
        paymentMethodId: _methodId!,
        amount: amount,
        delivered: delivered,
        description: _description.text.trim(),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.entry
                ? 'Entrada de caja registrada.'
                : 'Salida de caja registrada.',
          ),
        ),
      );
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
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(widget.entry ? 'Entrada de caja' : 'Salida de caja'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _field(
            'Caja',
            widget.session['register_name']?.toString() ?? 'Caja principal',
            readOnly: true,
          ),
          _field(
            'Número de arqueo',
            '#${widget.session['number'] ?? '—'}',
            readOnly: true,
          ),
          _field(
            'Fecha y hora',
            _dateTime(DateTime.now().toIso8601String()),
            readOnly: true,
          ),
          DropdownButtonFormField<int>(
            initialValue: _methodId,
            decoration: const InputDecoration(
              labelText: 'Método de pago',
              border: OutlineInputBorder(),
            ),
            items: widget.methods
                .map(
                  (method) => DropdownMenuItem(
                    value: int.tryParse(method['id'].toString()),
                    child: Text(method['name'].toString()),
                  ),
                )
                .toList(),
            onChanged: _saving
                ? null
                : (value) => setState(() => _methodId = value),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _amount,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Importe',
              prefixText: 'L ',
              border: OutlineInputBorder(),
            ),
          ),
          if (widget.entry) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _delivered,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Entregado',
                prefixText: 'L ',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            _infoRow('Cambio', _money(_change)),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Descripción',
              hintText: 'Ej.: Pago de clavos en ferretería',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_rounded),
            label: Text(_saving ? 'Guardando...' : 'Registrar movimiento'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: const Color(0xFFF97316),
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, String value, {bool readOnly = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      initialValue: value,
      readOnly: readOnly,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        filled: readOnly,
        fillColor: const Color(0xFFF1F5F9),
      ),
    ),
  );
  Widget _infoRow(String label, String value) => Row(
    children: [
      Expanded(child: Text(label)),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
    ],
  );
  String _money(double value) => 'L ${value.toStringAsFixed(2)}';
}

class CashClosingScreen extends StatefulWidget {
  final String type;
  final String? drawerMessage;

  const CashClosingScreen({super.key, required this.type, this.drawerMessage});

  @override
  State<CashClosingScreen> createState() => _CashClosingScreenState();
}

class _CashClosingScreenState extends State<CashClosingScreen> {
  final ApiService _api = ApiService();
  final Map<String, TextEditingController> _countControllers = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  Map<String, dynamic> _preview = {};

  bool get _isZ => widget.type == 'Z';
  Map<String, dynamic>? get _session => _preview['session'] is Map
      ? Map<String, dynamic>.from(_preview['session'] as Map)
      : null;
  List<Map<String, dynamic>> get _sales =>
      (_preview['sales_by_method'] as List? ?? [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
  List<Map<String, dynamic>> get _balances =>
      (_preview['expected_by_method'] as List? ?? [])
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
  double get _totalSales => _sales.fold<double>(
    0,
    (total, row) =>
        total + (double.tryParse(row['amount']?.toString() ?? '0') ?? 0),
  );
  List<String> get _blockers => (_preview['blockers'] as List? ?? [])
      .map((value) => value.toString())
      .toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _countControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.getCashClosingPreview(widget.type);
      if (!mounted) return;
      for (final controller in _countControllers.values) {
        controller.dispose();
      }
      _countControllers.clear();
      for (final row in (data['expected_by_method'] as List? ?? [])) {
        final value = Map<String, dynamic>.from(row as Map);
        _countControllers[value['id'].toString()] = TextEditingController()
          ..addListener(() {
            if (mounted) setState(() {});
          });
      }
      setState(() {
        _preview = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _close() async {
    if (_blockers.isNotEmpty) return;
    final counts = <String, double>{};
    for (final row in _balances) {
      final key = row['id'].toString();
      final value = double.tryParse(_countControllers[key]?.text.trim() ?? '');
      if (value == null || value < 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ingresa el importe contado de ${row['name']}.'),
          ),
        );
        return;
      }
      counts[key] = value;
    }
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isZ ? 'Confirmar arqueo Z' : 'Confirmar arqueo X'),
        content: Text(
          _isZ
              ? 'Se cerrará la caja por el día operativo. No se podrán registrar más movimientos hoy.'
              : 'Se cerrará este turno y se abrirá un nuevo arqueo con los importes contados como saldo inicial.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final result = await _api.closeCashRegister(
        type: widget.type,
        counts: counts,
      );
      if (!mounted) return;
      final closing = result['closing'] is Map
          ? Map<String, dynamic>.from(result['closing'] as Map)
          : <String, dynamic>{};
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Arqueo ${widget.type} completado'),
          content: Text(
            '${result['message']}\nNúmero de arqueo: #${closing['number'] ?? _session?['number'] ?? '—'}\nDescuadre neto: ${_money(_number(closing['total_difference']))}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Aceptar'),
            ),
          ],
        ),
      );
      // Dismiss this count-entry route after the result dialog is closed so
      // the user returns to Caja, which refreshes the closed state.
      if (mounted && navigator.mounted) navigator.pop(true);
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
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          _isZ ? 'Arqueo Z · Cierre del día' : 'Arqueo X · Cambio de turno',
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : _buildBody(),
      bottomNavigationBar: !_loading && _error == null
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.icon(
                  onPressed: _saving || _session == null || _blockers.isNotEmpty
                      ? null
                      : _close,
                  icon: Icon(
                    _isZ ? Icons.lock_rounded : Icons.sync_alt_rounded,
                  ),
                  label: Text(
                    _saving
                        ? 'Guardando...'
                        : (_isZ
                              ? 'Cerrar día · Arqueo Z'
                              : 'Cerrar turno · Arqueo X'),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: _isZ
                        ? const Color(0xFF7C3AED)
                        : const Color(0xFF2563EB),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildBody() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.drawerMessage != null)
          _notice(
            widget.drawerMessage!,
            color: const Color(0xFFFFF7ED),
            textColor: const Color(0xFF9A3412),
          ),
        if (_session != null) _infoCard(_session!),
        if (_blockers.isNotEmpty) ...[
          const SizedBox(height: 12),
          _notice(
            'No se puede cerrar el día:\n${_blockers.map((value) => '• $value').join('\n')}',
            color: const Color(0xFFFEF2F2),
            textColor: const Color(0xFFB91C1C),
          ),
        ],
        const SizedBox(height: 16),
        _sectionTitle(
          _isZ
              ? 'Recaudado en el día por método'
              : 'Recaudado en este turno por método',
        ),
        ..._sales.map(
          (row) => _amountCard(
            row['name'].toString(),
            _money(_number(row['amount'])),
          ),
        ),
        _amountCard('Total recaudado', _money(_totalSales)),
        const SizedBox(height: 18),
        _sectionTitle('Saldo esperado y conteo'),
        const Text(
          'Ingresa cuánto hay contado para cada método. La diferencia se calcula como contado menos saldo esperado.',
          style: TextStyle(color: Color(0xFF64748B), height: 1.35),
        ),
        const SizedBox(height: 10),
        ..._balances.map(_balanceCard),
        if (_balances.isEmpty)
          _notice(
            'No hay métodos de pago configurados.',
            color: Colors.white,
            textColor: const Color(0xFF475569),
          ),
      ],
    );
  }

  Widget _infoCard(Map<String, dynamic> session) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      children: [
        _infoRow(
          'Caja',
          session['register_name']?.toString() ?? 'Caja principal',
        ),
        _infoRow('Número de arqueo', '#${session['number'] ?? '—'}'),
        _infoRow('Fecha y hora', _dateTime(DateTime.now().toIso8601String())),
      ],
    ),
  );

  Widget _balanceCard(Map<String, dynamic> row) {
    final key = row['id'].toString();
    final controller = _countControllers[key];
    final counted = double.tryParse(controller?.text.trim() ?? '');
    final difference = counted == null
        ? null
        : counted - _number(row['expected']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            row['name']?.toString() ?? 'Método',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          _infoRow(
            'Saldo inicial / entregado',
            _money(_number(row['opening_balance'])),
          ),
          _infoRow('Ventas', _money(_number(row['sales']))),
          _infoRow('Entradas', _money(_number(row['entries']))),
          _infoRow('Salidas', _money(_number(row['exits']))),
          const Divider(height: 20),
          _infoRow('Saldo esperado', _money(_number(row['expected']))),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Importe contado',
              prefixText: 'L ',
              border: OutlineInputBorder(),
            ),
          ),
          if (difference != null) ...[
            const SizedBox(height: 8),
            _infoRow(
              'Descuadre',
              _money(difference),
              color: difference.abs() < 0.005
                  ? const Color(0xFF15803D)
                  : const Color(0xFFB91C1C),
            ),
          ],
        ],
      ),
    );
  }

  Widget _amountCard(String label, String amount) => Card(
    color: Colors.white,
    elevation: 0,
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      title: Text(label),
      trailing: Text(
        amount,
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
  );
  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
    ),
  );
  Widget _infoRow(String label, String value, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Color(0xFF64748B))),
        ),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w800, color: color),
        ),
      ],
    ),
  );
  Widget _notice(
    String text, {
    required Color color,
    required Color textColor,
  }) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
    ),
  );
  double _number(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;
  String _money(double amount, [String prefix = 'L ']) =>
      '$prefix${amount.toStringAsFixed(2)}';
}

String _date(dynamic raw) {
  final date = DateTime.tryParse(raw?.toString() ?? '');
  if (date == null) return '—';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

String _dateTime(dynamic raw) {
  final date = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
  if (date == null) return '—';
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${_date(date)} · $hour:$minute';
}
