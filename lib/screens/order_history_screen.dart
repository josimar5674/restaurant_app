import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';

class OrderHistoryScreen extends StatefulWidget {
  final int tableId;
  final String tableName;

  const OrderHistoryScreen({
    super.key,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  final ApiService _apiService = ApiService();
  final PrinterService _printerService = PrinterService();

  bool _loading = true;
  String? _error;
  String? _businessDate;
  List<dynamic> _orders = [];
  List<Map<String, dynamic>> _invoices = [];
  int? _reopeningAccountId;

  bool get _canReopenAccount =>
      AuthSession.hasPermission('pos.checkout.reopen_account');

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        _apiService.getPaidOrderHistoryForTable(tableId: widget.tableId),
        _apiService.getInvoicesForTable(tableId: widget.tableId),
      ]);
      final result = results[0] as Map<String, dynamic>;
      final invoices = results[1] as List<Map<String, dynamic>>;

      if (!mounted) return;

      setState(() {
        _orders = result['orders'] is List ? result['orders'] : [];
        _invoices = invoices;
        _businessDate = result['business_date']?.toString();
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

  String _money(dynamic value) {
    final amount = double.tryParse(value?.toString() ?? '0') ?? 0;
    return 'L ${amount.toStringAsFixed(2)}';
  }

  String _formatDate(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'Fecha no disponible';

    final date = parsed.toLocal();
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day/$month/${date.year} · $hour:$minute';
  }

  String _quantity(dynamic value) {
    final quantity = double.tryParse(value?.toString() ?? '1') ?? 1;
    return quantity % 1 == 0
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(2);
  }

  String? _businessDateLabel() {
    final parts = _businessDate?.split('-');
    if (parts == null || parts.length != 3) return null;
    return '${parts[2]}/${parts[1]}/${parts[0]}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Historial · ${widget.tableName}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            onPressed: _loadHistory,
            tooltip: 'Actualizar historial',
            icon: const Icon(Icons.refresh_rounded),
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
              ElevatedButton.icon(
                onPressed: _loadHistory,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    if (_orders.isEmpty && _invoices.isEmpty) {
      return Column(
        children: [
          _buildBusinessDayBanner(),
          const Expanded(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 56,
                      color: Color(0xFF94A3B8),
                    ),
                    SizedBox(height: 14),
                    Text(
                      'No hay órdenes pagadas para este día operativo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        _buildBusinessDayBanner(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadHistory,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (_invoices.isNotEmpty) ...[
                  const Text(
                    'Facturas del día',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ..._invoices.map(_buildInvoiceCard),
                  const SizedBox(height: 18),
                ],
                if (_orders.isNotEmpty) ...[
                  const Text(
                    'Órdenes',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  ..._orders.map(_buildOrderCard),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInvoiceCard(Map<String, dynamic> invoice) {
    final payload = invoice['payload'] is Map
        ? Map<String, dynamic>.from(invoice['payload'] as Map)
        : <String, dynamic>{};
    final client = payload['client'] is Map
        ? Map<String, dynamic>.from(payload['client'] as Map)
        : <String, dynamic>{};
    final invoiceAccountId = int.tryParse(
      invoice['checkout_account_id']?.toString() ?? '',
    );
    final reopening =
        invoiceAccountId != null && _reopeningAccountId == invoiceAccountId;
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0xFFFFEDD5),
              child: Icon(Icons.receipt_rounded, color: Color(0xFFF97316)),
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    'Factura ${invoice['invoice_number'] ?? payload['invoice_number']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                if (invoice['modified_at'] != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.edit_note_rounded,
                      size: 19,
                      color: Color(0xFFD97706),
                    ),
                  ),
              ],
            ),
            subtitle: Text(
              '${client['name'] ?? 'Consumidor final'} · ${_formatDate(invoice['issued_at'])}'
              '${invoice['modified_at'] != null ? ' · Modificada en el sistema' : ''}',
            ),
            trailing: Text(
              _money(payload['payable_total'] ?? payload['total']),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              runSpacing: 0,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    final message = await _printerService.promptAndPrintInvoice(
                      context: context,
                      invoice: payload,
                      copy: true,
                    );
                    if (!mounted || message == null) return;
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(message)));
                  },
                  icon: const Icon(Icons.print_outlined, size: 16),
                  label: const Text('Reimprimir'),
                ),
                if (_canReopenAccount)
                  TextButton.icon(
                    onPressed: reopening ? null : () => _reopenInvoice(invoice),
                    icon: reopening
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_open_rounded, size: 18),
                    label: const Text('Reabrir cuenta'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _reopenInvoice(Map<String, dynamic> invoice) async {
    final accountId = int.tryParse(invoice['checkout_account_id'].toString());
    if (accountId == null) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          title: const Text('Reabrir cuenta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Factura ${invoice['invoice_number']} · Mesa ${widget.tableName}',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonController,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => updateDialog(() {}),
                decoration: const InputDecoration(
                  labelText: 'Motivo de reapertura',
                  hintText: 'Ej. No se aplicó el descuento solicitado',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: reasonController.text.trim().length < 5
                  ? null
                  : () => Navigator.pop(
                      dialogContext,
                      reasonController.text.trim(),
                    ),
              child: const Text('Reabrir'),
            ),
          ],
        ),
      ),
    );
    reasonController.dispose();
    if (reason == null || !mounted) return;

    setState(() => _reopeningAccountId = accountId);
    try {
      await _apiService.reopenCheckoutAccount(
        accountId: accountId,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Cuenta reabierta. Los pagos anteriores quedaron en el historial.',
          ),
        ),
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _reopeningAccountId = null);
    }
  }

  Widget _buildBusinessDayBanner() {
    final date = _businessDateLabel();
    if (date == null) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule_rounded, color: Color(0xFFEA580C)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Día operativo: $date · desde las 3:00 a. m.',
              style: const TextStyle(
                color: Color(0xFF9A3412),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderCard(dynamic order) {
    final rawItems = order['items'];
    final items = rawItems is List ? rawItems : const <dynamic>[];
    final rawAccounts = order['checkout_accounts'] ?? order['checkoutAccounts'];
    final accounts = rawAccounts is List ? rawAccounts : const <dynamic>[];
    final paidAt = accounts.isNotEmpty ? accounts.first['paid_at'] : null;
    final date = paidAt ?? order['created_at'];

    return Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFDCFCE7),
          child: Icon(Icons.receipt_long_rounded, color: Color(0xFF16A34A)),
        ),
        title: Text(
          'Orden #${order['id']}',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text('Pagada · ${_formatDate(date)}'),
        ),
        trailing: Text(
          _money(order['total']),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: Color(0xFF0F172A),
          ),
        ),
        children: [
          const Divider(height: 8),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Esta orden no tiene productos registrados.'),
            )
          else
            ...items.map((item) {
              final product = item['product_name']?.toString() ?? 'Producto';
              final variant = item['variant_name']?.toString();
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (variant != null && variant.isNotEmpty)
                            Text(
                              variant,
                              style: const TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('× ${_quantity(item['quantity'])}'),
                    const SizedBox(width: 16),
                    Text(
                      _money(item['total']),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
