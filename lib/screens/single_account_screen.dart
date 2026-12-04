import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'checkout_payment_screen.dart';

class SingleAccountScreen extends StatefulWidget {
  final int tableId;
  final String tableName;
  final int? clientId;
  final String clientName;

  const SingleAccountScreen({
    super.key,
    required this.tableId,
    required this.tableName,
    this.clientId,
    this.clientName = 'Consumidor final',
  });

  @override
  State<SingleAccountScreen> createState() => _SingleAccountScreenState();
}

class _SingleAccountScreenState extends State<SingleAccountScreen> {
  final ApiService _apiService = ApiService();

  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _checkout;
  bool _creatingAccount = false;
  int? _discountedAccountId;

  @override
  void initState() {
    super.initState();
    _loadCheckout();
  }

  Future<void> _loadCheckout() async {
    try {
      await _apiService.clearEmptyCheckoutAccounts(tableId: widget.tableId);
      final openAccount = await _apiService.getOpenCheckoutAccount(
        tableId: widget.tableId,
      );

      if (openAccount?['name'] == 'Cuenta por productos') {
        throw Exception(
          'Ya existe una cuenta por productos pendiente. Continúa esa cuenta antes de cambiar la modalidad.',
        );
      }

      final existingAccount = openAccount;
      final applications = (existingAccount?['discounts'] as List? ?? []);
      if (existingAccount != null &&
          existingAccount['name'] == 'Cuenta de mesa' &&
          (applications.isNotEmpty || existingAccount['invoice'] is Map)) {
        final accountId = int.parse(existingAccount['id'].toString());
        _discountedAccountId = accountId;
        final orders = (existingAccount['orders'] as List? ?? [])
            .whereType<Map>()
            .map((order) => Map<String, dynamic>.from(order))
            .toList();
        final items = <Map<String, dynamic>>[];
        for (final order in orders) {
          for (final rawItem in order['items'] as List? ?? []) {
            if (rawItem is Map) {
              items.add({
                ...Map<String, dynamic>.from(rawItem),
                'order_id': order['id'],
              });
            }
          }
        }
        if (!mounted) return;
        setState(() {
          _checkout = {...existingAccount, 'orders': orders, 'items': items};
          _loading = false;
          _error = null;
        });
        return;
      }

      final result = await _apiService.getTableCheckout(
        tableId: widget.tableId,
      );

      if (!mounted) return;

      setState(() {
        _checkout = result;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _createCheckoutAccount() async {
    setState(() {
      _creatingAccount = true;
    });

    try {
      // Crear la cuenta consolidada en Laravel.
      final createdAccount = _discountedAccountId == null
          ? await _apiService.createCheckoutAccount(
              tableId: widget.tableId,
              clientId: widget.clientId,
            )
          : {'id': _discountedAccountId};

      if (_discountedAccountId != null) {
        await _apiService.setCheckoutAccountClient(
          accountId: _discountedAccountId!,
          clientId: widget.clientId,
        );
      }

      // Recuperar la cuenta con sus órdenes y productos.
      final account = await _apiService.getCheckoutAccount(
        accountId: int.parse(createdAccount['id'].toString()),
        tableId: widget.tableId,
      );

      if (!mounted) return;

      // Abrir la pantalla de pagos.
      final paid = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => CheckoutPaymentScreen(
            account: account,
            tableName: widget.tableName,
            clientName: widget.clientName,
          ),
        ),
      );

      if (paid == true && mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() {
          _creatingAccount = false;
        });
      }
    }
  }

  String _money(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return 'L ${amount.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Cuenta de ${widget.tableName}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFF97316)),
            )
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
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
                      onPressed: () {
                        setState(() {
                          _loading = true;
                        });
                        _loadCheckout();
                      },
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            )
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    final checkout = _checkout!;
    final items = (checkout['items'] as List?) ?? [];
    final orders = (checkout['orders'] as List?) ?? [];

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Resumen de consumo',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),

              const SizedBox(height: 6),

              Text(
                '${orders.length} ${orders.length == 1 ? 'orden' : 'órdenes'}',
                style: const TextStyle(color: Color(0xFF64748B)),
              ),

              const SizedBox(height: 20),

              ...items.map((item) {
                final name = item['product_name']?.toString() ?? 'Producto';

                final variant = item['variant_name']?.toString();

                final quantity =
                    double.tryParse(item['quantity']?.toString() ?? '1') ?? 1;

                final modifiers = (item['modifiers'] as List?) ?? [];

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (variant != null && variant.isNotEmpty)
                                  Text(
                                    variant,
                                    style: const TextStyle(
                                      color: Color(0xFF64748B),
                                      fontSize: 13,
                                    ),
                                  ),
                                Text(
                                  'Orden #${item['order_id']} · Cantidad: ${quantity.toStringAsFixed(quantity % 1 == 0 ? 0 : 2)}',
                                  style: const TextStyle(
                                    color: Color(0xFF64748B),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _money(item['total']),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),

                      if (modifiers.isNotEmpty) ...[
                        const Divider(height: 20),
                        ...modifiers.map((modifier) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              '+ ${modifier['modifier_name'] ?? 'Modificador'}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                );
              }),
            ],
          ),
        ),

        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: Column(
            children: [
              _summaryRow('Subtotal', _money(checkout['subtotal'])),
              const SizedBox(height: 8),
              _summaryRow('Descuentos', _money(checkout['discount'])),
              const SizedBox(height: 8),
              _summaryRow('Impuestos', _money(checkout['tax'])),
              const Divider(height: 24),
              _summaryRow(
                'Total de la cuenta',
                _money(checkout['total']),
                total: true,
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _creatingAccount || items.isEmpty
                      ? null
                      : _createCheckoutAccount,
                  icon: _creatingAccount
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.receipt_long_rounded),
                  label: Text(
                    _creatingAccount
                        ? 'Creando cuenta...'
                        : _discountedAccountId == null
                        ? 'Crear cuenta de cobro'
                        : 'Continuar al cobro',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFCBD5E1),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool total = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: total ? 17 : 14,
              fontWeight: total ? FontWeight.w800 : FontWeight.w500,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: total ? 21 : 14,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
