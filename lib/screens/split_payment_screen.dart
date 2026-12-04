import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';
import 'checkout_payment_screen.dart' show ApplyDiscountDialog;

class SplitPaymentScreen extends StatefulWidget {
  final int tableId;
  final String tableName;
  final int? clientId;
  final String clientName;

  const SplitPaymentScreen({
    super.key,
    required this.tableId,
    required this.tableName,
    this.clientId,
    this.clientName = 'Consumidor final',
  });

  @override
  State<SplitPaymentScreen> createState() => _SplitPaymentScreenState();
}

class _SplitPaymentScreenState extends State<SplitPaymentScreen> {
  final ApiService _apiService = ApiService();
  final PrinterService _printerService = PrinterService();
  final TextEditingController _payerController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();
  final TextEditingController _customTipController = TextEditingController();

  Map<String, dynamic>? _account;
  List<Map<String, dynamic>> _paymentMethods = [];
  List<Map<String, dynamic>> _payments = [];
  int? _selectedMethodId;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _tipType = 'none';
  double _suggestedTipPercent = 10;

  double get _subtotal =>
      double.tryParse(_account?['subtotal']?.toString() ?? '') ?? 0;
  double get _discount =>
      double.tryParse(_account?['discount']?.toString() ?? '') ?? 0;
  double get _tax => double.tryParse(_account?['tax']?.toString() ?? '') ?? 0;
  double get _tipBase =>
      (_subtotal - _discount).clamp(0.0, double.infinity).toDouble();
  bool get _taxExempt =>
      _account?['client'] is Map && _account!['client']['tax_exempt'] == true;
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

  double get _paid => _payments.fold<double>(
    0,
    (sum, payment) =>
        sum + (double.tryParse(payment['amount']?.toString() ?? '0') ?? 0),
  );

  double get _remaining =>
      (_total - _paid).clamp(0.0, double.infinity).toDouble();

  Map<String, dynamic>? get _selectedMethod {
    for (final method in _paymentMethods) {
      if (int.tryParse(method['id'].toString()) == _selectedMethodId) {
        return method;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadAccount();
  }

  @override
  void dispose() {
    _payerController.dispose();
    _amountController.dispose();
    _referenceController.dispose();
    _customTipController.dispose();
    super.dispose();
  }

  Future<void> _loadAccount() async {
    try {
      final methods = await _apiService.getActivePaymentMethods();
      final fiscalConfiguration = await _apiService.getFiscalConfiguration();
      if (methods.isEmpty) {
        throw Exception('No hay métodos de pago activos.');
      }

      var account = await _apiService.getOpenCheckoutAccount(
        tableId: widget.tableId,
      );

      if (account == null) {
        final created = await _apiService.createCheckoutAccount(
          tableId: widget.tableId,
          clientId: widget.clientId,
        );
        account = await _apiService.getCheckoutAccount(
          accountId: int.parse(created['id'].toString()),
          tableId: widget.tableId,
        );
      }

      await _apiService.setCheckoutAccountClient(
        accountId: int.parse(account['id'].toString()),
        clientId: widget.clientId,
      );
      account = await _apiService.getCheckoutAccount(
        accountId: int.parse(account['id'].toString()),
        tableId: widget.tableId,
      );

      if (!mounted) return;

      final existingPayments = account['payments'];
      setState(() {
        _account = account;
        _suggestedTipPercent =
            double.tryParse(
              fiscalConfiguration?['propina_sugerida']?.toString() ?? '',
            ) ??
            10;
        _tipType = account?['tip_type']?.toString() ?? 'none';
        if (_tipType == 'custom') {
          _customTipController.text = account?['tip_amount']?.toString() ?? '';
        }
        _paymentMethods = methods;
        _selectedMethodId = methods.isNotEmpty
            ? int.parse(methods.first['id'].toString())
            : null;
        _payments = existingPayments is List
            ? existingPayments
                  .map((payment) => Map<String, dynamic>.from(payment))
                  .toList()
            : [];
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

  Future<void> _manageDiscount({Map<String, dynamic>? application}) async {
    if (!AuthSession.hasPermission('pos.pre_account.discount') ||
        _saving ||
        _payments.isNotEmpty) {
      return;
    }
    try {
      final discounts = await _apiService.getActiveDiscounts();
      if (!mounted) return;
      final discountItems = <Map<String, dynamic>>[];
      for (final rawOrder in _account?['orders'] as List? ?? []) {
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
      final applications = (_account?['discounts'] as List? ?? [])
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
      final accountId = int.parse(_account!['id'].toString());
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
      setState(
        () => _account = Map<String, dynamic>.from(result['account'] as Map),
      );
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
        _payments.isNotEmpty) {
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
        accountId: int.parse(_account!['id'].toString()),
        applicationId: int.parse(application['id'].toString()),
      );
      if (!mounted) return;
      setState(
        () => _account = Map<String, dynamic>.from(result['account'] as Map),
      );
      _showMessage('Descuento eliminado. Se actualizaron los totales.');
    } catch (error) {
      if (mounted)
        _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _registerContribution() async {
    final method = _selectedMethod;
    final amount = double.tryParse(_amountController.text.trim());

    if (method == null) {
      _showMessage('No hay métodos de pago disponibles.');
      return;
    }
    if (amount == null || !amount.isFinite || amount <= 0) {
      _showMessage('Introduce un importe válido.');
      return;
    }
    if (amount > _remaining + 0.001) {
      _showMessage('El aporte supera el saldo pendiente.');
      return;
    }

    final reference = _referenceController.text.trim();
    if (method['requires_reference'] == true && reference.isEmpty) {
      _showMessage('Este método requiere una referencia.');
      return;
    }

    setState(() => _saving = true);

    try {
      final payer = _payerController.text.trim();
      final result = await _apiService.registerPayments(
        accountId: int.parse(_account!['id'].toString()),
        payments: [
          {
            'payment_method_id': _selectedMethodId,
            'amount': double.parse(amount.toStringAsFixed(2)),
            'reference': reference.isEmpty ? null : reference,
            'notes': payer.isEmpty ? null : 'Aporte de $payer',
          },
        ],
        tipType: _tipType,
        customTip: _tipType == 'custom' ? _tipAmount : null,
      );

      if (!mounted) return;

      final updatedPayments = result['payments'];
      setState(() {
        if (updatedPayments is List) {
          _payments = updatedPayments
              .map((payment) => Map<String, dynamic>.from(payment))
              .toList();
        }
        _payerController.clear();
        _amountController.clear();
        _referenceController.clear();
      });

      if (result['status'] == 'paid') {
        String? printMessage;
        final invoice = result['invoice'];
        if (invoice is Map) {
          printMessage = await _printerService.promptAndPrintInvoice(
            context: context,
            invoice: Map<String, dynamic>.from(invoice),
          );
        }
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Cuenta completada'),
            content: Text(
              'Se registraron todos los aportes. Total pagado: ${_money(result['paid'])}.${printMessage == null ? '' : '\n\n$printMessage'}',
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
          ),
        );
      } else {
        _showMessage(
          'Aporte registrado. Saldo pendiente: ${_money(result['remaining'])}.',
        );
      }
    } catch (e) {
      if (mounted) _showMessage(e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _money(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return 'L ${amount.toStringAsFixed(2)}';
  }

  String _methodName(dynamic code) {
    for (final method in _paymentMethods) {
      if (method['code']?.toString() == code?.toString()) {
        return method['name'].toString();
      }
    }
    return code?.toString() ?? 'Pago';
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
        title: Text('Dividir cuenta · ${widget.tableName}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _buildError()
          : _buildContent(),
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
                _loadAccount();
              },
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildSummary(),
        const SizedBox(height: 14),
        _buildDiscountSection(),
        const SizedBox(height: 14),
        _buildTipSelector(),
        const SizedBox(height: 18),
        _buildContributionForm(),
        const SizedBox(height: 24),
        Text(
          'Aportes registrados (${_payments.length})',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        if (_payments.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'Todavía no se han registrado aportes.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFF64748B)),
            ),
          )
        else
          ..._payments.reversed.map(_buildContributionCard),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildSummary() {
    final progress = _total <= 0
        ? 0.0
        : (_paid / _total).clamp(0.0, 1.0).toDouble();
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
            style: const TextStyle(color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 4),
          Text(
            'Cliente: ${_account?['client']?['name'] ?? widget.clientName}',
            style: const TextStyle(color: Color(0xFF475569), fontSize: 13),
          ),
          const SizedBox(height: 14),
          _summaryRow('Subtotal', _money(_subtotal)),
          if (_discount > 0)
            _summaryRow('Descuentos', '- ${_money(_discount)}'),
          _summaryRow('Total de la cuenta', _money(_total)),
          const SizedBox(height: 8),
          _summaryRow('Aportes recibidos', _money(_paid)),
          const Divider(height: 24),
          _summaryRow('Saldo pendiente', _money(_remaining), highlight: true),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: const Color(0xFFE2E8F0),
              color: const Color(0xFF16A34A),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Cada persona puede aportar el importe que desee. La cuenta se cierra al completar el saldo.',
            style: TextStyle(color: Color(0xFF64748B), height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscountSection() {
    final applications = (_account?['discounts'] as List? ?? [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    return Container(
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
              const Expanded(
                child: Text(
                  'Descuentos',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              if (AuthSession.hasPermission('pos.pre_account.discount'))
                TextButton.icon(
                  onPressed: _saving || _payments.isNotEmpty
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
              (row) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.local_offer_outlined,
                  color: Color(0xFFEA580C),
                ),
                title: Text(row['name']?.toString() ?? 'Descuento'),
                subtitle: Text('Base elegible ${_money(row['eligible_base'])}'),
                onTap:
                    AuthSession.hasPermission('pos.pre_account.discount') &&
                        _payments.isEmpty
                    ? () => _manageDiscount(application: row)
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '-${_money(row['amount'])}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF15803D),
                      ),
                    ),
                    if (AuthSession.hasPermission('pos.pre_account.discount') &&
                        _payments.isEmpty)
                      IconButton(
                        tooltip: 'Modificar descuento',
                        onPressed: _saving
                            ? null
                            : () => _manageDiscount(application: row),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    if (AuthSession.hasPermission('pos.pre_account.discount') &&
                        _payments.isEmpty)
                      IconButton(
                        tooltip: 'Eliminar descuento',
                        onPressed: _saving ? null : () => _removeDiscount(row),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                  ],
                ),
              ),
            ),
          if (_payments.isNotEmpty)
            const Text(
              'Los descuentos quedan bloqueados después del primer aporte.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
        ],
      ),
    );
  }

  Widget _buildContributionForm() {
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
            'Registrar aporte',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _payerController,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nombre de la persona (opcional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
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
                : (value) => setState(() {
                    _selectedMethodId = value;
                    _referenceController.clear();
                  }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Importe de este aporte',
              prefixText: 'L ',
              helperText: 'Máximo disponible: ${_money(_remaining)}',
              border: const OutlineInputBorder(),
            ),
          ),
          if (requiresReference) ...[
            const SizedBox(height: 12),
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
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _saving || _remaining <= 0
                  ? null
                  : _registerContribution,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.add_card_rounded),
              label: Text(_saving ? 'Registrando...' : 'Registrar aporte'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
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

  Widget _buildTipSelector() {
    final locked = _payments.isNotEmpty;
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
            'Propina para esta cuenta',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'none',
            groupValue: _tipType,
            onChanged: locked ? null : (v) => setState(() => _tipType = v!),
            title: const Text('Sin propina'),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'suggested',
            groupValue: _tipType,
            onChanged: locked ? null : (v) => setState(() => _tipType = v!),
            title: Text(
              'Sugerida (${_suggestedTipPercent.toStringAsFixed(0)}% · ${_money(_tipBase * _suggestedTipPercent / 100)})',
            ),
          ),
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: 'custom',
            groupValue: _tipType,
            onChanged: locked ? null : (v) => setState(() => _tipType = v!),
            title: const Text('Monto personalizado'),
          ),
          if (_tipType == 'custom')
            TextField(
              controller: _customTipController,
              enabled: !locked,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Monto',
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

  Widget _buildContributionCard(Map<String, dynamic> payment) {
    final note = payment['notes']?.toString();
    final paidAt = payment['paid_at']?.toString();
    final date = paidAt == null ? null : DateTime.tryParse(paidAt)?.toLocal();
    final timeLabel = date == null
        ? null
        : '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFDBEAFE),
          child: Icon(Icons.person_rounded, color: Color(0xFF2563EB)),
        ),
        title: Text(
          note?.isNotEmpty == true ? note! : _methodName(payment['method']),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          timeLabel == null
              ? _methodName(payment['method'])
              : '${_methodName(payment['method'])} · $timeLabel',
        ),
        trailing: Text(
          _money(payment['amount']),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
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
                ? const Color(0xFFEA580C)
                : const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
