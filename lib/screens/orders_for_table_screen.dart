import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'order_screen.dart';
import 'dart:async';
import 'close_table_screen.dart';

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
  String? _error;
  List<dynamic> _orders = [];
  Timer? _kitchenTimer;
  DateTime _currentTime = DateTime.now();

  @override
  void initState() {
    super.initState();

    _loadOrders();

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

  Future<void> _loadOrders() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _apiService.getActiveOrdersForTable(
        tableId: widget.tableId,
      );

      if (!mounted) return;

      setState(() {
        _orders = result['orders'] ?? [];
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

  Future<void> _openOrder(dynamic order) async {
    final orderId = int.parse(order['id'].toString());

    final changed = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OrderScreen(
          orderId: orderId,
          tableId: widget.tableId,
          tableName: widget.tableName,
        ),
      ),
    );

    if (changed == true && mounted) {
      await _loadOrders();
    }
  }

  Future<void> _createNewOrder() async {
    try {
      final result = await _apiService.createOrder(tableId: widget.tableId);

      final order = result['order'];

      if (!mounted) return;

      await _openOrder(order);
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
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: _orders.isEmpty
                  ? null
                  : () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CloseTableScreen(
                            tableId: widget.tableId,
                            tableName: widget.tableName,
                          ),
                        ),
                      );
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

          SizedBox(
            width: double.infinity,
            height: 60,
            child: ElevatedButton.icon(
              onPressed: _createNewOrder,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'Nueva orden',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFF97316),
                foregroundColor: Colors.white,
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
                    Text(
                      'Orden #${order['id']}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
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
