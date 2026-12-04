import 'dart:convert';
import 'dart:io';

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;

import 'api_service.dart';

class PrinterService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _printersCacheKey = 'pos_printers_cache';
  static const String _lastPrinterKey = 'pos_last_printer_id';
  static List<Map<String, dynamic>> _cachedPrinters = [];

  final ApiService _apiService = ApiService();

  Future<String?> openCashDrawer({required BuildContext context}) async {
    try {
      final printers = await loadPrinters();
      if (!context.mounted) return null;
      final drawerPrinters = printers
          .where((printer) => printer['opens_cash_drawer'] == true)
          .toList();
      if (drawerPrinters.isEmpty) {
        return 'No hay una impresora marcada en Laravel como la que abre el cajón.';
      }

      Map<String, dynamic>? printer = drawerPrinters.first;
      if (drawerPrinters.length > 1) {
        printer = await showDialog<Map<String, dynamic>>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Seleccionar impresora del cajón'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: drawerPrinters
                  .map(
                    (item) => ListTile(
                      leading: const Icon(Icons.point_of_sale_rounded),
                      title: Text(item['name']?.toString() ?? 'Impresora'),
                      subtitle: Text('${item['ip_address']}:${item['port']}'),
                      onTap: () => Navigator.pop(dialogContext, item),
                    ),
                  )
                  .toList(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        );
      }
      if (!context.mounted) return null;
      if (printer == null) {
        return 'No se seleccionó una impresora para abrir el cajón.';
      }

      final width = _asInt(printer['paper_width_mm'], fallback: 80);
      final profile = await CapabilityProfile.load();
      final generator = Generator(
        width == 58 ? PaperSize.mm58 : PaperSize.mm80,
        profile,
      );
      final bytes = generator.drawer();
      final host = printer['ip_address']?.toString() ?? '';
      final port = _asInt(printer['port'], fallback: 9100);
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 5),
      );
      socket.add(bytes);
      await socket.flush().timeout(const Duration(seconds: 5));
      await socket.close().timeout(const Duration(seconds: 5));
      return null;
    } catch (error) {
      return 'No se pudo abrir el cajón. Verifica la conexión de la impresora y el cable del cajón. ($error)';
    }
  }

  Future<List<Map<String, dynamic>>> loadPrinters() async {
    if (_cachedPrinters.isEmpty) {
      final cached = await _storage.read(key: _printersCacheKey);
      if (cached != null) {
        try {
          _cachedPrinters = List<Map<String, dynamic>>.from(
            (jsonDecode(cached) as List).map(
              (printer) => Map<String, dynamic>.from(printer as Map),
            ),
          );
        } catch (_) {
          _cachedPrinters = [];
        }
      }
    }

    try {
      _cachedPrinters = await _apiService.getPrinters();
      await _storage.write(
        key: _printersCacheKey,
        value: jsonEncode(_cachedPrinters),
      );
    } catch (_) {
      if (_cachedPrinters.isEmpty) rethrow;
    }

    return List<Map<String, dynamic>>.from(_cachedPrinters);
  }

  Future<String?> getLastPrinterId() => _storage.read(key: _lastPrinterKey);

  Future<void> setLastPrinterId(String id) =>
      _storage.write(key: _lastPrinterKey, value: id);

  Future<void> printPreAccount({
    required Map<String, dynamic> printer,
    required Map<String, dynamic> checkout,
    required Map<String, dynamic> business,
    required String tableName,
    required String dateTime,
  }) async {
    final printerName = printer['name']?.toString() ?? 'Impresora';
    final host = printer['ip_address']?.toString() ?? '';
    final port = _asInt(printer['port'], fallback: 9100);
    final widthMm = _asInt(printer['paper_width_mm'], fallback: 80);
    final paperSize = widthMm == 58 ? PaperSize.mm58 : PaperSize.mm80;

    try {
      final profile = await CapabilityProfile.load();
      final generator = Generator(paperSize, profile);
      final bytes = <int>[];
      final lineWidth = widthMm == 58 ? 32 : 48;
      const spanishCodePage = 'CP1252';

      bytes.addAll(generator.setGlobalCodeTable(spanishCodePage));

      final logo = await _loadLogo(business['logo_url']?.toString(), widthMm);
      if (logo != null) {
        bytes.addAll(generator.image(logo, align: PosAlign.center));
        bytes.addAll(generator.feed(1));
      }

      final businessName = _nonEmpty(business['nombre_negocio'], 'Restaurante');
      bytes.addAll(
        generator.text(
          businessName.toUpperCase(),
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            height: PosTextSize.size2,
            width: PosTextSize.size2,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
          linesAfter: 1,
        ),
      );

      _addCenteredIfPresent(
        bytes,
        generator,
        business['razon_social'],
        lineWidth,
      );
      _addCenteredIfPresent(
        bytes,
        generator,
        business['rtn'] == null ? null : 'RTN: ${business['rtn']}',
        lineWidth,
      );
      _addCenteredIfPresent(bytes, generator, business['direccion'], lineWidth);
      _addCenteredIfPresent(
        bytes,
        generator,
        business['telefono'] == null ? null : 'Tel: ${business['telefono']}',
        lineWidth,
      );
      _addCenteredIfPresent(bytes, generator, business['correo'], lineWidth);

      bytes.addAll(generator.hr(ch: '-'));
      bytes.addAll(
        generator.text(
          'PRECUENTA',
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.text(
          'DOCUMENTO INFORMATIVO - NO ES FACTURA',
          styles: const PosStyles(
            align: PosAlign.center,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.hr(ch: '-'));
      bytes.addAll(_row(generator, 'Mesa', tableName));
      bytes.addAll(_row(generator, 'Fecha', dateTime));

      final orders = checkout['orders'];
      if (orders is List && orders.isNotEmpty) {
        final orderNumbers = orders
            .map((order) => '#${order['id']}')
            .join(', ');
        bytes.addAll(_row(generator, 'Órdenes', orderNumbers));
      }

      bytes.addAll(generator.hr(ch: '-'));
      for (final rawItem in (checkout['items'] as List? ?? [])) {
        final item = Map<String, dynamic>.from(rawItem as Map);
        final name = [
          _nonEmpty(item['product_name'], 'Producto'),
          if (_nonEmpty(item['variant_name'], '').isNotEmpty)
            _nonEmpty(item['variant_name'], ''),
        ].join(' - ');

        bytes.addAll(
          generator.text(
            name,
            styles: const PosStyles(bold: true, codeTable: spanishCodePage),
            maxCharsPerLine: lineWidth,
          ),
        );
        final quantity = _asDouble(item['quantity']);
        final quantityLabel = quantity % 1 == 0
            ? quantity.toStringAsFixed(0)
            : quantity.toStringAsFixed(2);
        bytes.addAll(
          _row(generator, '$quantityLabel x', _money(item['total'])),
        );

        for (final modifier in (item['modifiers'] as List? ?? [])) {
          bytes.addAll(
            generator.text(
              '  + ${modifier['modifier_name'] ?? 'Modificador'}',
              styles: const PosStyles(codeTable: spanishCodePage),
              maxCharsPerLine: lineWidth,
            ),
          );
        }
      }

      bytes.addAll(generator.hr(ch: '-'));
      bytes.addAll(_row(generator, 'Subtotal', _money(checkout['subtotal'])));
      if (_asDouble(checkout['discount']) > 0) {
        bytes.addAll(
          _row(generator, 'Descuentos', '- ${_money(checkout['discount'])}'),
        );
      }
      bytes.addAll(_row(generator, 'Impuestos', _money(checkout['tax'])));
      bytes.addAll(generator.hr(ch: '-'));
      bytes.addAll(
        _row(
          generator,
          'TOTAL',
          _money(checkout['total']),
          bold: true,
          size: PosTextSize.size2,
          fontType: PosFontType.fontB,
        ),
      );

      final subtotal = _asDouble(checkout['subtotal']);
      final discount = _asDouble(checkout['discount']);
      final tipPercent = _asDouble(business['propina_sugerida'], fallback: 10);
      final discountedSubtotal = (subtotal - discount).clamp(
        0,
        double.infinity,
      );
      final suggestedTip = discountedSubtotal * tipPercent / 100;
      bytes.addAll(generator.hr(ch: '-'));
      bytes.addAll(
        generator.text(
          'PROPINA VOLUNTARIA',
          styles: const PosStyles(
            bold: true,
            align: PosAlign.center,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(
        _row(
          generator,
          'Sugerida (${_percentLabel(tipPercent)}%)',
          _money(suggestedTip),
        ),
      );
      bytes.addAll(
        _row(
          generator,
          'Total con propina',
          _money(_asDouble(checkout['total']) + suggestedTip),
          bold: true,
          size: PosTextSize.size2,
          fontType: PosFontType.fontB,
        ),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.text(
          'Marque una opción:',
          styles: const PosStyles(
            bold: true,
            height: PosTextSize.size2,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.row([
          PosColumn(
            text: '[ ] Acepto propina sugerida',
            width: 7,
            styles: const PosStyles(
              height: PosTextSize.size2,
              codeTable: spanishCodePage,
            ),
          ),
          PosColumn(
            text: _money(suggestedTip),
            width: 4,
            styles: const PosStyles(
              align: PosAlign.right,
              height: PosTextSize.size2,
              codeTable: spanishCodePage,
            ),
          ),
          PosColumn(
            text: '',
            width: 1,
            styles: PosStyles(height: PosTextSize.size2),
          ),
        ], multiLine: true),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.row([
          PosColumn(
            text: '[ ] Propina personalizada',
            width: 7,
            styles: const PosStyles(
              height: PosTextSize.size2,
              codeTable: spanishCodePage,
            ),
          ),
          PosColumn(
            text: 'L ____________',
            width: 4,
            styles: PosStyles(
              align: PosAlign.right,
              height: PosTextSize.size2,
              codeTable: spanishCodePage,
            ),
          ),
          PosColumn(
            text: '',
            width: 1,
            styles: PosStyles(height: PosTextSize.size2),
          ),
        ], multiLine: true),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.text(
          '[ ] No deseo dejar propina',
          styles: const PosStyles(
            height: PosTextSize.size2,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(generator.feed(5));
      bytes.addAll(
        generator.text(
          '_' * lineWidth,
          styles: const PosStyles(codeTable: spanishCodePage),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(1));
      bytes.addAll(
        generator.text(
          'FIRMA DEL CLIENTE',
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(4));
      bytes.addAll(
        generator.text(
          'Gracias por su visita',
          styles: const PosStyles(
            align: PosAlign.center,
            bold: true,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(
        generator.text(
          'Revise el consumo antes de solicitar su factura.',
          styles: const PosStyles(
            align: PosAlign.center,
            codeTable: spanishCodePage,
          ),
          maxCharsPerLine: lineWidth,
        ),
      );
      bytes.addAll(generator.feed(3));
      bytes.addAll(generator.cut(mode: PosCutMode.partial));

      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 8),
      );
      socket.add(bytes);
      await socket.flush().timeout(const Duration(seconds: 8));
      await socket.close().timeout(const Duration(seconds: 8));
    } catch (error) {
      throw Exception(
        'No se pudo enviar la precuenta a $printerName ($host:$port). '
        'Verifica que la tablet esté en la red de la impresora y que la IP y el puerto sean correctos. ($error)',
      );
    }
  }

  Future<String?> promptAndPrintInvoice({
    required BuildContext context,
    required Map<String, dynamic> invoice,
    bool copy = false,
  }) async {
    List<Map<String, dynamic>> printers;
    try {
      printers = await loadPrinters();
    } catch (error) {
      return 'La factura quedó guardada, pero no se pudo cargar la lista de impresoras: $error';
    }
    if (!context.mounted) return null;
    if (printers.isEmpty) {
      return 'La factura quedó guardada, pero no hay impresoras activas. Puedes reimprimirla desde el historial.';
    }

    final lastPrinterId = await getLastPrinterId();
    if (!context.mounted) return null;
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(copy ? 'Reimprimir factura' : 'Imprimir factura'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: printers.map((printer) {
              final last = printer['id'].toString() == lastPrinterId;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  last ? Icons.print_rounded : Icons.print_outlined,
                  color: const Color(0xFFF97316),
                ),
                title: Text(printer['name']?.toString() ?? 'Impresora'),
                subtitle: Text(
                  '${printer['ip_address']}:${printer['port']} · ${printer['paper_width_mm']} mm'
                  '${last ? ' · Última utilizada' : ''}',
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
    if (selected == null || !context.mounted) return null;

    try {
      await printInvoice(printer: selected, invoice: invoice, copy: copy);
      await setLastPrinterId(selected['id'].toString());
      return null;
    } catch (error) {
      return 'La factura quedó guardada, pero no se pudo imprimir: $error';
    }
  }

  Future<void> printInvoice({
    required Map<String, dynamic> printer,
    required Map<String, dynamic> invoice,
    bool copy = false,
  }) async {
    final printerName = printer['name']?.toString() ?? 'Impresora';
    final host = printer['ip_address']?.toString() ?? '';
    final port = _asInt(printer['port'], fallback: 9100);
    final widthMm = _asInt(printer['paper_width_mm'], fallback: 80);
    final paperSize = widthMm == 58 ? PaperSize.mm58 : PaperSize.mm80;
    final lineWidth = widthMm == 58 ? 32 : 48;
    const codeTable = 'CP1252';
    final business = invoice['business'] is Map
        ? Map<String, dynamic>.from(invoice['business'] as Map)
        : <String, dynamic>{};
    final client = invoice['client'] is Map
        ? Map<String, dynamic>.from(invoice['client'] as Map)
        : <String, dynamic>{};
    final tipAmount = _asDouble(invoice['tip_amount']);
    final storedTotal = _asDouble(invoice['total']);
    // Older saved invoices stored the tip inside `total`; new invoices keep
    // the fiscal total and the amount charged in separate fields.
    final fiscalTotal = invoice.containsKey('payable_total')
        ? storedTotal
        : (storedTotal - tipAmount).clamp(0, double.infinity).toDouble();
    final payableTotal = invoice.containsKey('payable_total')
        ? _asDouble(invoice['payable_total'])
        : storedTotal;
    final profile = await CapabilityProfile.load();
    final generator = Generator(paperSize, profile);
    final bytes = <int>[];
    bytes.addAll(generator.setGlobalCodeTable(codeTable));

    final logo = await _loadLogo(business['logo_url']?.toString(), widthMm);
    if (logo != null) {
      bytes.addAll(generator.image(logo, align: PosAlign.center));
      bytes.addAll(generator.feed(1));
    }

    final businessName = _nonEmpty(business['nombre_negocio'], 'Restaurante');
    bytes.addAll(
      generator.text(
        businessName.toUpperCase(),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          width: PosTextSize.size2,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
        linesAfter: 1,
      ),
    );
    _addCenteredIfPresent(
      bytes,
      generator,
      business['razon_social'],
      lineWidth,
    );
    _addCenteredIfPresent(
      bytes,
      generator,
      business['rtn'] == null ? null : 'RTN: ${business['rtn']}',
      lineWidth,
    );
    _addCenteredIfPresent(bytes, generator, business['direccion'], lineWidth);
    _addCenteredIfPresent(
      bytes,
      generator,
      business['telefono'] == null ? null : 'Tel: ${business['telefono']}',
      lineWidth,
    );
    _addCenteredIfPresent(bytes, generator, business['correo'], lineWidth);

    bytes.addAll(generator.hr(ch: '-'));
    bytes.addAll(
      generator.text(
        'FACTURA DE VENTA',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(
      generator.text(
        invoice['invoice_number']?.toString() ?? '',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(
      generator.text(
        copy ? '(DUPLICADO)' : '(ORIGINAL)',
        styles: const PosStyles(align: PosAlign.center, codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(
      _row(generator, 'Identificador', '${invoice['identifier'] ?? ''}'),
    );
    final issuedAt = DateTime.tryParse(
      invoice['issued_at']?.toString() ?? '',
    )?.toLocal();
    bytes.addAll(
      _row(generator, 'Fecha', issuedAt == null ? '' : _receiptDate(issuedAt)),
    );
    bytes.addAll(
      _row(generator, 'Sala-Mesa', invoice['table_name']?.toString() ?? 'Mesa'),
    );
    bytes.addAll(
      _row(generator, 'Atendió', invoice['cashier']?.toString() ?? ''),
    );
    bytes.addAll(generator.hr(ch: '-'));

    bytes.addAll(
      generator.text(
        _nonEmpty(client['name'], 'Consumidor final').toUpperCase(),
        styles: const PosStyles(bold: true, codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );
    _addInvoiceField(bytes, generator, 'RTN CLIENTE', client['rtn'], lineWidth);
    _addInvoiceField(
      bytes,
      generator,
      'NO. C/C EXENTA',
      client['exempt_cc_number'],
      lineWidth,
    );
    _addInvoiceField(
      bytes,
      generator,
      'NO. C/R EXONERADO',
      client['exonerated_cr_number'],
      lineWidth,
    );
    _addInvoiceField(
      bytes,
      generator,
      'NO. REGISTRO SAG',
      client['sag_registration_number'],
      lineWidth,
    );
    bytes.addAll(generator.feed(1));

    bytes.addAll(
      generator.row([
        PosColumn(
          text: 'UDS',
          width: 2,
          styles: const PosStyles(bold: true, codeTable: codeTable),
        ),
        PosColumn(
          text: 'DESCRIPCIÓN',
          width: 6,
          styles: const PosStyles(bold: true, codeTable: codeTable),
        ),
        PosColumn(
          text: 'IMPORTE',
          width: 4,
          styles: const PosStyles(
            align: PosAlign.right,
            bold: true,
            codeTable: codeTable,
          ),
        ),
      ]),
    );
    bytes.addAll(generator.hr(ch: '-'));
    var articleCount = 0.0;
    for (final rawItem in (invoice['items'] as List? ?? [])) {
      final item = Map<String, dynamic>.from(rawItem as Map);
      final quantity = _asDouble(item['quantity']);
      articleCount += quantity;
      final name = [
        _nonEmpty(item['product_name'], 'Producto'),
        if (_nonEmpty(item['variant_name'], '').isNotEmpty)
          _nonEmpty(item['variant_name'], ''),
      ].join(' - ');
      bytes.addAll(
        generator.row([
          PosColumn(
            text: _quantityLabel(quantity),
            width: 2,
            styles: const PosStyles(codeTable: codeTable),
          ),
          PosColumn(
            text: name,
            width: 6,
            styles: const PosStyles(codeTable: codeTable),
          ),
          PosColumn(
            text: _money(item['total']),
            width: 4,
            styles: const PosStyles(
              align: PosAlign.right,
              codeTable: codeTable,
            ),
          ),
        ], multiLine: true),
      );
      for (final rawModifier in (item['modifiers'] as List? ?? [])) {
        final modifier = Map<String, dynamic>.from(rawModifier as Map);
        bytes.addAll(
          generator.text(
            '  ${modifier['name'] ?? ''}',
            styles: const PosStyles(codeTable: codeTable),
            maxCharsPerLine: lineWidth,
          ),
        );
      }
      final note = item['notes']?.toString().trim() ?? '';
      if (note.isNotEmpty) {
        bytes.addAll(
          generator.text(
            '  NOTA: $note',
            styles: const PosStyles(bold: true, codeTable: codeTable),
            maxCharsPerLine: lineWidth,
          ),
        );
      }
    }
    bytes.addAll(
      generator.text(
        '${_quantityLabel(articleCount)} Artículos',
        styles: const PosStyles(codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(generator.hr(ch: '-'));
    bytes.addAll(_row(generator, 'SUB-TOTAL', _money(invoice['subtotal'])));
    bytes.addAll(
      _row(generator, 'DESCUENTOS Y REBAJAS', _money(invoice['discount'])),
    );
    bytes.addAll(
      _row(generator, 'IMPORTE EXENTO', _money(invoice['exempt_amount'])),
    );
    bytes.addAll(
      _row(
        generator,
        'IMPORTE EXONERADO',
        _money(invoice['exonerated_amount']),
      ),
    );
    final imports = invoice['imports_by_rate'] is Map
        ? Map<String, dynamic>.from(invoice['imports_by_rate'] as Map)
        : <String, dynamic>{};
    final taxes = invoice['taxes_by_rate'] is Map
        ? Map<String, dynamic>.from(invoice['taxes_by_rate'] as Map)
        : <String, dynamic>{};
    for (final rate in ['15.00', '18.00']) {
      bytes.addAll(
        _row(generator, 'IMPORTE ${_rateLabel(rate)}%', _money(imports[rate])),
      );
    }
    bytes.addAll(
      _row(generator, 'TOTAL IMPORTES', _money(invoice['total_imports'])),
    );
    for (final rate in ['15.00', '18.00']) {
      bytes.addAll(
        _row(generator, 'IMPUESTO ${_rateLabel(rate)}%', _money(taxes[rate])),
      );
    }
    bytes.addAll(_row(generator, 'TOTAL IMPUESTOS', _money(invoice['tax'])));

    bytes.addAll(generator.hr(ch: '-'));

    bytes.addAll(
      _row(
        generator,
        'TOTAL',
        _money(fiscalTotal),
        bold: true,
        size: PosTextSize.size2,
        fontType: PosFontType.fontB,
      ),
    );
    bytes.addAll(generator.feed(1));
    bytes.addAll(
      generator.text(
        _amountInWords(payableTotal),
        styles: const PosStyles(bold: true, codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(generator.feed(1));
    for (final rawPayment in (invoice['payments'] as List? ?? [])) {
      final payment = Map<String, dynamic>.from(rawPayment as Map);
      bytes.addAll(
        _row(
          generator,
          payment['method']?.toString() ?? 'Pago',
          _money(payment['amount']),
        ),
      );
    }
    bytes.addAll(generator.hr(ch: '-'));
    _addInvoiceField(bytes, generator, 'C.A.I.', business['cai'], lineWidth);
    _addInvoiceField(
      bytes,
      generator,
      'RANGO AUTORIZADO',
      business['rango_autorizado'],
      lineWidth,
    );
    _addInvoiceField(
      bytes,
      generator,
      'FECHA LÍMITE DE EMISIÓN',
      business['fecha_limite'],
      lineWidth,
    );
    bytes.addAll(generator.feed(1));
    bytes.addAll(
      generator.text(
        'GRAVADO = G                         EXENTO = E',
        styles: const PosStyles(codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(
      generator.text(
        'Original: Cliente    Copia: Obligado Tributario Emisor',
        styles: const PosStyles(codeTable: codeTable),
        maxCharsPerLine: lineWidth,
      ),
    );

    if (tipAmount > 0) {
      bytes.addAll(generator.feed(2));
      bytes.addAll(
        _row(generator, 'Gratificación por servicio', _money(tipAmount)),
      );
      bytes.addAll(
        _row(
          generator,
          'Total + Gratificación',
          _money(payableTotal),
          bold: true,
        ),
      );
    }

    bytes.addAll(generator.feed(3));
    bytes.addAll(
      generator.text(
        'Gracias por su visita',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut(mode: PosCutMode.partial));

    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 8),
      );
      socket.add(bytes);
      await socket.flush().timeout(const Duration(seconds: 8));
      await socket.close().timeout(const Duration(seconds: 8));
    } catch (error) {
      throw Exception(
        'No se pudo imprimir en $printerName ($host:$port): $error',
      );
    }
  }

  Future<void> printKitchenOrder({
    required Map<String, dynamic> order,
    required Map<String, dynamic> printer,
    required List<Map<String, dynamic>> items,
  }) async {
    if (printer['active'] != true) {
      throw Exception(
        'La impresora ${printer['name'] ?? ''} está inactiva en Laravel.',
      );
    }
    if (items.isEmpty) {
      throw Exception('No hay productos pendientes para esta impresora.');
    }

    final profile = await CapabilityProfile.load();
    final tableData = order['table'];
    final table = tableData is Map ? Map<String, dynamic>.from(tableData) : {};
    final userData = order['user'];
    final user = userData is Map ? Map<String, dynamic>.from(userData) : {};
    final tableName = table['name']?.toString() ?? 'Mesa';
    final creatorName = [user['first_name'], user['last_name']]
        .where((part) => part != null && part.toString().trim().isNotEmpty)
        .join(' ');
    final waiterName =
        order['sent_by_name']?.toString().trim().isNotEmpty == true
        ? order['sent_by_name'].toString().trim()
        : creatorName;
    final orderNumber = order['id']?.toString() ?? '';
    final now = DateTime.now();
    final dateTime =
        '${now.day.toString().padLeft(2, '0')}/'
        '${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}';

    final printerName = printer['name']?.toString() ?? 'Impresora';
    final host = printer['ip_address']?.toString() ?? '';
    final port = _asInt(printer['port'], fallback: 9100);
    final widthMm = _asInt(printer['paper_width_mm'], fallback: 80);
    final paperSize = widthMm == 58 ? PaperSize.mm58 : PaperSize.mm80;
    final lineWidth = widthMm == 58 ? 32 : 48;
    const codeTable = 'CP1252';
    final generator = Generator(paperSize, profile);
    final bytes = <int>[];

    bytes.addAll(generator.setGlobalCodeTable(codeTable));
    bytes.addAll(
      generator.text(
        printerName.toUpperCase(),
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          height: PosTextSize.size2,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(
      generator.text(
        'COMANDA DE COCINA',
        styles: const PosStyles(
          align: PosAlign.center,
          bold: true,
          codeTable: codeTable,
        ),
        maxCharsPerLine: lineWidth,
      ),
    );
    bytes.addAll(generator.hr(ch: '-'));
    bytes.addAll(_row(generator, 'Mesa', tableName));
    bytes.addAll(_row(generator, 'Orden', '#$orderNumber'));
    if (waiterName.isNotEmpty) {
      bytes.addAll(_row(generator, 'Mesero', waiterName));
    }
    bytes.addAll(_row(generator, 'Fecha', dateTime));
    bytes.addAll(generator.hr(ch: '-'));

    for (final item in items) {
      final quantity = _asDouble(item['quantity']);
      final quantityLabel = quantity % 1 == 0
          ? quantity.toStringAsFixed(0)
          : quantity.toStringAsFixed(2);
      final name = [
        item['product_name']?.toString() ?? 'Producto',
        if (item['variant_name']?.toString().trim().isNotEmpty == true)
          item['variant_name'].toString(),
      ].join(' - ');

      bytes.addAll(
        generator.text(
          '$quantityLabel x  $name',
          styles: const PosStyles(bold: true, codeTable: codeTable),
          maxCharsPerLine: lineWidth,
        ),
      );

      for (final rawModifier in (item['modifiers'] as List? ?? [])) {
        final modifier = Map<String, dynamic>.from(rawModifier as Map);
        bytes.addAll(
          generator.text(
            '  + ${modifier['modifier_name'] ?? 'Modificador'}',
            styles: const PosStyles(codeTable: codeTable),
            maxCharsPerLine: lineWidth,
          ),
        );
      }

      final notes = item['notes']?.toString().trim() ?? '';
      if (notes.isNotEmpty) {
        bytes.addAll(
          generator.text(
            '  NOTA: $notes',
            styles: const PosStyles(bold: true, codeTable: codeTable),
            maxCharsPerLine: lineWidth,
          ),
        );
      }

      bytes.addAll(generator.feed(1));
    }

    bytes.addAll(generator.feed(3));
    bytes.addAll(generator.cut(mode: PosCutMode.partial));

    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 8),
      );
      socket.add(bytes);
      await socket.flush().timeout(const Duration(seconds: 8));
      await socket.close().timeout(const Duration(seconds: 8));
    } catch (error) {
      throw Exception(
        'No se pudo imprimir en $printerName ($host:$port). '
        'Revisa la conexión de red de la impresora. ($error)',
      );
    }
  }

  Future<img.Image?> _loadLogo(String? path, int paperWidthMm) async {
    if (path == null || path.trim().isEmpty) return null;

    try {
      final baseUrl = ApiService.baseUrl.replaceFirst(RegExp(r'/api/?$'), '');
      final url = path.startsWith('http://') || path.startsWith('https://')
          ? path
          : '$baseUrl${path.startsWith('/') ? path : '/$path'}';
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;

      final image = img.decodeImage(response.bodyBytes);
      if (image == null) return null;
      return img.copyResize(image, width: paperWidthMm == 58 ? 180 : 260);
    } catch (_) {
      return null;
    }
  }

  List<int> _row(
    Generator generator,
    String label,
    String value, {
    bool bold = false,
    PosTextSize size = PosTextSize.size1,
    PosFontType fontType = PosFontType.fontA,
  }) {
    return generator.row([
      PosColumn(
        text: label,
        width: 7,
        styles: PosStyles(
          bold: bold,
          height: size,
          width: size,
          fontType: fontType,
          codeTable: 'CP1252',
        ),
      ),
      PosColumn(
        text: value,
        width: 5,
        styles: PosStyles(
          align: PosAlign.right,
          bold: bold,
          height: size,
          width: size,
          fontType: fontType,
          codeTable: 'CP1252',
        ),
      ),
    ], multiLine: true);
  }

  void _addCenteredIfPresent(
    List<int> bytes,
    Generator generator,
    dynamic value,
    int lineWidth,
  ) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return;
    bytes.addAll(
      generator.text(
        text,
        styles: const PosStyles(align: PosAlign.center, codeTable: 'CP1252'),
        maxCharsPerLine: lineWidth,
      ),
    );
  }

  void _addInvoiceField(
    List<int> bytes,
    Generator generator,
    String label,
    dynamic value,
    int lineWidth,
  ) {
    final text = _sanitizeReceiptText(value?.toString() ?? '');
    if (text.isEmpty) return;
    bytes.addAll(
      generator.text(
        '$label: $text',
        styles: const PosStyles(codeTable: 'CP1252'),
        maxCharsPerLine: lineWidth,
      ),
    );
  }

  String _sanitizeReceiptText(String value) {
    final normalized = value.runes.map((character) {
      // Fiscal values are often pasted from documents containing Unicode
      // dashes or invisible formatting marks that ESC/POS Latin-1 cannot encode.
      if ((character >= 0x2010 && character <= 0x2015) || character == 0x2212) {
        return 0x2D;
      }
      if (character > 0xFF || character < 0x20) return 0x20;
      return character;
    });
    return String.fromCharCodes(
      normalized,
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _receiptDate(DateTime value) {
    final day = value.day.toString().padLeft(2, '0');
    final month = value.month.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$day/$month/${value.year} · $hour:$minute';
  }

  String _quantityLabel(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

  String _rateLabel(String key) =>
      key.endsWith('.00') ? key.substring(0, key.length - 3) : key;

  String _amountInWords(double amount) {
    final cents = ((amount.abs() * 100).round() % 100).toString().padLeft(
      2,
      '0',
    );
    final whole = amount.abs().floor();
    final currency = whole == 1 ? 'LEMPIRA' : 'LEMPIRAS';
    final prefix = amount < 0 ? 'MENOS ' : '';
    return '$prefix${_numberWords(whole).toUpperCase()} $currency CON $cents/100 CENTAVOS';
  }

  String _numberWords(int value) {
    if (value == 0) return 'cero';
    if (value < 1000) return _belowThousand(value);
    if (value < 1000000) {
      final thousands = value ~/ 1000;
      final remainder = value % 1000;
      final prefix = thousands == 1
          ? 'mil'
          : '${_numberWords(thousands).replaceAll(RegExp(r' uno$'), ' un')} mil';
      return remainder == 0 ? prefix : '$prefix ${_numberWords(remainder)}';
    }
    if (value < 1000000000) {
      final millions = value ~/ 1000000;
      final remainder = value % 1000000;
      final prefix = millions == 1
          ? 'un millón'
          : '${_numberWords(millions).replaceAll(RegExp(r' uno$'), ' un')} millones';
      return remainder == 0 ? prefix : '$prefix ${_numberWords(remainder)}';
    }
    return value.toString();
  }

  String _belowThousand(int value) {
    const units = [
      'cero',
      'uno',
      'dos',
      'tres',
      'cuatro',
      'cinco',
      'seis',
      'siete',
      'ocho',
      'nueve',
      'diez',
      'once',
      'doce',
      'trece',
      'catorce',
      'quince',
      'dieciséis',
      'diecisiete',
      'dieciocho',
      'diecinueve',
      'veinte',
      'veintiuno',
      'veintidós',
      'veintitrés',
      'veinticuatro',
      'veinticinco',
      'veintiséis',
      'veintisiete',
      'veintiocho',
      'veintinueve',
    ];
    const tens = {
      30: 'treinta',
      40: 'cuarenta',
      50: 'cincuenta',
      60: 'sesenta',
      70: 'setenta',
      80: 'ochenta',
      90: 'noventa',
    };
    const hundreds = {
      100: 'ciento',
      200: 'doscientos',
      300: 'trescientos',
      400: 'cuatrocientos',
      500: 'quinientos',
      600: 'seiscientos',
      700: 'setecientos',
      800: 'ochocientos',
      900: 'novecientos',
    };
    if (value < 30) return units[value];
    if (value < 100) {
      final decade = (value ~/ 10) * 10;
      return value == decade
          ? tens[decade]!
          : '${tens[decade]} y ${units[value % 10]}';
    }
    if (value == 100) return 'cien';
    final hundred = (value ~/ 100) * 100;
    final remainder = value % 100;
    return remainder == 0
        ? hundreds[hundred]!
        : '${hundreds[hundred]} ${_belowThousand(remainder)}';
  }

  String _money(dynamic value) => 'L ${_asDouble(value).toStringAsFixed(2)}';

  String _nonEmpty(dynamic value, String fallback) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  String _percentLabel(double value) =>
      value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(2);

  double _asDouble(dynamic value, {double fallback = 0}) =>
      double.tryParse(value?.toString() ?? '') ?? fallback;

  int _asInt(dynamic value, {required int fallback}) =>
      int.tryParse(value?.toString() ?? '') ?? fallback;
}
