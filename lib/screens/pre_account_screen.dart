import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';
import 'checkout_payment_screen.dart' show ApplyDiscountDialog;

class PreAccountScreen extends StatefulWidget {
  final Map<String, dynamic> checkout;
  final Map<String, dynamic> business;
  final String tableName;
  final int tableId;
  final Map<String, dynamic>? account;

  const PreAccountScreen({
    super.key,
    required this.checkout,
    required this.business,
    required this.tableName,
    required this.tableId,
    this.account,
  });

  @override
  State<PreAccountScreen> createState() => _PreAccountScreenState();
}

class _PreAccountScreenState extends State<PreAccountScreen> {
  final PrinterService _printerService = PrinterService();
  final ApiService _apiService = ApiService();
  bool _printing = false;
  bool _applyingDiscount = false;
  late Map<String, dynamic> _checkout;
  List<Map<String, dynamic>> _appliedDiscounts = [];
  int? _accountId;

  bool get _canApplyDiscount =>
      AuthSession.hasPermission('pos.pre_account.discount');

  @override
  void initState() {
    super.initState();
    _checkout = Map<String, dynamic>.from(widget.checkout);
    _accountId = int.tryParse(widget.account?['id']?.toString() ?? '');
    _readAppliedDiscounts(widget.account);
  }

  void _readAppliedDiscounts(dynamic account) {
    _appliedDiscounts = account is Map
        ? (account['discounts'] as List? ?? [])
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
        : [];
  }

  Map<String, dynamic> get _business => widget.business;

  double _number(dynamic value) =>
      double.tryParse(value?.toString() ?? '0') ?? 0;

  String _money(dynamic value) => 'L ${_number(value).toStringAsFixed(2)}';

  double get _tipPercent => _number(_business['propina_sugerida'] ?? 10);

  double get _suggestedTip =>
      (_number(_checkout['subtotal']) - _number(_checkout['discount']))
          .clamp(0.0, double.infinity)
          .toDouble() *
      _tipPercent /
      100;

  double get _totalWithSuggestedTip =>
      _number(_checkout['total']) + _suggestedTip;

  Future<void> _applyDiscount() async {
    if (!_canApplyDiscount || _applyingDiscount) return;
    try {
      Map<String, dynamic>? editingApplication;
      if (_appliedDiscounts.isNotEmpty) {
        final choice = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Descuentos aplicados'),
            content: SizedBox(
              width: 420,
              child: ListView(
                shrinkWrap: true,
                children: [
                  ..._appliedDiscounts.map(
                    (application) => ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: Text(
                        application['name']?.toString() ?? 'Descuento',
                      ),
                      subtitle: Text('- ${_money(application['amount'])}'),
                      onTap: () => Navigator.pop(
                        dialogContext,
                        application['id'].toString(),
                      ),
                      trailing: IconButton(
                        tooltip: 'Eliminar descuento',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => Navigator.pop(
                          dialogContext,
                          'remove:${application['id']}',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, 'new'),
                child: const Text('Agregar otro descuento'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        if (choice.startsWith('remove:')) {
          final accountId = _accountId;
          if (accountId == null) {
            throw Exception(
              'No se encontró la cuenta para quitar el descuento.',
            );
          }
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Eliminar descuento'),
              content: const Text(
                '¿Quieres quitar este descuento de la cuenta?',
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
          setState(() => _applyingDiscount = true);
          await _apiService.removeCheckoutDiscount(
            accountId: accountId,
            applicationId: int.parse(choice.substring('remove:'.length)),
          );
          final refreshed = await _apiService.getPreAccount(
            tableId: widget.tableId,
          );
          if (!mounted) return;
          setState(() {
            _checkout = Map<String, dynamic>.from(refreshed['checkout'] as Map);
            _readAppliedDiscounts(refreshed['account']);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Descuento eliminado. Totales actualizados.'),
            ),
          );
          return;
        }
        if (choice != 'new') {
          editingApplication = _appliedDiscounts
              .cast<Map<String, dynamic>?>()
              .firstWhere(
                (application) => application?['id'].toString() == choice,
                orElse: () => null,
              );
        }
      }

      final discounts = await _apiService.getActiveDiscounts();
      if (!mounted) return;
      final items = (_checkout['items'] as List? ?? [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      if (items.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No hay productos para aplicar el descuento.'),
          ),
        );
        return;
      }
      final selection = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => ApplyDiscountDialog(
          discounts: discounts,
          items: items,
          appliedDiscounts: _appliedDiscounts,
          editingApplication: editingApplication,
        ),
      );
      if (selection == null || !mounted) return;
      setState(() => _applyingDiscount = true);
      Map<String, dynamic> result;
      if (selection['replace_application_id'] != null) {
        final accountId = _accountId;
        if (accountId == null) {
          throw Exception(
            'No se encontró la cuenta para modificar el descuento.',
          );
        }
        await _apiService.replaceCheckoutDiscount(
          accountId: accountId,
          applicationId: int.parse(
            selection['replace_application_id'].toString(),
          ),
          discountId: selection['discount_id'] as int?,
          customName: selection['custom_name']?.toString(),
          customType: selection['custom_type']?.toString(),
          customValue: (selection['custom_value'] as num?)?.toDouble(),
          items: List<Map<String, dynamic>>.from(selection['items'] as List),
        );
        result = await _apiService.getPreAccount(tableId: widget.tableId);
      } else {
        result = await _apiService.applyPreAccountDiscount(
          tableId: widget.tableId,
          discountId: selection['discount_id'] as int?,
          customName: selection['custom_name']?.toString(),
          customType: selection['custom_type']?.toString(),
          customValue: (selection['custom_value'] as num?)?.toDouble(),
          items: List<Map<String, dynamic>>.from(selection['items'] as List),
        );
      }
      if (!mounted) return;
      setState(() {
        _checkout = Map<String, dynamic>.from(result['checkout'] as Map);
        _readAppliedDiscounts(result['account']);
        _accountId = int.tryParse(result['account']?['id']?.toString() ?? '');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            editingApplication == null
                ? 'Descuento aplicado a la precuenta.'
                : 'Descuento actualizado correctamente.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _applyingDiscount = false);
    }
  }

  String _dateTimeLabel() {
    final now = DateTime.now();
    final date =
        '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/${now.year}';
    final time =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';
    return '$date  $time';
  }

  String _imageUrl(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    final baseUrl = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
    return '$baseUrl${path.startsWith('/') ? path : '/$path'}';
  }

  Future<void> _printPreAccount() async {
    List<Map<String, dynamic>> printers;
    try {
      printers = await _printerService.loadPrinters();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo cargar la lista de impresoras: $error'),
        ),
      );
      return;
    }

    if (!mounted) return;
    if (printers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay impresoras activas configuradas en Laravel.'),
        ),
      );
      return;
    }

    final lastPrinterId = await _printerService.getLastPrinterId();
    if (!mounted) return;

    final selectedPrinter = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Imprimir precuenta'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: printers.map((printer) {
              final id = printer['id'].toString();
              final isLastUsed = id == lastPrinterId;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  isLastUsed ? Icons.print_rounded : Icons.print_outlined,
                  color: const Color(0xFFF97316),
                ),
                title: Text(printer['name']?.toString() ?? 'Impresora'),
                subtitle: Text(
                  '${printer['ip_address']}:${printer['port']} · '
                  '${printer['paper_width_mm']} mm'
                  '${isLastUsed ? ' · Última utilizada' : ''}',
                ),
                onTap: () => Navigator.pop(dialogContext, printer),
              );
            }).toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
        ],
      ),
    );

    if (selectedPrinter == null || !mounted) return;

    setState(() => _printing = true);
    try {
      await _printerService.printPreAccount(
        printer: selectedPrinter,
        checkout: _checkout,
        business: widget.business,
        tableName: widget.tableName,
        dateTime: _dateTimeLabel(),
      );
      await _printerService.setLastPrinterId(selectedPrinter['id'].toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Precuenta enviada a ${selectedPrinter['name']}.'),
          backgroundColor: const Color(0xFF15803D),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (_checkout['items'] as List?) ?? [];

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Vista previa de precuenta'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          if (_canApplyDiscount)
            TextButton.icon(
              onPressed: _applyingDiscount ? null : _applyDiscount,
              icon: _applyingDiscount
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.local_offer_outlined),
              label: Text(
                _appliedDiscounts.isEmpty
                    ? 'Aplicar descuentos'
                    : 'Modificar descuentos',
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                height: 50,
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _printing ? null : _printPreAccount,
                  icon: _printing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.print_rounded),
                  label: Text(_printing ? 'Enviando...' : 'Imprimir precuenta'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _businessHeader(),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(
                      border: Border.symmetric(
                        horizontal: BorderSide(color: Color(0xFFCBD5E1)),
                      ),
                    ),
                    child: const Column(
                      children: [
                        Text(
                          'PRECUENTA',
                          style: TextStyle(
                            fontSize: 18,
                            letterSpacing: 2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'DOCUMENTO INFORMATIVO - NO ES FACTURA',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _metadataRow('Mesa', widget.tableName),
                  _metadataRow('Fecha', _dateTimeLabel()),
                  if (_checkout['orders'] is List)
                    _metadataRow(
                      'Órdenes',
                      (_checkout['orders'] as List)
                          .map((order) => '#${order['id']}')
                          .join(', '),
                    ),
                  const SizedBox(height: 18),
                  const Divider(height: 1, color: Color(0xFFCBD5E1)),
                  ...items.map(_itemRow),
                  const SizedBox(height: 12),
                  const Divider(color: Color(0xFFCBD5E1)),
                  _totalRow('Subtotal', _money(_checkout['subtotal'])),
                  if (_number(_checkout['discount']) > 0)
                    _totalRow(
                      'Descuentos',
                      '- ${_money(_checkout['discount'])}',
                    ),
                  _totalRow('Impuestos', _money(_checkout['tax'])),
                  const SizedBox(height: 8),
                  _totalRow(
                    'TOTAL',
                    _money(_checkout['total']),
                    emphasized: true,
                  ),
                  const SizedBox(height: 18),
                  const Divider(color: Color(0xFFCBD5E1)),
                  const Text(
                    'PROPINA VOLUNTARIA',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _totalRow(
                    'Sugerida (${_tipPercent.toStringAsFixed(_tipPercent % 1 == 0 ? 0 : 2)}%)',
                    _money(_suggestedTip),
                  ),
                  _totalRow(
                    'Total con propina sugerida',
                    _money(_totalWithSuggestedTip),
                    emphasized: true,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Marque una opción:',
                    style: TextStyle(
                      color: Color(0xFF475569),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  _tipChoice('Acepto propina sugerida', _money(_suggestedTip)),
                  _tipChoice('Propina personalizada', 'L ____________'),
                  _tipChoice('No deseo dejar propina', ''),
                  _tipChoice('', ''),
                  const SizedBox(height: 55),
                  const Center(
                    child: SizedBox(
                      width: 250,
                      child: Column(
                        children: [
                          Divider(color: Color(0xFF475569)),
                          Text(
                            'FIRMA DEL CLIENTE',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Gracias por su visita',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Revise el consumo antes de solicitar su factura.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _businessHeader() {
    final business = _business;
    final logoPath = business['logo_url']?.toString();

    return Column(
      children: [
        if (logoPath != null && logoPath.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Image.network(
              _imageUrl(logoPath),
              height: 70,
              width: 145,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        Text(
          business['nombre_negocio']?.toString().trim().isNotEmpty == true
              ? business['nombre_negocio'].toString().toUpperCase()
              : 'Restaurante',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
        ),
        if (business['razon_social']?.toString().trim().isNotEmpty == true)
          Text(
            business['razon_social'].toString(),
            textAlign: TextAlign.center,
          ),
        if (business['rtn']?.toString().trim().isNotEmpty == true)
          Text('RTN: ${business['rtn']}'),
        if (business['direccion']?.toString().trim().isNotEmpty == true)
          Text(business['direccion'].toString(), textAlign: TextAlign.center),
        if (business['telefono']?.toString().trim().isNotEmpty == true)
          Text('Tel: ${business['telefono']}'),
        if (business['correo']?.toString().trim().isNotEmpty == true)
          Text(business['correo'].toString()),
      ],
    );
  }

  Widget _metadataRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _itemRow(dynamic item) {
    final modifiers = (item['modifiers'] as List?) ?? [];
    final quantity = _number(item['quantity']);
    final quantityLabel = quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(2);
    final title = [
      item['product_name']?.toString() ?? 'Producto',
      if (item['variant_name']?.toString().trim().isNotEmpty == true)
        item['variant_name'].toString(),
    ].join(' - ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                for (final modifier in modifiers)
                  Text(
                    '  + ${modifier['modifier_name'] ?? 'Modificador'}',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 11,
                    ),
                  ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$quantityLabel x',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      _money(item['total']),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(String label, String value, {bool emphasized = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: emphasized ? FontWeight.w900 : FontWeight.w500,
                fontSize: emphasized ? 18 : 12,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: emphasized ? FontWeight.w900 : FontWeight.w700,
              fontSize: emphasized ? 18 : 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tipChoice(String label, String amount) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('□ ', style: TextStyle(fontSize: 15)),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          if (amount.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                amount,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
