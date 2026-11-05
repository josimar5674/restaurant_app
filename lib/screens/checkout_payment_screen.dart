import 'package:flutter/material.dart';

import '../services/api_service.dart';

class CheckoutPaymentScreen extends StatefulWidget {
  final Map<String, dynamic> account;
  final String tableName;

  const CheckoutPaymentScreen({
    super.key,
    required this.account,
    required this.tableName,
  });

  @override
  State<CheckoutPaymentScreen> createState() => _CheckoutPaymentScreenState();
}

class _CheckoutPaymentScreenState extends State<CheckoutPaymentScreen> {
  final ApiService _apiService = ApiService();

  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();

  List<Map<String, dynamic>> _paymentMethods = [];
  final List<Map<String, dynamic>> _payments = [];

  int? _selectedMethodId;

  bool _loading = true;
  bool _saving = false;

  String? _error;

  double get _total {
    return double.tryParse(widget.account['total'].toString()) ?? 0;
  }

  double get _paid {
    return _payments.fold<double>(
      0,
      (sum, payment) => sum + (payment['amount'] as double),
    );
  }

  double get _remaining => (_total - _paid).clamp(0.0, double.infinity);

  bool get _canConfirm =>
      !_saving && _payments.isNotEmpty && (_total - _paid).abs() < 0.005;

  @override
  void initState() {
    super.initState();
    _loadPaymentMethods();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _loadPaymentMethods() async {
    try {
      final methods = await _apiService.getActivePaymentMethods();

      if (!mounted) return;

      setState(() {
        _paymentMethods = methods;
        _selectedMethodId = methods.isNotEmpty
            ? int.parse(methods.first['id'].toString())
            : null;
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

  Map<String, dynamic>? get _selectedMethod {
    for (final method in _paymentMethods) {
      if (int.parse(method['id'].toString()) == _selectedMethodId) {
        return method;
      }
    }

    return null;
  }

  void _addPayment() {
    final method = _selectedMethod;
    final amount = double.tryParse(_amountController.text.trim());

    if (method == null) {
      _showMessage('Selecciona un método de pago.');
      return;
    }

    if (amount == null || !amount.isFinite || amount <= 0) {
      _showMessage('Introduce un importe válido.');
      return;
    }

    if (amount > _remaining + 0.001) {
      _showMessage('El importe supera el saldo pendiente.');
      return;
    }

    final reference = _referenceController.text.trim();

    if (method['requires_reference'] == true && reference.isEmpty) {
      _showMessage('Este método requiere una referencia.');
      return;
    }

    setState(() {
      _payments.add({
        'payment_method_id': _selectedMethodId,
        'method_name': method['name'].toString(),
        'amount': double.parse(amount.toStringAsFixed(2)),
        'reference': reference.isEmpty ? null : reference,
      });

      _amountController.clear();
      _referenceController.clear();
    });
  }

  void _removePayment(int index) {
    setState(() {
      _payments.removeAt(index);
    });
  }

  Future<void> _confirmPayments() async {
    if (!_canConfirm) return;

    setState(() {
      _saving = true;
    });

    try {
      final result = await _apiService.registerPayments(
        accountId: int.parse(widget.account['id'].toString()),
        payments: _payments.map((payment) {
          return {
            'payment_method_id': payment['payment_method_id'],
            'amount': payment['amount'],
            'reference': payment['reference'],
          };
        }).toList(),
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Cobro registrado'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result['message']?.toString() ?? 'Operación completada.'),
                const SizedBox(height: 12),
                Text('Pagado: ${_money(result['paid'])}'),
                Text('Saldo pendiente: ${_money(result['remaining'])}'),
                Text('Estado: ${result['status']}'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  Navigator.pop(context, true);
                },
                child: const Text('Aceptar'),
              ),
            ],
          );
        },
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage(e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  String _money(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return 'L ${amount.toStringAsFixed(2)}';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Procesar cobro'),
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
          : _buildContent(),
    );
  }

  Widget _buildContent() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _buildAccountSummary(),
              const SizedBox(height: 20),
              _buildPaymentForm(),
              const SizedBox(height: 24),
              _buildPaymentList(),
            ],
          ),
        ),
        _buildFooter(),
      ],
    );
  }

  Widget _buildAccountSummary() {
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
          Text(
            widget.tableName,
            style: const TextStyle(color: Color(0xFF64748B), fontSize: 14),
          ),
          const SizedBox(height: 8),
          const Text(
            'Total de la cuenta',
            style: TextStyle(fontSize: 15, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 4),
          Text(
            _money(_total),
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          Text('Cuenta #${widget.account['id']}'),
        ],
      ),
    );
  }

  Widget _buildPaymentForm() {
    final method = _selectedMethod;
    final requiresReference = method?['requires_reference'] == true;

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
          const Text(
            'Agregar pago',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            value: _selectedMethodId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Método de pago',
              border: OutlineInputBorder(),
            ),
            items: _paymentMethods.map((method) {
              final id = int.parse(method['id'].toString());

              return DropdownMenuItem<int>(
                value: id,
                child: Text(method['name'].toString()),
              );
            }).toList(),
            onChanged: _saving
                ? null
                : (value) {
                    setState(() {
                      _selectedMethodId = value;
                      _referenceController.clear();
                    });
                  },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Importe',
              prefixText: 'L ',
              border: OutlineInputBorder(),
            ),
          ),
          if (requiresReference) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _referenceController,
              decoration: const InputDecoration(
                labelText: 'Referencia',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              onPressed: _saving || _remaining <= 0 ? null : _addPayment,
              icon: const Icon(Icons.add),
              label: const Text('Agregar pago'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentList() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pagos agregados (${_payments.length})',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        if (_payments.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'Todavía no has agregado pagos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          ),
        ..._payments.asMap().entries.map((entry) {
          final index = entry.key;
          final payment = entry.value;

          return Card(
            color: Colors.white,
            elevation: 0,
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFFFEDD5),
                child: Icon(Icons.payments_outlined, color: Color(0xFFF97316)),
              ),
              title: Text(
                payment['method_name'].toString(),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: payment['reference'] != null
                  ? Text('Referencia: ${payment['reference']}')
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _money(payment['amount']),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => _removePayment(index),
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Eliminar pago',
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          _summaryRow('Total de la cuenta', _money(_total)),
          const SizedBox(height: 8),
          _summaryRow('Pagos agregados', _money(_paid)),
          const Divider(height: 24),
          _summaryRow('Saldo pendiente', _money(_remaining), highlight: true),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton.icon(
              onPressed: _canConfirm ? _confirmPayments : null,
              icon: _saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline),
              label: Text(_saving ? 'Procesando...' : 'Confirmar cobro'),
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
    );
  }

  Widget _summaryRow(String label, String value, {bool highlight = false}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: highlight
                  ? const Color(0xFF0F172A)
                  : const Color(0xFF64748B),
              fontWeight: highlight ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: highlight ? 20 : 15,
            fontWeight: FontWeight.w800,
            color: highlight
                ? const Color(0xFFF97316)
                : const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
