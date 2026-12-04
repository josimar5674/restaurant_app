import 'package:flutter/material.dart';

import '../services/api_service.dart';
import 'checkout_payment_screen.dart';

class SeparateProductsScreen extends StatefulWidget {
  final int tableId;
  final String tableName;
  final int? clientId;
  final String clientName;

  const SeparateProductsScreen({
    super.key,
    required this.tableId,
    required this.tableName,
    this.clientId,
    this.clientName = 'Consumidor final',
  });

  @override
  State<SeparateProductsScreen> createState() => _SeparateProductsScreenState();
}

class _SeparateProductsScreenState extends State<SeparateProductsScreen> {
  final ApiService _apiService = ApiService();

  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<dynamic> _items = [];
  Map<int, double> _selectedQuantities = {};
  Map<String, dynamic>? _pendingAccount;

  double get _selectedTotal {
    return _items.fold<double>(0, (sum, item) {
      final available = _number(item['quantity']);
      final selected =
          _selectedQuantities[int.parse(item['id'].toString())] ?? 0;
      if (available <= 0 || selected <= 0) return sum;
      return sum + _number(item['total']) * selected / available;
    });
  }

  int get _selectedLineCount =>
      _selectedQuantities.values.where((quantity) => quantity > 0).length;

  @override
  void initState() {
    super.initState();
    _loadCheckout();
  }

  Future<void> _loadCheckout() async {
    try {
      final openAccount = await _apiService.getOpenCheckoutAccount(
        tableId: widget.tableId,
      );

      if (openAccount?['name'] == 'Cuenta por productos') {
        await _apiService.setCheckoutAccountClient(
          accountId: int.parse(openAccount!['id'].toString()),
          clientId: widget.clientId,
        );
        if (!mounted) return;
        setState(() {
          _pendingAccount = openAccount;
          _loading = false;
        });
        return;
      }

      await _apiService.clearEmptyCheckoutAccounts(tableId: widget.tableId);

      final checkout = await _apiService.getTableCheckout(
        tableId: widget.tableId,
      );

      if (!mounted) return;

      final items = checkout['items'] is List ? checkout['items'] as List : [];
      setState(() {
        _items = items;
        _selectedQuantities = {
          for (final item in items) int.parse(item['id'].toString()): 0,
        };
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

  double _number(dynamic value) =>
      double.tryParse(value?.toString() ?? '0') ?? 0;

  double _available(dynamic item) => _number(item['quantity']);

  double _stepFor(dynamic item) => _available(item) % 1 == 0 ? 1 : 0.1;

  String _quantityLabel(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

  String _money(dynamic value) => 'L ${_number(value).toStringAsFixed(2)}';

  void _changeQuantity(dynamic item, double delta) {
    final id = int.parse(item['id'].toString());
    final available = _available(item);
    final current = _selectedQuantities[id] ?? 0;
    final next = (current + delta).clamp(0.0, available).toDouble();

    setState(() {
      _selectedQuantities[id] = double.parse(next.toStringAsFixed(2));
    });
  }

  Future<void> _createSeparateAccount() async {
    final selectedItems = _selectedQuantities.entries
        .where((entry) => entry.value > 0)
        .map((entry) => {'order_item_id': entry.key, 'quantity': entry.value})
        .toList();

    if (selectedItems.isEmpty) return;

    setState(() => _saving = true);

    try {
      final created = await _apiService.createAccountFromSelectedItems(
        tableId: widget.tableId,
        items: selectedItems,
        clientId: widget.clientId,
      );
      final account = await _apiService.getCheckoutAccount(
        accountId: int.parse(created['id'].toString()),
        tableId: widget.tableId,
      );

      if (!mounted) return;

      setState(() => _pendingAccount = account);
      await _continuePayment(account);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _continuePayment(Map<String, dynamic> account) async {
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
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'La cuenta quedó pendiente. Puedes continuar el cobro aquí.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Separar productos · ${widget.tableName}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : _pendingAccount != null
          ? _buildPendingAccount()
          : _buildSelection(),
    );
  }

  Widget _buildError() {
    return Center(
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
                  _error = null;
                });
                _loadCheckout();
              },
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelection() {
    if (_items.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'No hay productos pendientes para separar.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Color(0xFF64748B)),
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Selecciona productos y cantidades',
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Los productos seleccionados irán a una cuenta individual. El resto seguirá pendiente en la mesa.',
                style: TextStyle(color: Color(0xFF64748B), height: 1.4),
              ),
              const SizedBox(height: 18),
              ..._items.map(_buildItemCard),
            ],
          ),
        ),
        _buildSelectionFooter(),
      ],
    );
  }

  Widget _buildItemCard(dynamic item) {
    final id = int.parse(item['id'].toString());
    final available = _available(item);
    final selected = _selectedQuantities[id] ?? 0;
    final product = item['product_name']?.toString() ?? 'Producto';
    final variant = item['variant_name']?.toString();
    final modifiers = (item['modifiers'] as List?) ?? [];
    final selectedLineTotal = available <= 0
        ? 0.0
        : _number(item['total']) * selected / available;

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFFFFEDD5),
                  child: Icon(
                    Icons.restaurant_menu_rounded,
                    color: Color(0xFFEA580C),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      if (variant != null && variant.isNotEmpty)
                        Text(
                          variant,
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                          ),
                        ),
                      Text(
                        'Orden #${item['order_id']} · Disponible: ${_quantityLabel(available)}',
                        style: const TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 12,
                        ),
                      ),
                      if (modifiers.isNotEmpty)
                        Text(
                          modifiers
                              .map((modifier) => modifier['modifier_name'])
                              .join(' · '),
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _money(selectedLineTotal),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                const Expanded(
                  child: Text('Cantidad para la cuenta individual'),
                ),
                IconButton(
                  onPressed: selected <= 0 || _saving
                      ? null
                      : () => _changeQuantity(item, -_stepFor(item)),
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                SizedBox(
                  width: 54,
                  child: Text(
                    _quantityLabel(selected),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: selected >= available || _saving
                      ? null
                      : () => _changeQuantity(item, _stepFor(item)),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Productos seleccionados: $_selectedLineCount'),
              ),
              Text(
                _money(_selectedTotal),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _saving || _selectedLineCount == 0
                  ? null
                  : _createSeparateAccount,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.receipt_long_rounded),
              label: Text(
                _saving ? 'Creando cuenta...' : 'Crear cuenta y cobrar',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF16A34A),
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
    );
  }

  Widget _buildPendingAccount() {
    final account = _pendingAccount!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 30,
                backgroundColor: Color(0xFFDCFCE7),
                child: Icon(
                  Icons.receipt_long_rounded,
                  color: Color(0xFF16A34A),
                  size: 30,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Hay una cuenta de productos pendiente',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text('Cuenta #${account['id']} · ${_money(account['total'])}'),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _saving ? null : () => _continuePendingPayment(),
                  icon: const Icon(Icons.payments_rounded),
                  label: const Text('Continuar con el cobro'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _continuePendingPayment() async {
    final accountId = int.parse(_pendingAccount!['id'].toString());
    setState(() => _saving = true);
    try {
      final account = await _apiService.getCheckoutAccount(
        accountId: accountId,
        tableId: widget.tableId,
      );
      if (mounted) await _continuePayment(account);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
