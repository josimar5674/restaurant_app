import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/floor_plan_service.dart';
import '../services/api_service.dart';
import '../services/auth_session.dart';
import 'order_screen.dart';
import 'orders_for_table_screen.dart';
import 'pin_login_screen.dart';
import 'clients_screen.dart';
import 'cash_register_screen.dart';

class TablesScreen extends StatefulWidget {
  const TablesScreen({super.key});

  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen> {
  final FloorPlanService _floorPlanService = FloorPlanService();
  final ApiService _apiService = ApiService();
  final TransformationController _floorPlanController =
      TransformationController();
  Timer? _kitchenTimer;
  bool _loading = true;
  bool _loggingOut = false;
  String? _error;

  List<dynamic> _areas = [];
  Set<String> _occupiedTableIds = {};
  Map<String, DateTime> _kitchenPendingSince = {};
  Map<String, String> _tableWaiters = {};
  int _selectedAreaIndex = 0;

  bool get _canAccessCash =>
      AuthSession.hasPermission('pos.cash.view') ||
      AuthSession.hasPermission('pos.cash.entry') ||
      AuthSession.hasPermission('pos.cash.exit') ||
      AuthSession.hasPermission('pos.cash.close_x') ||
      AuthSession.hasPermission('pos.cash.close_z');

  Future<void> _openCashRegister() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const CashRegisterScreen()),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadFloorPlan();
    _kitchenTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) _loadFloorPlan(silent: true);
    });
  }

  @override
  void dispose() {
    _kitchenTimer?.cancel();
    _floorPlanController.dispose();
    super.dispose();
  }

  Future<void> _confirmLogout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
          'Se cerrará la sesión de este usuario. El dispositivo seguirá '
          'autorizado y podrás volver a entrar con tu PIN.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );

    if (shouldLogout == true) await _logout();
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() => _loggingOut = true);

    // Revoke the server token when reachable; always clear the local session.
    try {
      await _apiService.logout().timeout(const Duration(seconds: 3));
    } catch (_) {}

    try {
      await AuthSession.clear();
    } catch (_) {
      if (!mounted) return;
      setState(() => _loggingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo limpiar la sesión local.')),
      );
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const PinLoginScreen()),
      (_) => false,
    );
  }

  Future<void> _loadFloorPlan({bool silent = false}) async {
    try {
      final result = await _floorPlanService.getFloorPlan();

      if (!mounted) return;

      final pendingSince = <String, DateTime>{};
      final pendingData = result['data']['kitchen_pending_since'];
      if (pendingData is Map) {
        for (final entry in pendingData.entries) {
          final sentAt = DateTime.tryParse(entry.value.toString());
          if (sentAt != null) {
            pendingSince[entry.key.toString()] = sentAt.toLocal();
          }
        }
      }

      final waiterData = result['data']['table_waiters'];
      final tableWaiters = <String, String>{};
      if (waiterData is Map) {
        for (final entry in waiterData.entries) {
          final name = entry.value?.toString().trim() ?? '';
          if (name.isNotEmpty) tableWaiters[entry.key.toString()] = name;
        }
      }

      setState(() {
        _areas = result['data']['areas'] ?? [];
        _occupiedTableIds =
            ((result['data']['occupied_table_ids'] as List?) ?? [])
                .map((id) => id.toString())
                .toSet();
        _kitchenPendingSince = pendingSince;
        _tableWaiters = tableWaiters;
        _loading = false;
        _error = null;
        if (_selectedAreaIndex >= _areas.length) _selectedAreaIndex = 0;
      });

      print('Áreas recibidas: ${_areas.length}');
    } catch (e) {
      if (!mounted) return;

      if (silent) return;

      setState(() {
        _error = e.toString();
        _loading = false;
      });

      print('ERROR FLOOR PLAN: $e');
    }
  }

  dynamic get _selectedArea {
    if (_areas.isEmpty) return null;

    if (_selectedAreaIndex >= _areas.length) {
      return _areas.first;
    }

    return _areas[_selectedAreaIndex];
  }

  List<dynamic> get _objects {
    if (_selectedArea == null) return [];

    return (_selectedArea['objects'] as List?) ?? [];
  }

  List<dynamic> get _tables {
    return _objects.where((object) => object['type'] == 'table').toList();
  }

  List<dynamic> get _walls {
    return _objects.where((object) => object['type'] == 'wall').toList();
  }

  String _formatKitchenWait(int minutes) {
    if (minutes < 60) return '${minutes}m';

    final hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h ${minutes % 60}m';

    final days = hours ~/ 24;
    return '${days}d ${hours % 24}h';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF6F7F9),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 50,
                color: Colors.redAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'No se pudo cargar el salón',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });

                  _loadFloorPlan();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildFloorPlan()),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final areaName = _selectedArea?['name'] ?? 'Sin área';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 900;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 24,
            vertical: compact ? 12 : 16,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _buildBrand(),
                        const Spacer(),
                        if (AuthSession.hasPermission('clients.view'))
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: _openClients,
                            tooltip: 'Clientes',
                            icon: const Icon(Icons.people_alt_outlined),
                          ),
                        if (_canAccessCash)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: _openCashRegister,
                            tooltip: 'Caja y arqueos',
                            icon: const Icon(Icons.point_of_sale_rounded),
                          ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _loadFloorPlan,
                          tooltip: 'Actualizar',
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _loggingOut ? null : _confirmLogout,
                          tooltip: 'Cerrar sesión',
                          icon: const Icon(Icons.logout_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildAreaSelector(expand: true),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        _buildStatusIndicator(
                          color: const Color(0xFF22C55E),
                          label: 'Disponible',
                        ),
                        _buildStatusIndicator(
                          color: const Color(0xFFEF4444),
                          label: 'Ocupada',
                        ),
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    _buildBrand(),
                    const SizedBox(width: 40),
                    _buildAreaSelector(),
                    const Spacer(),
                    _buildStatusIndicator(
                      color: const Color(0xFF22C55E),
                      label: 'Disponible',
                    ),
                    const SizedBox(width: 18),
                    _buildStatusIndicator(
                      color: const Color(0xFFEF4444),
                      label: 'Ocupada',
                    ),
                    const SizedBox(width: 18),
                    _buildStatusIndicator(
                      color: const Color(0xFFF59E0B),
                      label: 'Por cobrar',
                    ),
                    const SizedBox(width: 24),
                    if (AuthSession.hasPermission('clients.view'))
                      IconButton(
                        onPressed: _openClients,
                        tooltip: 'Clientes',
                        icon: const Icon(Icons.people_alt_outlined),
                      ),
                    if (_canAccessCash)
                      IconButton(
                        onPressed: _openCashRegister,
                        tooltip: 'Caja y arqueos',
                        icon: const Icon(Icons.point_of_sale_rounded),
                      ),
                    IconButton(
                      onPressed: _loadFloorPlan,
                      tooltip: 'Actualizar',
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      onPressed: _loggingOut ? null : _confirmLogout,
                      tooltip: 'Cerrar sesión',
                      icon: const Icon(Icons.logout_rounded),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircleAvatar(
                            radius: 16,
                            backgroundColor: Color(0xFFE2E8F0),
                            child: Icon(
                              Icons.person_rounded,
                              size: 18,
                              color: Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            areaName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }

  void _openClients() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ClientsScreen()));
  }

  Widget _buildBrand() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Logo / nombre
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: const Color(0xFFF97316),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.restaurant_rounded,
            color: Colors.white,
            size: 25,
          ),
        ),

        const SizedBox(width: 14),

        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'TRES PUNTOS',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
            Text(
              'Restaurant POS',
              style: TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAreaSelector({bool expand = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _selectedAreaIndex,
          isExpanded: expand,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: Color(0xFF475569),
          ),
          borderRadius: BorderRadius.circular(14),
          items: List.generate(_areas.length, (index) {
            final area = _areas[index];
            final objects = (area['objects'] as List?) ?? [];
            final tables = objects
                .where((object) => object['type'] == 'table')
                .length;

            return DropdownMenuItem<int>(
              value: index,
              child: Row(
                children: [
                  const Icon(
                    Icons.room_rounded,
                    size: 18,
                    color: Color(0xFFF97316),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${area['name']}  ·  $tables mesas',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            );
          }),
          onChanged: (value) {
            if (value == null) return;
            setState(() => _selectedAreaIndex = value);
          },
        ),
      ),
    );
  }

  Widget _buildStatusIndicator({required Color color, required String label}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildFloorPlan() {
    return LayoutBuilder(
      builder: (context, constraints) {
        const designWidth = 1280.0;
        const designHeight = 650.0;

        // Zoom inicial.
        //
        // 1.0 = tamaño original
        // 1.25 = 25% más grande
        // 1.5 = 50% más grande
        const initialZoom = 1.25;

        return InteractiveViewer(
          transformationController: _floorPlanController,

          // Zoom mínimo.
          minScale: 0.8,

          // Zoom máximo.
          maxScale: 3.0,

          // Permitir desplazamiento aunque el plano
          // sea más grande que la pantalla.
          panEnabled: true,

          // Permitir pinch-to-zoom.
          scaleEnabled: true,

          // El plano mantiene sus dimensiones reales.
          constrained: false,

          // Permite mover el plano un poco más allá
          // de los límites visibles.
          boundaryMargin: const EdgeInsets.all(250),

          // Centrar inicialmente el lienzo.
          alignment: Alignment.center,

          child: Transform.scale(
            scale: initialZoom,
            alignment: Alignment.center,

            child: Container(
              width: designWidth,
              height: designHeight,

              decoration: BoxDecoration(
                color: const Color(0xFFFDFDFD),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x12000000),
                    blurRadius: 20,
                    offset: Offset(0, 6),
                  ),
                ],
              ),

              clipBehavior: Clip.antiAlias,

              child: Stack(
                children: [
                  // Fondo
                  Positioned.fill(
                    child: CustomPaint(painter: FloorGridPainter(scale: 1.0)),
                  ),

                  // Muros
                  for (final wall in _walls) _buildWall(wall, 1.0),

                  // Mesas
                  for (final table in _tables) _buildTable(table, 1.0),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTable(dynamic table, double scale) {
    final x = _toDouble(table['x']);
    final y = _toDouble(table['y']);

    final rotation = _toDouble(table['rotation']);

    final shape = table['shape'] ?? 'square';
    final name = table['name'] ?? 'Mesa';
    final isOccupied = _occupiedTableIds.contains(table['id'].toString());
    final tableId = table['id'].toString();
    final pendingSince = _kitchenPendingSince[tableId];
    final waiterName = _tableWaiters[tableId];
    final kitchenMinutes = pendingSince == null
        ? null
        : math.max(0, DateTime.now().difference(pendingSince).inMinutes);
    final chairColor = isOccupied
        ? const Color(0xFFEF4444)
        : const Color(0xFF22C55E);

    final width = _toDouble(table['width']) * scale;
    final height = _toDouble(table['height']) * scale;

    return Positioned(
      left: (x * scale) - (width / 2),
      top: (y * scale) - (height / 2),
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Transform.rotate(
              angle: rotation * math.pi / 180,
              child: GestureDetector(
                onTap: () => _handleTableTap(table),
                onLongPress: () => _showTableOptions(table),
                onSecondaryTap: () => _showTableOptions(table),
                child: shape == 'round'
                    ? _buildRoundTable(name, width, height, chairColor)
                    : _buildSquareTable(name, width, height, chairColor),
              ),
            ),
          ),
          if (waiterName != null ||
              (isOccupied &&
                  AuthSession.hasPermission('pos.tables.reassign_waiter')))
            Positioned(
              top: -42,
              right: -48,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap:
                      isOccupied &&
                          AuthSession.hasPermission(
                            'pos.tables.reassign_waiter',
                          )
                      ? () => _showTableOptions(table)
                      : null,
                  child: Tooltip(
                    message:
                        AuthSession.hasPermission('pos.tables.reassign_waiter')
                        ? 'Opciones de mesa · cambiar mesero'
                        : 'Mesero: ${waiterName ?? 'Sin asignar'}',
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 120),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x18000000),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            size: 11,
                            color: Color(0xFF475569),
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              waiterName ?? 'Asignar mesero',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF334155),
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (AuthSession.hasPermission(
                            'pos.tables.reassign_waiter',
                          )) ...[
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.swap_horiz_rounded,
                              size: 11,
                              color: Color(0xFF2563EB),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (kitchenMinutes != null)
            Positioned(
              top: -20,
              right: -24,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFF97316)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18000000),
                        blurRadius: 4,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.timer_outlined,
                        size: 11,
                        color: Color(0xFFC2410C),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        _formatKitchenWait(kitchenMinutes),
                        style: const TextStyle(
                          color: Color(0xFFC2410C),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSquareTable(
    String name,
    double width,
    double height,
    Color chairColor,
  ) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        // Sillas
        Positioned(left: -10, child: _chair(chairColor)),
        Positioned(right: -10, child: _chair(chairColor)),
        Positioned(top: -10, child: _chair(chairColor)),
        Positioned(bottom: -10, child: _chair(chairColor)),

        // Mesa
        Container(
          width: width * 0.82,
          height: height * 0.82,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF334155), width: 2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 7,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: FittedBox(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRoundTable(
    String name,
    double width,
    double height,
    Color chairColor,
  ) {
    final size = math.min(width, height) * 0.82;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(left: -8, child: _chair(chairColor)),
        Positioned(right: -8, child: _chair(chairColor)),
        Positioned(top: -8, child: _chair(chairColor)),
        Positioned(bottom: -8, child: _chair(chairColor)),

        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF334155), width: 2),
            boxShadow: const [
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 7,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Center(
            child: FittedBox(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _chair(Color color) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: color.withValues(alpha: 0.75), width: 1),
      ),
    );
  }

  Widget _buildWall(dynamic wall, double scale) {
    final x = _toDouble(wall['x']);
    final y = _toDouble(wall['y']);
    final rotation = _toDouble(wall['rotation']);

    final width = _toDouble(wall['width']) * scale;
    final height = _toDouble(wall['height']) * scale;

    return Positioned(
      left: (x * scale) - (width / 2),
      top: (y * scale) - (height / 2),
      width: width,
      height: height,
      child: Transform.rotate(
        angle: rotation * math.pi / 180,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF9CA3AF), Color(0xFF6B7280), Color(0xFFB6BDC5)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 5,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createOrder(dynamic table) async {
    if (!AuthSession.hasPermission('pos.orders.create')) return;

    final tableId = table['id'];

    if (tableId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se encontró el ID de la mesa.')),
      );

      return;
    }

    try {
      final result = await _apiService.createOrder(
        tableId: int.parse(tableId.toString()),
      );

      if (!mounted) return;

      if (result['order'] != null) {
        final order = result['order'];

        final orderId = int.parse(order['id'].toString());

        final tableId = int.parse(table['id'].toString());

        final tableName = table['name'] ?? 'Mesa';

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OrderScreen(
              orderId: orderId,
              tableId: tableId,
              tableName: tableName,
            ),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['message'] ?? 'No fue posible crear la orden.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al crear la orden: $e'),
          backgroundColor: Colors.red,
        ),
      );

      print('ERROR CREANDO ORDEN: $e');
    }

    Future<void> _createOrder(dynamic table) async {
      final tableId = table['id'];

      if (tableId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se encontró el ID de la mesa.'),
            backgroundColor: Colors.red,
          ),
        );

        return;
      }

      try {
        final result = await _apiService.createOrder(
          tableId: int.parse(tableId.toString()),
        );

        if (!mounted) return;

        if (result['order'] != null) {
          final order = result['order'];

          final orderId = int.parse(order['id'].toString());

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => OrderScreen(
                orderId: orderId,
                tableId: int.parse(tableId.toString()),
                tableName: table['name'] ?? 'Mesa',
              ),
            ),
          );

          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['message'] ?? 'No fue posible crear la orden.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      } catch (e) {
        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al crear la orden: $e'),
            backgroundColor: Colors.red,
          ),
        );

        print('ERROR CREANDO ORDEN: $e');
      }
    }
  }

  Future<void> _openOrCreateOrder(dynamic table) async {
    if (!AuthSession.hasPermission('pos.orders.create')) return;

    final tableId = table['id'];

    if (tableId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontró el ID de la mesa.'),
          backgroundColor: Colors.red,
        ),
      );

      return;
    }

    try {
      final result = await _apiService.createOrder(
        tableId: int.parse(tableId.toString()),
      );

      if (!mounted) return;

      if (result['order'] != null) {
        final order = result['order'];

        final orderId = int.parse(order['id'].toString());

        final tableIdValue = int.parse(tableId.toString());

        final tableName = table['name'] ?? 'Mesa';

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OrderScreen(
              orderId: orderId,
              tableId: tableIdValue,
              tableName: tableName,
            ),
          ),
        );

        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result['message'] ?? 'No fue posible abrir la orden.'),
          backgroundColor: Colors.red,
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al abrir la orden: $e'),
          backgroundColor: Colors.red,
        ),
      );

      print('ERROR ABRIENDO ORDEN: $e');
    }
  }

  double _toDouble(dynamic value) {
    if (value == null) return 0;

    if (value is num) {
      return value.toDouble();
    }

    return double.tryParse(value.toString()) ?? 0;
  }

  Future<void> _handleTableTap(dynamic table) async {
    final tableId = table['id'];

    if (tableId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se encontró el ID de la mesa.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => OrdersForTableScreen(
            tableId: int.parse(tableId.toString()),
            tableName: table['name'] ?? 'Mesa',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No fue posible consultar las órdenes: $e'),
          backgroundColor: Colors.red,
        ),
      );

      print('ERROR CONSULTANDO ORDENES: $e');
    }
  }

  Future<void> _showTableOptions(dynamic table) async {
    final isOccupied = _occupiedTableIds.contains(table['id'].toString());
    final canReassign =
        isOccupied && AuthSession.hasPermission('pos.tables.reassign_waiter');
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                table['name']?.toString() ?? 'Mesa',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.receipt_long_rounded),
                title: const Text('Ver órdenes'),
                onTap: () => Navigator.pop(sheetContext, 'orders'),
              ),
              if (canReassign)
                ListTile(
                  leading: const Icon(
                    Icons.swap_horiz_rounded,
                    color: Color(0xFF2563EB),
                  ),
                  title: const Text('Cambiar mesero'),
                  subtitle: Text(
                    'Actualmente: ${_tableWaiters[table['id'].toString()] ?? 'Sin asignar'}',
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'reassign'),
                ),
            ],
          ),
        ),
      ),
    );

    if (!mounted) return;
    if (action == 'orders') {
      await _handleTableTap(table);
    } else if (action == 'reassign') {
      await _reassignWaiter(table);
    }
  }

  Future<void> _reassignWaiter(dynamic table) async {
    try {
      final users = await _apiService.getAssignableWaiters();
      if (!mounted) return;
      if (users.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay usuarios activos disponibles.')),
        );
        return;
      }

      final selected = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Asignar mesero · ${table['name'] ?? 'Mesa'}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: users.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 56),
                    itemBuilder: (_, index) {
                      final user = users[index];
                      return ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFEFF6FF),
                          child: Icon(
                            Icons.person_rounded,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        title: Text(user['name']?.toString() ?? 'Usuario'),
                        subtitle: user['email']?.toString().isNotEmpty == true
                            ? Text(user['email'].toString())
                            : null,
                        onTap: () => Navigator.pop(sheetContext, user),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;

      await _apiService.reassignTableWaiter(
        tableId: int.parse(table['id'].toString()),
        userId: int.parse(selected['id'].toString()),
      );
      if (!mounted) return;
      await _loadFloorPlan();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Mesa asignada a ${selected['name'] ?? 'usuario'}.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo reasignar la mesa: $error')),
      );
    }
  }

  void _showCreateOrderDialog(dynamic table) {
    final name = table['name'] ?? 'Mesa';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),

                const SizedBox(height: 24),

                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEDD5),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(
                    Icons.table_restaurant_rounded,
                    size: 34,
                    color: Color(0xFFF97316),
                  ),
                ),

                const SizedBox(height: 16),

                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),

                const SizedBox(height: 6),

                const Text(
                  'Mesa disponible',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
                ),

                const SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);

                      await _createOrder(table);
                    },
                    icon: const Icon(Icons.add_shopping_cart_rounded),
                    label: const Text(
                      'Crear orden',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF97316),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 10),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// FONDO DEL PLANO
// ============================================================

class FloorGridPainter extends CustomPainter {
  final double scale;

  FloorGridPainter({required this.scale});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFEFF2F5)
      ..strokeWidth = 1;

    final gridSize = 40 * scale;

    if (gridSize < 8) return;

    for (double x = 0; x <= size.width; x += gridSize) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }

    for (double y = 0; y <= size.height; y += gridSize) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant FloorGridPainter oldDelegate) {
    return oldDelegate.scale != scale;
  }
}
