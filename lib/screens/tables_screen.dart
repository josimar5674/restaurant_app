import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/floor_plan_service.dart';
import '../services/api_service.dart';
import 'order_screen.dart';
import 'orders_for_table_screen.dart';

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
  bool _loading = true;
  String? _error;

  List<dynamic> _areas = [];
  int _selectedAreaIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadFloorPlan();
  }

  Future<void> _loadFloorPlan() async {
    try {
      final result = await _floorPlanService.getFloorPlan();

      if (!mounted) return;

      setState(() {
        _areas = result['data']['areas'] ?? [];
        _loading = false;
        _selectedAreaIndex = 0;
      });

      print('Áreas recibidas: ${_areas.length}');
    } catch (e) {
      if (!mounted) return;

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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: Row(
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

          const SizedBox(width: 40),

          // Selector de área
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                value: _selectedAreaIndex,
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
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.room_rounded,
                          size: 18,
                          color: Color(0xFFF97316),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${area['name']}  ·  $tables mesas',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  );
                }),
                onChanged: (value) {
                  if (value == null) return;

                  setState(() {
                    _selectedAreaIndex = value;
                  });
                },
              ),
            ),
          ),

          const Spacer(),

          // Estado disponible
          _buildStatusIndicator(
            color: const Color(0xFF22C55E),
            label: 'Disponible',
          ),

          const SizedBox(width: 18),

          // Estado ocupada
          _buildStatusIndicator(
            color: const Color(0xFFEF4444),
            label: 'Ocupada',
          ),

          const SizedBox(width: 18),

          // Estado pago
          _buildStatusIndicator(
            color: const Color(0xFFF59E0B),
            label: 'Por cobrar',
          ),

          const SizedBox(width: 24),

          IconButton(
            onPressed: _loadFloorPlan,
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh_rounded),
          ),

          const SizedBox(width: 8),

          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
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

    final width = _toDouble(table['width']) * scale;
    final height = _toDouble(table['height']) * scale;

    return Positioned(
      left: (x * scale) - (width / 2),
      top: (y * scale) - (height / 2),
      width: width,
      height: height,
      child: Transform.rotate(
        angle: rotation * math.pi / 180,
        child: GestureDetector(
          onTap: () {
            _handleTableTap(table);
          },
          child: shape == 'round'
              ? _buildRoundTable(name, width, height)
              : _buildSquareTable(name, width, height),
        ),
      ),
    );
  }

  Widget _buildSquareTable(String name, double width, double height) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        // Sillas
        Positioned(left: -10, child: _chair()),
        Positioned(right: -10, child: _chair()),
        Positioned(top: -10, child: _chair()),
        Positioned(bottom: -10, child: _chair()),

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

  Widget _buildRoundTable(String name, double width, double height) {
    final size = math.min(width, height) * 0.82;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(left: -8, child: _chair()),
        Positioned(right: -8, child: _chair()),
        Positioned(top: -8, child: _chair()),
        Positioned(bottom: -8, child: _chair()),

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

  Widget _chair() {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: const Color(0xFF94A3B8),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF64748B), width: 1),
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
