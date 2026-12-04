import 'package:flutter/material.dart';
import '../services/auth_session.dart';

import '../services/api_service.dart';
import 'order_screen.dart';
import 'dart:async';
import 'close_table_screen.dart';
import 'order_history_screen.dart';
import 'pre_account_screen.dart';

class OrdersForTableScreen extends StatefulWidget {
  final int tableId;
  final String tableName;

  const OrdersForTableScreen({
    super.key,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<OrdersForTableScreen> createState() => _OrdersForTableScreenState();
}

class _OrdersForTableScreenState extends State<OrdersForTableScreen> {
  final ApiService _apiService = ApiService();

  bool _loading = true;
  bool _preAccountEnabled = false;
  String? _error;
  List<dynamic> _orders = [];
  int? _currentUserId;
  Timer? _kitchenTimer;
  DateTime _currentTime = DateTime.now();

  @override
  void initState() {
    super.initState();

    _loadOrders();
    _loadPreAccountAvailability();

    _kitchenTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;

      setState(() {
        _currentTime = DateTime.now();
      });
    });
  }

  @override
  void dispose() {
    _kitchenTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadOrders({bool showLoading = true}) async {
    setState(() {
      _loading = showLoading;
      _error = null;
    });

    try {
      final currentUserId = await AuthSession.getUserId();
      final result = await _apiService.getActiveOrdersForTable(
        tableId: widget.tableId,
      );

      if (!mounted) return;

      setState(() {
        _orders = result['orders'] ?? [];
        _currentUserId = currentUserId;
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

  bool get _canViewCheckout =>
      AuthSession.hasPermission('pos.checkout.view') ||
      AuthSession.hasPermission('pos.checkout.close') ||
      AuthSession.hasPermission('pos.checkout.pay');

  int? get _assignedUserId {
    for (final order in _orders) {
      if (order is! Map) continue;
      final user = order['user'];
      final rawId = order['user_id'] ?? (user is Map ? user['id'] : null);
      final id = int.tryParse(rawId?.toString() ?? '');
      if (id != null) return id;
    }
    return null;
  }

  String? get _assignedUserName {
    for (final order in _orders) {
      if (order is! Map || order['user'] is! Map) continue;
      final user = order['user'] as Map;
      final name = [user['first_name'], user['last_name']]
          .where((part) => part != null && part.toString().trim().isNotEmpty)
          .join(' ')
          .trim();
      if (name.isNotEmpty) return name;
    }
    return null;
  }

  bool get _assignedToAnotherUser {
    final assignedId = _assignedUserId;
    return _orders.isNotEmpty &&
        assignedId != null &&
        _currentUserId != assignedId;
  }

  bool _orderPrintsComplete(dynamic order) {
    if (order is! Map) return false;
    final items = order['items'] as List? ?? [];
    if (items.isEmpty) return false;

    return items.every((rawItem) {
      if (rawItem is! Map) return false;
      final jobs = rawItem['kitchen_print_jobs'] as List? ?? [];
      return jobs.isNotEmpty &&
          jobs.every((job) => job is Map && job['status'] == 'printed');
    });
  }

  Future<void> _loadPreAccountAvailability() async {
    if (!_canViewCheckout) return;

    try {
      final configuration = await _apiService.getFiscalConfiguration();
      if (!mounted) return;

      setState(() {
        _preAccountEnabled = configuration?['precuenta_habilitada'] == true;
      });
    } catch (_) {
      if (mounted) setState(() => _preAccountEnabled = false);
    }
  }

  Future<void> _openPreAccount() async {
    if (!_preAccountEnabled || !_canViewCheckout) return;

    try {
      final result = await _apiService.getPreAccount(tableId: widget.tableId);
      final checkout = Map<String, dynamic>.from(result['checkout'] as Map);
      final items = (checkout['items'] as List?) ?? [];

      if (!mounted) return;
      if (items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay productos para la precuenta.')),
        );
        return;
      }

      final business = result['business'] is Map
          ? Map<String, dynamic>.from(result['business'] as Map)
          : <String, dynamic>{};

      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => PreAccountScreen(
            checkout: checkout,
            business: business,
            tableName: widget.tableName,
            tableId: widget.tableId,
            account: result['account'] is Map
                ? Map<String, dynamic>.from(result['account'] as Map)
                : null,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No fue posible generar la precuenta: $e')),
      );
    }
  }

  Future<void> _openOrder(dynamic order) async {
    final orderId = int.parse(order['id'].toString());

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderScreen(
          orderId: orderId,
          tableId: widget.tableId,
          tableName: widget.tableName,
        ),
      ),
    );

    if (mounted) {
      await _loadOrders(showLoading: false);
    }
  }

  Future<void> _createNewOrder() async {
    if (!AuthSession.hasPermission('pos.orders.create')) return;
    if (_assignedToAnotherUser) return;

    try {
      final result = await _apiService.createOrder(tableId: widget.tableId);
      final order = result['order'];

      if (!mounted) return;

      if (order is! Map) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result['message']?.toString() ?? 'No fue posible crear la orden.',
            ),
          ),
        );
        await _loadOrders();
        return;
      }

      await _openOrder(Map<String, dynamic>.from(order));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No fue posible crear la orden: $e')),
      );
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'open':
        return 'Abierta';
      case 'sent':
        return 'En cocina';
      case 'received':
        return 'Recibida';
      default:
        return status;
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'open':
        return const Color(0xFF16A34A);
      case 'sent':
        return const Color(0xFFF97316);
      case 'received':
        return const Color(0xFF2563EB);
      default:
        return Colors.grey;
    }
  }

  Duration? _getKitchenDuration(dynamic order) {
    final items = (order['items'] as List?) ?? [];

    if (items.isEmpty) return null;

    Duration? longestDuration;

    for (final item in items) {
      final sentAtValue = item['sent_to_kitchen_at']?.toString();

      if (sentAtValue == null || sentAtValue.isEmpty) continue;

      final sentAt = DateTime.tryParse(sentAtValue)?.toLocal();

      if (sentAt == null) continue;

      final receivedAtValue = item['received_at']?.toString();

      final receivedAt = receivedAtValue == null
          ? null
          : DateTime.tryParse(receivedAtValue)?.toLocal();

      // Si ya se recibió el platillo, conservamos su tiempo final.
      final endTime = receivedAt ?? _currentTime;
      final elapsed = endTime.difference(sentAt);

      final duration = elapsed.isNegative ? Duration.zero : elapsed;

      if (longestDuration == null || duration > longestDuration) {
        longestDuration = duration;
      }
    }

    // Si todos los platillos tienen hora de recepción,
    // devolvemos el tiempo mayor sin seguir incrementándolo.
    return longestDuration;
  }

  String _formatKitchenDuration(Duration duration) {
    if (duration.inMinutes >= 60) {
      return '60+';
    }

    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(widget.tableName),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Historial de órdenes',
            icon: const Icon(Icons.history_rounded),
            onPressed: () async {
              final reopened = await Navigator.push<bool>(
                context,
                MaterialPageRoute(
                  builder: (_) => OrderHistoryScreen(
                    tableId: widget.tableId,
                    tableName: widget.tableName,
                  ),
                ),
              );
              if (reopened == true && mounted) {
                await _loadOrders(showLoading: false);
              }
            },
          ),
          if (_preAccountEnabled && _orders.isNotEmpty && _canViewCheckout)
            IconButton(
              tooltip: 'Generar precuenta',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: _openPreAccount,
            ),
          if (AuthSession.hasPermission('pos.checkout.close'))
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                onPressed: _orders.isEmpty
                    ? null
                    : () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CloseTableScreen(
                              tableId: widget.tableId,
                              tableName: widget.tableName,
                            ),
                          ),
                        );
                        if (!mounted) return;
                        await _loadOrders();
                      },
                icon: const Icon(Icons.point_of_sale_rounded),
                label: const Text('Cerrar mesa'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFEA580C),
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: Colors.red,
            ),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadOrders,
              child: const Text('Reintentar'),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Órdenes de ${widget.tableName}',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 20),

          Expanded(
            child: _orders.isEmpty
                ? const Center(
                    child: Text(
                      'No hay órdenes activas.',
                      style: TextStyle(fontSize: 18, color: Colors.grey),
                    ),
                  )
                : ListView.separated(
                    itemCount: _orders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      return _buildOrderCard(_orders[index]);
                    },
                  ),
          ),

          const SizedBox(height: 16),

          if (AuthSession.hasPermission('pos.orders.create'))
            SizedBox(
              width: double.infinity,
              height: 60,
              child: ElevatedButton.icon(
                onPressed: _assignedToAnotherUser ? null : _createNewOrder,
                icon: Icon(
                  _assignedToAnotherUser
                      ? Icons.lock_outline_rounded
                      : Icons.add_rounded,
                ),
                label: Text(
                  _assignedToAnotherUser
                      ? 'Mesa asignada a ${_assignedUserName ?? 'otro mesero'}'
                      : 'Nueva orden',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _assignedToAnotherUser
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFFF97316),
                  foregroundColor: _assignedToAnotherUser
                      ? const Color(0xFF64748B)
                      : Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOrderCard(dynamic order) {
    final status = order['status'].toString();
    final total = double.tryParse(order['total'].toString()) ?? 0;

    final editable = status == 'open';
    final kitchenDuration = _getKitchenDuration(order);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openOrder(order),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: _statusColor(status).withOpacity(.12),

                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  editable ? Icons.edit_note_rounded : Icons.restaurant_rounded,
                  color: _statusColor(status),

                  size: 28,
                ),
              ),

              const SizedBox(width: 16),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Orden #${order['id']}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (_orderPrintsComplete(order)) ...[
                          const SizedBox(width: 7),
                          const Tooltip(
                            message: 'Envío completado a todas las impresoras',
                            child: Icon(
                              Icons.check_circle_rounded,
                              color: Color(0xFF16A34A),
                              size: 19,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          _statusLabel(status),
                          style: TextStyle(
                            color: _statusColor(status),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (status == 'sent' && kitchenDuration != null) ...[
                          const SizedBox(width: 8),
                          Text(
                            _formatKitchenDuration(kitchenDuration),
                            style: const TextStyle(
                              color: Color(0xFFF97316),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),

              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'L ${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Icon(
                    editable
                        ? Icons.chevron_right_rounded
                        : Icons.visibility_outlined,
                    color: Colors.grey,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
