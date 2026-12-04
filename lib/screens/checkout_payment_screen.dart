import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';

class CheckoutPaymentScreen extends StatefulWidget {
  final Map<String, dynamic> account;
  final String tableName;
  final String clientName;

  const CheckoutPaymentScreen({
    super.key,
    required this.account,
    required this.tableName,
    this.clientName = 'Consumidor final',
  });

  @override
  State<CheckoutPaymentScreen> createState() => _CheckoutPaymentScreenState();
}

class _CheckoutPaymentScreenState extends State<CheckoutPaymentScreen> {
  final ApiService _apiService = ApiService();
  final PrinterService _printerService = PrinterService();

  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();

  List<Map<String, dynamic>> _paymentMethods = [];
  final List<Map<String, dynamic>> _payments = [];
  late Map<String, dynamic> _account;

  int? _selectedMethodId;
  String _tipType = 'none';
  double _suggestedTipPercent = 10;
  final TextEditingController _customTipController = TextEditingController();

  bool _loading = true;
  bool _saving = false;

  String? _error;

  double get _subtotal =>
      double.tryParse(_account['subtotal']?.toString() ?? '') ?? 0;
  double get _discount =>
      double.tryParse(_account['discount']?.toString() ?? '') ?? 0;
  double get _tax => double.tryParse(_account['tax']?.toString() ?? '') ?? 0;
  double get _tipBase =>
      (_subtotal - _discount).clamp(0.0, double.infinity).toDouble();
  bool get _taxExempt =>
      _account['client'] is Map &&
      (_account['client']['tax_exempt'] == true ||
          _account['client']['tax_exempt'] == 1);
  double get _tipAmount => switch (_tipType) {
    'suggested' => double.parse(
      (_tipBase * _suggestedTipPercent / 100).toStringAsFixed(2),
    ),
    'custom' => double.tryParse(_customTipController.text.trim()) ?? 0,
    _ => 0,
  };
  double get _total => double.parse(
    (_subtotal - _discount + (_taxExempt ? 0 : _tax) + _tipAmount)
        .toStringAsFixed(2),
  );

  double get _paid {
    return _payments.fold<double>(
      0,
      (sum, payment) => sum + (payment['amount'] as double),
    );
  }

  double get _remaining => (_total - _paid).clamp(0.0, double.infinity);

  bool get _canConfirm =>
      AuthSession.hasPermission('pos.checkout.pay') &&
      !_saving &&
      _payments.isNotEmpty &&
      (_tipType != 'custom' || _tipAmount > 0) &&
      (_total - _paid).abs() < 0.005;

  @override
  void initState() {
    super.initState();
    _account = Map<String, dynamic>.from(widget.account);
    _loadPaymentMethods();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _referenceController.dispose();
    _customTipController.dispose();
    super.dispose();
  }

  Future<void> _loadPaymentMethods() async {
    try {
      final results = await Future.wait([
        _apiService.getActivePaymentMethods(),
        _apiService.getFiscalConfiguration(),
      ]);
      final methods = results[0] as List<Map<String, dynamic>>;
      final configuration = results[1] as Map<String, dynamic>?;

      if (!mounted) return;

      setState(() {
        _paymentMethods = methods;
        _suggestedTipPercent =
            double.tryParse(
              configuration?['propina_sugerida']?.toString() ?? '',
            ) ??
            10;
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

  bool get _hasRecordedPayments =>
      _payments.isNotEmpty || (_account['payments'] as List? ?? []).isNotEmpty;

  Future<void> _manageDiscount({Map<String, dynamic>? application}) async {
    if (!AuthSession.hasPermission('pos.pre_account.discount') ||
        _saving ||
        _hasRecordedPayments) {
      return;
    }
    try {
      final discounts = await _apiService.getActiveDiscounts();
      if (!mounted) return;
      final discountItems = <Map<String, dynamic>>[];
      for (final rawOrder in _account['orders'] as List? ?? []) {
        if (rawOrder is! Map) continue;
        final order = Map<String, dynamic>.from(rawOrder);
        for (final rawItem in order['items'] as List? ?? []) {
          if (rawItem is! Map) continue;
          discountItems.add({
            ...Map<String, dynamic>.from(rawItem),
            'order_id': order['id'],
          });
        }
      }
      if (discountItems.isEmpty) {
        _showMessage(
          'No se encontraron productos para modificar el descuento.',
        );
        return;
      }
      final applications = (_account['discounts'] as List? ?? [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      final selection = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => ApplyDiscountDialog(
          discounts: discounts,
          items: discountItems,
          appliedDiscounts: applications,
          editingApplication: application,
        ),
      );
      if (selection == null || !mounted) return;

      setState(() => _saving = true);
      final accountId = int.parse(_account['id'].toString());
      final discountId = selection['discount_id'] as int?;
      final customName = selection['custom_name']?.toString();
      final customType = selection['custom_type']?.toString();
      final customValue = (selection['custom_value'] as num?)?.toDouble();
      final selectedItems = List<Map<String, dynamic>>.from(
        selection['items'] as List,
      );
      final result = application == null
          ? await _apiService.applyCheckoutDiscount(
              accountId: accountId,
              discountId: discountId,
              customName: customName,
              customType: customType,
              customValue: customValue,
              items: selectedItems,
            )
          : await _apiService.replaceCheckoutDiscount(
              accountId: accountId,
              applicationId: int.parse(application['id'].toString()),
              discountId: discountId,
              customName: customName,
              customType: customType,
              customValue: customValue,
              items: selectedItems,
            );
      if (!mounted) return;
      setState(() {
        _account = Map<String, dynamic>.from(result['account'] as Map);
      });
      _showMessage(
        application == null
            ? 'Descuento agregado correctamente.'
            : 'Descuento actualizado correctamente.',
      );
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeDiscount(Map<String, dynamic> application) async {
    if (!AuthSession.hasPermission('pos.pre_account.discount') ||
        _saving ||
        _hasRecordedPayments) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar descuento'),
        content: Text(
          '¿Quieres quitar “${application['name'] ?? 'este descuento'}” de la cuenta?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final result = await _apiService.removeCheckoutDiscount(
        accountId: int.parse(_account['id'].toString()),
        applicationId: int.parse(application['id'].toString()),
      );
      if (!mounted) return;
      setState(() {
        _account = Map<String, dynamic>.from(result['account'] as Map);
      });
      _showMessage('Descuento eliminado. Se actualizaron los totales.');
    } catch (error) {
      if (mounted) {
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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
    if (!AuthSession.hasPermission('pos.checkout.pay')) {
      _showMessage('Tu rol no tiene permiso para cobrar esta cuenta.');
      return;
    }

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
        accountId: int.parse(_account['id'].toString()),
        payments: _payments.map((payment) {
          return {
            'payment_method_id': payment['payment_method_id'],
            'amount': payment['amount'],
            'reference': payment['reference'],
          };
        }).toList(),
        tipType: _tipType,
        customTip: _tipType == 'custom' ? _tipAmount : null,
      );

      if (!mounted) return;

      String? printMessage;
      final invoice = result['invoice'];
      if (result['status'] == 'paid' && invoice is Map) {
        printMessage = await _printerService.promptAndPrintInvoice(
          context: context,
          invoice: Map<String, dynamic>.from(invoice),
        );
      }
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
                if (printMessage != null) ...[
                  const SizedBox(height: 12),
                  Text(printMessage),
                ],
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
          : !AuthSession.hasPermission('pos.checkout.pay')
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Tu rol no tiene permiso para cobrar esta cuenta.',
                  textAlign: TextAlign.center,
                ),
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
              const SizedBox(height: 16),
              _buildDiscountSection(),
              const SizedBox(height: 16),
              _buildTipSelector(),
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
          const SizedBox(height: 4),
          Text(
            'Cliente: ${_account['client']?['name'] ?? widget.clientName}',
            style: const TextStyle(
              color: Color(0xFF334155),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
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
          Text('Cuenta #${_account['id']}'),
        ],
      ),
    );
  }

  Widget _buildDiscountSection() {
    final applications = (_account['discounts'] as List? ?? [])
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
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
              const Expanded(
                child: Text(
                  'Descuentos',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              if (AuthSession.hasPermission('pos.pre_account.discount'))
                TextButton.icon(
                  onPressed: _saving || _hasRecordedPayments
                      ? null
                      : () => _manageDiscount(),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Agregar'),
                ),
            ],
          ),
          if (applications.isEmpty)
            const Text(
              'Sin descuentos aplicados.',
              style: TextStyle(color: Color(0xFF64748B)),
            )
          else
            ...applications.map(
              (application) => ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(
                  Icons.local_offer_outlined,
                  color: Color(0xFFEA580C),
                ),
                title: Text(
                  application['name']?.toString() ?? 'Descuento',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  application['type'] == 'percentage'
                      ? '${application['value']}% sobre ${_money(application['eligible_base'])} elegibles'
                      : 'Monto aplicado sobre ${_money(application['eligible_base'])} elegibles',
                ),
                onTap:
                    AuthSession.hasPermission('pos.pre_account.discount') &&
                        !_hasRecordedPayments
                    ? () => _manageDiscount(application: application)
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '-${_money(application['amount'])}',
                      style: const TextStyle(
                        color: Color(0xFF15803D),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (AuthSession.hasPermission('pos.pre_account.discount') &&
                        !_hasRecordedPayments)
                      IconButton(
                        tooltip: 'Modificar descuento',
                        onPressed: _saving
                            ? null
                            : () => _manageDiscount(application: application),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    if (AuthSession.hasPermission('pos.pre_account.discount') &&
                        !_hasRecordedPayments)
                      IconButton(
                        tooltip: 'Eliminar descuento',
                        onPressed: _saving
                            ? null
                            : () => _removeDiscount(application),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                  ],
                ),
              ),
            ),
          if (_hasRecordedPayments)
            const Text(
              'Los descuentos quedan bloqueados después del primer pago.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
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

  Widget _buildTipSelector() {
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
          const Text(
            'Propina',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'none',
            groupValue: _tipType,
            onChanged: (v) => setState(() => _tipType = v!),
            title: const Text('Sin propina'),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'suggested',
            groupValue: _tipType,
            onChanged: (v) => setState(() => _tipType = v!),
            title: Text(
              'Aceptar sugerida (${_suggestedTipPercent.toStringAsFixed(0)}% · ${_money(_tipBase * _suggestedTipPercent / 100)})',
            ),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'custom',
            groupValue: _tipType,
            onChanged: (v) => setState(() => _tipType = v!),
            title: const Text('Propina personalizada'),
          ),
          if (_tipType == 'custom')
            TextField(
              controller: _customTipController,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Monto de propina',
                prefixText: 'L ',
                border: OutlineInputBorder(),
              ),
            ),
          if (_taxExempt)
            const Text(
              'Cliente exento: impuestos L 0.00',
              style: TextStyle(color: Color(0xFF15803D)),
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
          _summaryRow('Subtotal', _money(_subtotal)),
          if (_discount > 0)
            _summaryRow('Descuentos', '- ${_money(_discount)}'),
          _summaryRow('Impuestos', _money(_taxExempt ? 0 : _tax)),
          _summaryRow('Propina', _money(_tipAmount)),
          _summaryRow('Total a cobrar', _money(_total)),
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

class ApplyDiscountDialog extends StatefulWidget {
  final List<Map<String, dynamic>> discounts;
  final List<Map<String, dynamic>> items;
  final List<Map<String, dynamic>> appliedDiscounts;
  final Map<String, dynamic>? editingApplication;

  const ApplyDiscountDialog({
    super.key,
    required this.discounts,
    required this.items,
    required this.appliedDiscounts,
    this.editingApplication,
  });

  @override
  State<ApplyDiscountDialog> createState() => _ApplyDiscountDialogState();
}

class _ApplyDiscountDialogState extends State<ApplyDiscountDialog> {
  String? _selected = 'custom';
  String _customType = 'percentage';
  String _customName = 'Descuento personalizado';
  String _customValue = '';
  final Set<int> _selectedItems = {};
  final Map<int, String> _totalPortions = {};
  final Map<int, String> _eligiblePortions = {};

  @override
  void initState() {
    super.initState();
    final application = widget.editingApplication;
    if (application == null) return;

    final discountId = application['discount_id']?.toString();
    final isActiveDiscount =
        discountId != null &&
        widget.discounts.any(
          (discount) => discount['id'].toString() == discountId,
        );
    _selected = isActiveDiscount ? discountId : 'custom';
    if (!isActiveDiscount) {
      _customName =
          application['name']?.toString() ?? 'Descuento personalizado';
      _customType = application['type']?.toString() == 'fixed'
          ? 'fixed'
          : 'percentage';
      _customValue = application['value']?.toString() ?? '';
    }

    for (final rawAllocation in application['items'] as List? ?? []) {
      if (rawAllocation is! Map) continue;
      final id = int.tryParse(rawAllocation['order_item_id'].toString());
      if (id == null) continue;
      Map<String, dynamic>? item;
      for (final candidate in widget.items) {
        if (int.tryParse(candidate['id'].toString()) == id) {
          item = candidate;
          break;
        }
      }
      if (item == null) continue;
      final totalBase = (_number(item['subtotal']) - _number(item['discount']))
          .clamp(0.0, double.infinity)
          .toDouble();
      final ratio = totalBase <= 0
          ? 0.0
          : (_number(rawAllocation['eligible_base']) / totalBase)
                .clamp(0.0, 1.0)
                .toDouble();
      final portions = _number(item['quantity']);
      _selectedItems.add(id);
      _totalPortions[id] = portions.toString();
      _eligiblePortions[id] = (portions * ratio).toString();
    }
  }

  double _number(dynamic value) =>
      double.tryParse(value?.toString() ?? '') ?? 0;

  double _remainingBase(Map<String, dynamic> item) {
    final id = item['id']?.toString();
    final lineDiscount = _number(item['discount']);
    var allocated = 0.0;
    for (final application in widget.appliedDiscounts) {
      if (application['id'].toString() ==
          widget.editingApplication?['id'].toString()) {
        continue;
      }
      for (final allocation in application['items'] as List? ?? []) {
        if (allocation is Map &&
            allocation['order_item_id']?.toString() == id) {
          allocated += _number(allocation['eligible_base']);
        }
      }
    }
    return (_number(item['subtotal']) - lineDiscount - allocated)
        .clamp(0.0, double.infinity)
        .toDouble();
  }

  double _appliedDiscountAmount(Map<String, dynamic> item) {
    final id = item['id']?.toString();
    var amount = 0.0;
    for (final application in widget.appliedDiscounts) {
      if (application['id'].toString() ==
          widget.editingApplication?['id'].toString()) {
        continue;
      }
      for (final allocation in application['items'] as List? ?? []) {
        if (allocation is Map &&
            allocation['order_item_id']?.toString() == id) {
          amount += _number(allocation['discount_amount']);
        }
      }
    }
    return amount;
  }

  double _eligibleBase(Map<String, dynamic> item) {
    final id = int.tryParse(item['id'].toString()) ?? 0;
    final total = double.tryParse(_totalPortions[id] ?? '1') ?? 1;
    final eligible = double.tryParse(_eligiblePortions[id] ?? '1') ?? 1;
    if (total <= 0 || eligible <= 0) return 0;
    return _remainingBase(item) * eligible / total;
  }

  void _submit() {
    if (_selectedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecciona al menos un producto.')),
      );
      return;
    }
    Map<String, dynamic>? selected;
    for (final row in widget.discounts) {
      if (row['id'].toString() == _selected) selected = row;
    }
    final customValue = double.tryParse(_customValue.replaceAll(',', '.'));
    if (selected == null &&
        (customValue == null ||
            customValue <= 0 ||
            (_customType == 'percentage' && customValue > 100))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Introduce un descuento válido.')),
      );
      return;
    }
    final rows = <Map<String, dynamic>>[];
    for (final item in widget.items.where(
      (item) => _selectedItems.contains(int.parse(item['id'].toString())),
    )) {
      final id = int.parse(item['id'].toString());
      final total = double.tryParse(_totalPortions[id] ?? '1') ?? 1;
      final eligible = double.tryParse(_eligiblePortions[id] ?? '1') ?? 1;
      if (total <= 0 || eligible <= 0 || eligible > total) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Las porciones elegibles deben ser mayores que cero y no superar el total.',
            ),
          ),
        );
        return;
      }
      rows.add({
        'order_item_id': id,
        'total_portions': total,
        'eligible_portions': eligible,
      });
    }
    if (selected != null) {
      Navigator.pop(context, {
        'discount_id': int.parse(selected['id'].toString()),
        if (widget.editingApplication != null)
          'replace_application_id': widget.editingApplication!['id'],
        'items': rows,
      });
    } else {
      Navigator.pop(context, {
        'custom_name': _customName.trim().isEmpty
            ? 'Descuento personalizado'
            : _customName.trim(),
        'custom_type': _customType,
        'custom_value': customValue,
        if (widget.editingApplication != null)
          'replace_application_id': widget.editingApplication!['id'],
        'items': rows,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices = [
      ...widget.discounts.map(
        (row) => DropdownMenuItem(
          value: row['id'].toString(),
          child: Text(
            '${row['name']} · ${row['type'] == 'percentage' ? '${row['value']}%' : 'L ${row['value']}'}',
          ),
        ),
      ),
      const DropdownMenuItem(
        value: 'custom',
        child: Text('Descuento personalizado'),
      ),
    ];
    if (_selected != 'custom' &&
        !widget.discounts.any((row) => row['id'].toString() == _selected)) {
      _selected = 'custom';
    }
    return AlertDialog(
      title: Text(
        widget.editingApplication == null
            ? 'Aplicar descuento'
            : 'Modificar descuento',
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                value: _selected,
                decoration: const InputDecoration(labelText: 'Descuento'),
                items: choices,
                onChanged: (value) => setState(() => _selected = value),
              ),
              if (_selected == 'custom') ...[
                const SizedBox(height: 10),
                TextFormField(
                  initialValue: _customName,
                  decoration: const InputDecoration(labelText: 'Motivo'),
                  onChanged: (value) => _customName = value,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _customType,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                        items: const [
                          DropdownMenuItem(
                            value: 'percentage',
                            child: Text('Porcentaje'),
                          ),
                          DropdownMenuItem(
                            value: 'fixed',
                            child: Text('Monto fijo'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _customType = value ?? 'percentage'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        key: ValueKey(_customType),
                        initialValue: _customValue,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Valor',
                          prefixText: _customType == 'fixed' ? 'L ' : null,
                          suffixText: _customType == 'percentage' ? '%' : null,
                        ),
                        onChanged: (value) => _customValue = value,
                      ),
                    ),
                  ],
                ),
              ],
              const Padding(
                padding: EdgeInsets.only(top: 16, bottom: 8),
                child: Text(
                  'Productos y porciones elegibles',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const Text(
                'Para una parrillada compartida, indica por ejemplo 1 porción elegible de 10.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 8),
              ...widget.items.map((item) {
                final id = int.parse(item['id'].toString());
                final selected = _selectedItems.contains(id);
                final remaining = _remainingBase(item);
                final appliedAmount = _appliedDiscountAmount(item);
                final alreadyDiscounted = remaining <= 0.005;
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: selected,
                          onChanged: alreadyDiscounted
                              ? null
                              : (value) => setState(
                                  () => value == true
                                      ? _selectedItems.add(id)
                                      : _selectedItems.remove(id),
                                ),
                          title: Text(
                            item['product_name']?.toString() ?? 'Producto',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            alreadyDiscounted
                                ? 'Descuento ya aplicado: L ${appliedAmount.toStringAsFixed(2)}'
                                : 'Base disponible: L ${remaining.toStringAsFixed(2)}',
                            style: TextStyle(
                              color: alreadyDiscounted
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF64748B),
                              fontWeight: alreadyDiscounted
                                  ? FontWeight.w700
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (selected)
                          Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      key: ValueKey('total-$id'),
                                      initialValue: _totalPortions[id] ?? '1',
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: const InputDecoration(
                                        labelText: 'Porciones totales',
                                      ),
                                      onChanged: (value) => setState(
                                        () => _totalPortions[id] = value,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextFormField(
                                      key: ValueKey('eligible-$id'),
                                      initialValue:
                                          _eligiblePortions[id] ?? '1',
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: const InputDecoration(
                                        labelText: 'Porciones con descuento',
                                      ),
                                      onChanged: (value) => setState(
                                        () => _eligiblePortions[id] = value,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    'Base elegible: L ${_eligibleBase(item).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF15803D),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(
            widget.editingApplication == null ? 'Aplicar' : 'Guardar cambios',
          ),
        ),
      ],
    );
  }
}
