import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';
import 'catalog_screen.dart';
import 'product_configurator_screen.dart';
import 'dart:async';

class OrderScreen extends StatefulWidget {
  final int orderId;
  final int tableId;
  final String tableName;

  const OrderScreen({
    super.key,
    required this.orderId,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  final ApiService _apiService = ApiService();
  final PrinterService _printerService = PrinterService();

  bool _loading = true;
  String? _error;

  Map<String, dynamic>? _order;
  double _sendProgress = 0;
  bool _sendingToKitchen = false;
  bool _deletingOrder = false;
  String? _kitchenPrintFeedback;
  Timer? _kitchenTimer;

  DateTime _currentTime = DateTime.now();

  final Set<int> _receivingItems = {};

  bool get _kitchenPrintsComplete {
    final items = (_order?['items'] as List?) ?? [];
    if (items.isEmpty) return false;

    return items.every((rawItem) {
      if (rawItem is! Map) return false;
      final jobs = rawItem['kitchen_print_jobs'] as List? ?? [];
      return jobs.isNotEmpty &&
          jobs.every((job) => job is Map && job['status'] == 'printed');
    });
  }

  List<Map<String, dynamic>> get _pendingKitchenPrintJobs {
    final pending = <Map<String, dynamic>>[];
    for (final rawItem in (_order?['items'] as List?) ?? []) {
      if (rawItem is! Map) continue;
      for (final rawJob in rawItem['kitchen_print_jobs'] as List? ?? []) {
        if (rawJob is Map && rawJob['status'] != 'printed') {
          pending.add(Map<String, dynamic>.from(rawJob));
        }
      }
    }
    return pending;
  }

  bool get _showKitchenPrintStatus {
    final status = _order?['status']?.toString();
    return _sendingToKitchen ||
        _kitchenPrintsComplete ||
        _pendingKitchenPrintJobs.isNotEmpty ||
        _kitchenPrintFeedback != null ||
        (['sent', 'received'].contains(status) && !_kitchenPrintsComplete);
  }

  @override
  void initState() {
    super.initState();
    _loadOrder();

    _kitchenTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() {
        _currentTime = DateTime.now();
      });
    });
  }

  Future<void> _loadOrder() async {
    try {
      final result = await _apiService.getOrder(orderId: widget.orderId);

      if (!mounted) return;

      setState(() {
        _order = result['order'];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Duration? _getKitchenDuration(dynamic item) {
    final sentAtValue = item['sent_to_kitchen_at']?.toString();

    if (sentAtValue == null || sentAtValue.isEmpty) {
      return null;
    }

    final sentAt = DateTime.tryParse(sentAtValue)?.toLocal();

    if (sentAt == null) {
      return null;
    }

    final receivedAtValue = item['received_at']?.toString();

    final receivedAt = receivedAtValue == null
        ? null
        : DateTime.tryParse(receivedAtValue)?.toLocal();

    final endTime = receivedAt ?? _currentTime;

    final difference = endTime.difference(sentAt);

    return difference.isNegative ? Duration.zero : difference;
  }

  String _formatKitchenDuration(Duration duration) {
    if (duration.inMinutes >= 60) {
      return '60+';
    }

    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  void _updateSendProgress(DragUpdateDetails details, double maxWidth) {
    if (_sendingToKitchen) {
      return;
    }

    setState(() {
      _sendProgress += details.delta.dx / maxWidth;

      _sendProgress = _sendProgress.clamp(0.0, 1.0);
    });
  }

  void _cancelSendProgress() {
    if (_sendingToKitchen) {
      return;
    }

    setState(() {
      _sendProgress = 0;
    });
  }

  Future<void> _markItemReceived(dynamic item) async {
    if (!AuthSession.hasPermission('pos.orders.receive')) return;

    final itemId = int.tryParse(item['id'].toString());

    if (itemId == null || _receivingItems.contains(itemId)) {
      return;
    }

    setState(() {
      _receivingItems.add(itemId);
    });

    try {
      await _apiService.markItemReceived(
        orderId: widget.orderId,
        itemId: itemId,
      );

      if (!mounted) return;

      await _loadOrder();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${item['product_name'] ?? 'Platillo'} marcado como recibido.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No fue posible recibir el platillo: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _receivingItems.remove(itemId);
        });
      }
    }
  }

  Future<void> _sendToKitchen() async {
    if (!AuthSession.hasPermission('pos.orders.send')) return;

    final items = (_order?['items'] as List?) ?? [];

    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Agrega al menos un producto antes de enviar a cocina.',
          ),
        ),
      );
      return;
    }
    if (_sendingToKitchen) return;

    setState(() {
      _sendingToKitchen = true;
      _sendProgress = 1;
      _kitchenPrintFeedback = null;
    });

    try {
      final order = _order;
      if (order == null) {
        throw Exception('No se pudo cargar la orden para enviarla a cocina.');
      }

      // Laravel creates one pending job per product and printer. The app only
      // prints these pending destinations, then records each result separately.
      final prepared = await _apiService.sendOrderToKitchen(
        orderId: widget.orderId,
      );
      final printerGroups = (prepared['printers'] as List? ?? [])
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList();
      final orderForPrinting = Map<String, dynamic>.from(order);
      orderForPrinting['sent_by_name'] = await AuthSession.getUserName();

      final failures = <String>[];
      for (final group in printerGroups) {
        final printer = Map<String, dynamic>.from(group['printer'] as Map);
        final jobs = (group['jobs'] as List? ?? [])
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList();
        final jobIds = jobs
            .map((job) => int.tryParse(job['id']?.toString() ?? ''))
            .whereType<int>()
            .toList();
        final itemsToPrint = jobs
            .where((job) => job['item'] is Map)
            .map((job) => Map<String, dynamic>.from(job['item'] as Map))
            .toList();

        try {
          await _printerService.printKitchenOrder(
            order: orderForPrinting,
            printer: printer,
            items: itemsToPrint,
          );
          await _apiService.recordKitchenPrintResults(
            orderId: widget.orderId,
            jobIds: jobIds,
            printed: true,
          );
        } catch (error) {
          final message = error.toString().replaceFirst('Exception: ', '');
          try {
            await _apiService.recordKitchenPrintResults(
              orderId: widget.orderId,
              jobIds: jobIds,
              printed: false,
              error: message,
            );
          } catch (_) {
            // Keep the local failure visible even if the server cannot be
            // reached to save the failure status.
          }
          failures.add('${printer['name'] ?? 'Impresora'}: $message');
        }
      }

      await _loadOrder();

      if (!mounted) return;

      setState(() {
        _sendingToKitchen = false;
        _sendProgress = 1;
      });

      if (failures.isEmpty) {
        setState(() => _kitchenPrintFeedback = null);
      } else {
        setState(() {
          _sendProgress = 0;
          _kitchenPrintFeedback = failures.join(' · ');
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _sendingToKitchen = false;
        _sendProgress = 0;
        _kitchenPrintFeedback = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _buildSendToKitchenSlider() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        const knobSize = 54.0;

        final availableWidth = width - knobSize;

        return Container(
          height: 62,
          decoration: BoxDecoration(
            color: const Color(0xFFF97316),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Stack(
            children: [
              const Center(
                child: Text(
                  'Desliza para enviar a cocina',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),

              Positioned(
                left: _sendProgress * availableWidth + 4,
                top: 4,
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    _updateSendProgress(details, availableWidth);
                  },
                  onHorizontalDragEnd: (_) {
                    if (_sendProgress >= 0.85) {
                      _sendToKitchen();
                    } else {
                      _cancelSendProgress();
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: knobSize,
                    height: knobSize,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: _sendingToKitchen
                        ? const Padding(
                            padding: EdgeInsets.all(15),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Color(0xFFF97316),
                            ),
                          )
                        : const Icon(
                            Icons.double_arrow_rounded,
                            color: Color(0xFFF97316),
                          ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _kitchenTimer?.cancel();
    super.dispose();
  }

  Future<void> _openCatalog() async {
    if (!AuthSession.hasPermission('pos.orders.create')) return;

    final added = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CatalogScreen(
          orderId: widget.orderId,
          tableId: widget.tableId,
          tableName: widget.tableName,
        ),
      ),
    );

    if (added == true && mounted) {
      await _loadOrder();
    }
  }

  Future<void> _editOrderItem(dynamic item) async {
    if (!AuthSession.hasPermission('pos.orders.edit')) return;

    try {
      final productId = int.parse(item['product_id'].toString());

      final product = await _apiService.getProduct(productId);

      if (!mounted) return;

      final updated = await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ProductConfiguratorScreen(
            product: product,
            orderId: widget.orderId,
            tableId: widget.tableId,
            tableName: widget.tableName,
            orderItemId: int.parse(item['id'].toString()),
            orderItem: item,
          ),
        ),
      );

      if (updated == true && mounted) {
        await _loadOrder();
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No fue posible editar el producto: $e')),
      );
    }
  }

  Future<void> _deleteOrderItem(dynamic item) async {
    if (!AuthSession.hasPermission('pos.orders.edit')) return;

    final productName = item['product_name']?.toString() ?? 'este producto';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Eliminar producto'),
          content: Text('¿Deseas eliminar "$productName" de la orden?'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context, false);
              },
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context, true);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
                foregroundColor: Colors.white,
              ),
              child: const Text('Eliminar'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) {
      return;
    }

    try {
      await _apiService.deleteOrderItem(
        orderId: widget.orderId,
        itemId: int.parse(item['id'].toString()),
      );

      if (!mounted) return;

      await _loadOrder();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Producto eliminado correctamente.')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No fue posible eliminar el producto: $e')),
      );
    }
  }

  Future<void> _confirmDeleteOrder() async {
    if (!AuthSession.hasPermission('pos.orders.delete') || _deletingOrder) {
      return;
    }

    final status = _order?['status']?.toString();
    final wasSent = status == 'sent' || status == 'received';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar orden'),
        content: Text(
          wasSent
              ? 'Esta orden ya fue enviada a cocina. Se eliminará del sistema, pero el personal de cocina podría estar preparándola. Confirma que ya fue avisado. Esta acción no se puede deshacer.'
              : 'Se eliminará la orden y sus productos. Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar orden'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deletingOrder = true);
    try {
      await _apiService.deleteOrder(orderId: widget.orderId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No fue posible eliminar la orden: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingOrder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (_order?['items'] as List?) ?? [];

    final subtotal =
        double.tryParse(_order?['subtotal']?.toString() ?? '0') ?? 0;

    final tax = double.tryParse(_order?['tax']?.toString() ?? '0') ?? 0;

    final total = double.tryParse(_order?['total']?.toString() ?? '0') ?? 0;
    final status = _order?['status']?.toString();
    final canDeleteOrder =
        AuthSession.hasPermission('pos.orders.delete') &&
        ['open', 'sent', 'received'].contains(status);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),

      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF334155)),
          onPressed: () {
            Navigator.pop(context, true);
          },
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.tableName,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Orden #${widget.orderId}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
          ],
        ),
        actions: [
          if (_kitchenPrintsComplete)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Tooltip(
                message: 'Envío completado a todas las impresoras configuradas',
                child: Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF16A34A),
                  size: 25,
                ),
              ),
            ),
          if (canDeleteOrder)
            IconButton(
              tooltip: 'Eliminar orden',
              onPressed: _deletingOrder ? null : _confirmDeleteOrder,
              icon: _deletingOrder
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline_rounded, color: Colors.red),
            ),
        ],
      ),

      body: Column(
        children: [
          // ============================================
          // INFORMACIÓN DE LA ORDEN
          // ============================================
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            color: Colors.white,
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFEDD5),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.table_restaurant_rounded,
                    color: Color(0xFFF97316),
                  ),
                ),

                const SizedBox(width: 14),

                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Mesa',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                    ),
                    Text(
                      widget.tableName,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),

                const Spacer(),

                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'ABIERTA',
                    style: TextStyle(
                      color: Color(0xFF15803D),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // ============================================
          // PRODUCTOS
          // ============================================
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFF97316)),
                  )
                : _error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.cloud_off_rounded,
                          size: 50,
                          color: Colors.redAccent,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No se pudo cargar la orden',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _error = null;
                            });

                            _loadOrder();
                          },
                          child: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  )
                : items.isEmpty
                ? _buildEmptyOrder()
                : ListView.separated(
                    padding: const EdgeInsets.all(20),
                    itemCount: _order?['status'] == 'open'
                        ? items.length + 1
                        : items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      if (index == items.length) {
                        if (_order?['status'] != 'open') {
                          return const SizedBox.shrink();
                        }

                        return _buildAddProductButton();
                      }

                      return _buildOrderItem(items[index]);
                    },
                  ),
          ),

          // ============================================
          // RESUMEN
          // ============================================
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: Column(
              children: [
                if (_showKitchenPrintStatus) ...[
                  _buildKitchenPrintStatus(),
                  const SizedBox(height: 12),
                ],
                _summaryRow('Subtotal', 'L ${subtotal.toStringAsFixed(2)}'),

                const SizedBox(height: 8),

                _summaryRow('Impuestos', 'L ${tax.toStringAsFixed(2)}'),

                const Divider(height: 24),

                _summaryRow(
                  'Total',
                  'L ${total.toStringAsFixed(2)}',
                  total: true,
                ),

                const SizedBox(height: 16),

                _kitchenPrintsComplete
                    ? const SizedBox.shrink()
                    : !AuthSession.hasPermission('pos.orders.send')
                    ? _buildSendPermissionDenied()
                    : items.isEmpty
                    ? _buildDisabledSendToKitchen()
                    : _buildSendToKitchenSlider(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSendPermissionDenied() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Text(
        'Tu rol no tiene permiso para enviar órdenes a cocina.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _buildKitchenPrintStatus() {
    final complete = _kitchenPrintsComplete;
    final pendingNames = _pendingKitchenPrintJobs
        .map((job) => job['printer_name']?.toString().trim() ?? '')
        .where((name) => name.isNotEmpty)
        .toSet()
        .join(', ');
    final detail = complete
        ? 'La comanda se envió a todas las impresoras configuradas.'
        : _sendingToKitchen
        ? 'Enviando la comanda a las impresoras…'
        : pendingNames.isNotEmpty
        ? 'Pendiente en: $pendingNames. Al reintentar, las impresoras que ya respondieron se omiten.'
        : (_kitchenPrintFeedback ??
              'Hay destinos de impresión pendientes. Puedes reintentar desde aquí.');
    final background = complete
        ? const Color(0xFFDCFCE7)
        : const Color(0xFFFFF7ED);
    final border = complete ? const Color(0xFF86EFAC) : const Color(0xFFFED7AA);
    final foreground = complete
        ? const Color(0xFF15803D)
        : const Color(0xFF9A3412);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            complete
                ? Icons.check_circle_rounded
                : Icons.pending_actions_rounded,
            color: foreground,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  complete
                      ? 'Envío completado'
                      : _sendingToKitchen
                      ? 'Enviando a cocina'
                      : 'Impresión pendiente',
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 11,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisabledSendToKitchen() {
    return Container(
      width: double.infinity,
      height: 62,
      decoration: BoxDecoration(
        color: const Color(0xFFE5E7EB),
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.lock_outline_rounded, color: Color(0xFF64748B), size: 22),
          SizedBox(width: 10),
          Text(
            'Agrega productos para enviar a cocina',
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyOrder() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x10000000),
                  blurRadius: 15,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: const Icon(
              Icons.restaurant_menu_rounded,
              size: 38,
              color: Color(0xFFF97316),
            ),
          ),

          const SizedBox(height: 18),

          const Text(
            'Orden vacía',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),

          const SizedBox(height: 6),

          const Text(
            'Agrega productos para comenzar.',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 14),
          ),
          const SizedBox(height: 24),

          _buildAddProductButton(),
        ],
      ),
    );
  }

  Widget _buildAddProductButton() {
    if (!AuthSession.hasPermission('pos.orders.create')) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Tu rol no tiene permiso para agregar productos a la orden.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF64748B)),
        ),
      );
    }

    return Center(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: _openCatalog,
          child: Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: const Color(0xFFFFEDD5),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFF97316), width: 2),
            ),
            child: const Icon(
              Icons.add_rounded,
              size: 38,
              color: Color(0xFFF97316),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrderItem(dynamic item) {
    final productName = item['product_name']?.toString() ?? 'Producto';

    final variantName = item['variant_name']?.toString();

    final quantity = double.tryParse(item['quantity']?.toString() ?? '1') ?? 1;

    final itemTotal = double.tryParse(item['total']?.toString() ?? '0') ?? 0;

    final modifiers = (item['modifiers'] as List?) ?? [];
    final notes = item['notes']?.toString().trim() ?? '';

    return Container(
      padding: const EdgeInsets.all(18),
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
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEDD5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.restaurant_rounded,
                  color: Color(0xFFF97316),
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      productName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),

                    if (variantName != null && variantName.isNotEmpty)
                      Text(
                        variantName,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 13,
                        ),
                      ),
                  ],
                ),
              ),

              if (_order?['status'] == 'open' &&
                  AuthSession.hasPermission('pos.orders.edit'))
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Editar',
                      onPressed: () => _editOrderItem(item),
                      icon: const Icon(
                        Icons.edit_rounded,
                        size: 20,
                        color: Color(0xFFF97316),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Eliminar',
                      onPressed: () => _deleteOrderItem(item),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ),
              const SizedBox(width: 8),

              Text(
                'L ${itemTotal.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),

          if (modifiers.isNotEmpty) ...[
            const SizedBox(height: 14),

            const Divider(),

            const SizedBox(height: 8),

            ...modifiers.map((modifier) {
              final name = modifier['modifier_name']?.toString() ?? '';

              final modifierTotal =
                  double.tryParse(modifier['total']?.toString() ?? '0') ?? 0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: Color(0xFF94A3B8),
                    ),

                    const SizedBox(width: 6),

                    Expanded(
                      child: Text(
                        name,
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 13,
                        ),
                      ),
                    ),

                    Text(
                      'L ${modifierTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],

          if (notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Comentario: $notes',
                style: const TextStyle(
                  color: Color(0xFF9A3412),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),

          Text(
            'Cantidad: ${quantity.toStringAsFixed(quantity % 1 == 0 ? 0 : 2)}',

            style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
          ),
          if (_order?['status'] == 'sent' &&
              item['sent_to_kitchen_at'] != null) ...[
            const SizedBox(height: 14),

            Builder(
              builder: (context) {
                final received = item['received_at'] != null;
                final duration = _getKitchenDuration(item);
                final itemId = int.tryParse(item['id'].toString());
                final isReceiving =
                    itemId != null && _receivingItems.contains(itemId);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          received
                              ? Icons.check_circle_rounded
                              : Icons.timer_outlined,
                          color: received
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFF97316),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            received ? 'PLATILLO RECIBIDO' : 'EN COCINA',
                            style: TextStyle(
                              color: received
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFEA580C),
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (duration != null)
                          Text(
                            _formatKitchenDuration(duration),
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    if (received)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF15803D),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Recibido correctamente',
                              style: TextStyle(
                                color: Color(0xFF15803D),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (AuthSession.hasPermission('pos.orders.receive'))
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: isReceiving
                              ? null
                              : () => _markItemReceived(item),
                          icon: isReceiving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_rounded),
                          label: const Text('Marcar como recibido'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool total = false}) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: total ? 17 : 14,
            fontWeight: total ? FontWeight.w800 : FontWeight.w500,
            color: total ? const Color(0xFF0F172A) : const Color(0xFF64748B),
          ),
        ),

        const Spacer(),

        Text(
          value,
          style: TextStyle(
            fontSize: total ? 20 : 14,
            fontWeight: total ? FontWeight.w800 : FontWeight.w600,
            color: const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
