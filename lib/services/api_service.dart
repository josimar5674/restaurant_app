import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'auth_session.dart';

class ApiService {
  static const String baseUrl = 'http://10.0.2.2:8000/api';

  Future<Map<String, String>> _authorizedHeaders() async {
    final token = await AuthSession.getToken();
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> logout() async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/logout'),
      headers: await _authorizedHeaders(),
    );

    if (response.statusCode != 200 && response.statusCode != 401) {
      throw Exception('No fue posible cerrar la sesión en el servidor.');
    }
  }

  Future<List<dynamic>> getClients({String query = ''}) async {
    final uri = Uri.parse('$baseUrl/clients').replace(
      queryParameters: query.trim().isEmpty ? null : {'q': query.trim()},
    );
    final response = await http.get(uri, headers: await _authorizedHeaders());
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) return (data['data'] as List?) ?? [];
    throw Exception(data['message'] ?? 'No fue posible cargar los clientes.');
  }

  Future<Map<String, dynamic>> saveClient(
    Map<String, dynamic> client, {
    int? id,
  }) async {
    final response = id == null
        ? await http.post(
            Uri.parse('$baseUrl/clients'),
            headers: await _authorizedHeaders(),
            body: jsonEncode(client),
          )
        : await http.put(
            Uri.parse('$baseUrl/clients/$id'),
            headers: await _authorizedHeaders(),
            body: jsonEncode(client),
          );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 || response.statusCode == 201) {
      return Map<String, dynamic>.from(data['data']);
    }
    if (response.statusCode == 422 && data['errors'] is Map) {
      final errors = data['errors'] as Map;
      if (errors.isNotEmpty && errors.values.first is List) {
        throw Exception((errors.values.first as List).first.toString());
      }
    }
    throw Exception(data['message'] ?? 'No fue posible guardar el cliente.');
  }

  Future<void> deleteClient(int id) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/clients/$id'),
      headers: await _authorizedHeaders(),
    );
    if (response.statusCode != 200) {
      final data = jsonDecode(response.body);
      throw Exception(data['message'] ?? 'No fue posible eliminar el cliente.');
    }
  }

  Future<List<Map<String, dynamic>>> getAssignableWaiters() async {
    final response = await http.get(
      Uri.parse('$baseUrl/tables/assignable-waiters'),
      headers: await _authorizedHeaders(),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return List<Map<String, dynamic>>.from(
        (data['data'] as List? ?? []).map(
          (user) => Map<String, dynamic>.from(user as Map),
        ),
      );
    }
    throw Exception(data['message'] ?? 'No fue posible cargar los usuarios.');
  }

  Future<void> reassignTableWaiter({
    required int tableId,
    required int userId,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/tables/$tableId/waiter'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'user_id': userId}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(data['message'] ?? 'No fue posible reasignar la mesa.');
    }
  }

  Future<bool> checkDevice(String deviceId, {String? name}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/device/check'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'device_id': deviceId, 'name': name}),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['trusted'] == true;
    }

    return false;
  }

  Future<bool> registerDevice({
    required String deviceId,
    required String email,
    required String password,
    String? name,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/device/register'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'device_id': deviceId,
        'email': email,
        'password': password,
        'name': name,
      }),
    );

    debugPrint('Registro dispositivo: ${response.statusCode}');
    debugPrint('Respuesta servidor: ${response.body}');

    if (response.statusCode == 200) {
      return true;
    }

    return false;
  }

  Future<Map<String, dynamic>> loginWithPin({
    required String deviceId,
    required String pin,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/login/pin'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'device_id': deviceId, 'pin': pin}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    return {
      'success': false,
      'message': data['message'] ?? 'No fue posible iniciar sesión.',
    };
  }

  Future<Map<String, dynamic>> createOrder({required int tableId}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'table_id': tableId}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data;
    }

    return {
      'success': false,
      'message':
          _firstApiError(data) ??
          data['message'] ??
          'No fue posible crear la orden.',
    };
  }

  String? _firstApiError(dynamic data) {
    if (data is! Map || data['errors'] is! Map) return null;
    final errors = data['errors'] as Map;
    for (final value in errors.values) {
      if (value is List && value.isNotEmpty) return value.first.toString();
      if (value != null) return value.toString();
    }
    return null;
  }

  Future<Map<String, dynamic>> getOpenOrderForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    return {
      'order': null,
      'success': false,
      'message': data['message'] ?? 'No fue posible consultar la orden.',
    };
  }

  Future<Map<String, dynamic>> getOrder({required int orderId}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/$orderId'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar la orden.');
  }

  Future<Map<String, dynamic>> getActiveOrdersForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId/active'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar las órdenes.');
  }

  Future<Map<String, dynamic>> getPaidOrderHistoryForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId/history'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar el historial.');
  }

  Future<Map<String, dynamic>> addOrderItem({
    required int orderId,
    required int variantId,
    required double quantity,
    required List<int> modifiers,
    String? notes,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/items'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        'variant_id': variantId,
        'quantity': quantity,
        'modifiers': modifiers,
        'notes': notes,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible agregar el producto.');
  }

  Future<Map<String, dynamic>> updateOrderItem({
    required int orderId,
    required int itemId,
    required int variantId,
    required double quantity,
    required List<int> modifiers,
    String? notes,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        'variant_id': variantId,
        'quantity': quantity,
        'modifiers': modifiers,
        'notes': notes,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible actualizar el producto.',
    );
  }

  Future<void> deleteOrderItem({
    required int orderId,
    required int itemId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId'),
      headers: await _authorizedHeaders(),
    );

    if (response.statusCode == 200) {
      return;
    }

    final data = jsonDecode(response.body);

    throw Exception(data['message'] ?? 'No fue posible eliminar el producto.');
  }

  Future<void> deleteOrder({required int orderId}) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/orders/$orderId'),
      headers: await _authorizedHeaders(),
    );

    if (response.statusCode == 200) return;

    final data = jsonDecode(response.body);
    final orderErrors = data['errors']?['order'];
    final message = orderErrors is List && orderErrors.isNotEmpty
        ? orderErrors.first.toString()
        : data['message']?.toString() ?? 'No fue posible eliminar la orden.';
    throw Exception(message);
  }

  Future<Map<String, dynamic>> getProduct(int productId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/catalog/products/$productId'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data['data'];
    }

    throw Exception(data['message'] ?? 'No fue posible cargar el producto.');
  }

  Future<Map<String, dynamic>> sendOrderToKitchen({
    required int orderId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/send-to-kitchen'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible enviar la orden a cocina.',
    );
  }

  Future<void> recordKitchenPrintResults({
    required int orderId,
    required List<int> jobIds,
    required bool printed,
    String? error,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/kitchen-print-results'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        'job_ids': jobIds,
        'printed': printed,
        if (error != null && error.trim().isNotEmpty) 'error': error,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) return;

    final errors = data['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) {
        throw Exception(first.first.toString());
      }
    }
    throw Exception(
      data['message'] ?? 'No fue posible guardar el resultado de impresión.',
    );
  }

  Future<Map<String, dynamic>> markItemReceived({
    required int orderId,
    required int itemId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId/received'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible marcar el platillo como recibido.',
    );
  }

  Future<Map<String, dynamic>> getTableCheckout({required int tableId}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/tables/$tableId/checkout'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data['checkout'];
    }

    throw Exception(data['message'] ?? 'No fue posible consultar la cuenta.');
  }

  Future<Map<String, dynamic>> createCheckoutAccount({
    required int tableId,
    int? clientId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/tables/$tableId/checkout/accounts'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'client_id': clientId}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data['account'] as Map<String, dynamic>;
    }

    if (response.statusCode == 422) {
      throw Exception(
        data['message'] ??
            data['errors']?.toString() ??
            'No hay órdenes pendientes de cobro.',
      );
    }

    throw Exception(
      data['message'] ?? 'No fue posible crear la cuenta de cobro.',
    );
  }

  Future<Map<String, dynamic>> createAccountFromSelectedItems({
    required int tableId,
    required List<Map<String, dynamic>> items,
    int? clientId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/tables/$tableId/checkout/split-account'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'items': items, 'client_id': clientId}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return Map<String, dynamic>.from(data['account']);
    }

    if (response.statusCode == 422) {
      final errors = data['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final firstError = errors.values.first;
        if (firstError is List && firstError.isNotEmpty) {
          throw Exception(firstError.first.toString());
        }
      }
    }

    throw Exception(data['message'] ?? 'No fue posible separar los productos.');
  }

  Future<void> setCheckoutAccountClient({
    required int accountId,
    int? clientId,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/checkout-accounts/$accountId/client'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'client_id': clientId}),
    );
    if (response.statusCode == 200) return;
    final data = jsonDecode(response.body);
    throw Exception(data['message'] ?? 'No fue posible asignar el cliente.');
  }

  Future<Map<String, dynamic>?> getOpenCheckoutAccount({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/tables/$tableId/checkout/open-account'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      final account = data['account'];
      return account is Map ? Map<String, dynamic>.from(account) : null;
    }

    throw Exception(
      data['message'] ?? 'No fue posible consultar la cuenta pendiente.',
    );
  }

  Future<void> clearEmptyCheckoutAccounts({required int tableId}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/tables/$tableId/checkout/clear-empty-accounts'),
      headers: await _authorizedHeaders(),
    );

    if (response.statusCode == 200) return;

    final data = jsonDecode(response.body);
    final errors = data['errors'];
    if (errors is Map && errors.isNotEmpty) {
      final firstError = errors.values.first;
      if (firstError is List && firstError.isNotEmpty) {
        throw Exception(firstError.first.toString());
      }
    }

    throw Exception(
      data['message'] ?? 'No fue posible cambiar la modalidad de cuenta.',
    );
  }

  Future<Map<String, dynamic>> getCheckoutAccount({
    required int accountId,
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/checkout-accounts/$accountId?table_id=$tableId'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data['account'] as Map<String, dynamic>;
    }

    throw Exception(
      data['message'] ?? 'No fue posible consultar la cuenta de cobro.',
    );
  }

  Future<List<Map<String, dynamic>>> getActivePaymentMethods() async {
    final response = await http.get(
      Uri.parse('$baseUrl/payment-methods/active'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return List<Map<String, dynamic>>.from(
        (data['methods'] as List).map(
          (method) => Map<String, dynamic>.from(method),
        ),
      );
    }

    throw Exception(
      data['message'] ?? 'No fue posible cargar los métodos de pago.',
    );
  }

  Future<List<Map<String, dynamic>>> getActiveDiscounts() async {
    final response = await http.get(
      Uri.parse('$baseUrl/discounts/active'),
      headers: await _authorizedHeaders(),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(
        data['message'] ?? 'No fue posible cargar los descuentos.',
      );
    }
    return List<Map<String, dynamic>>.from(
      (data['discounts'] as List? ?? []).map(
        (row) => Map<String, dynamic>.from(row as Map),
      ),
    );
  }

  Future<Map<String, dynamic>?> getFiscalConfiguration() async {
    final response = await http.get(
      Uri.parse('$baseUrl/fiscal-configuration'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(
        data['message'] ?? 'No fue posible cargar los datos del negocio.',
      );
    }

    final configuration = data['configuration'];
    return configuration is Map<String, dynamic>
        ? configuration
        : configuration is Map
        ? Map<String, dynamic>.from(configuration)
        : null;
  }

  Future<List<Map<String, dynamic>>> getPrinters() async {
    final response = await http.get(
      Uri.parse('$baseUrl/printers'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      throw Exception(
        data['message'] ?? 'No fue posible cargar las impresoras.',
      );
    }

    return List<Map<String, dynamic>>.from(
      (data['printers'] as List? ?? []).map(
        (printer) => Map<String, dynamic>.from(printer as Map),
      ),
    );
  }

  Future<Map<String, dynamic>> getCashRegisterState() =>
      _cashRegisterRequest('GET', '/cash-register/state');

  Future<Map<String, dynamic>> registerCashMovement({
    required bool entry,
    required int paymentMethodId,
    required double amount,
    double? delivered,
    required String description,
  }) => _cashRegisterRequest(
    'POST',
    entry ? '/cash-register/entries' : '/cash-register/exits',
    body: {
      'payment_method_id': paymentMethodId,
      'amount': amount,
      if (entry) 'delivered': delivered,
      'description': description,
    },
  );

  Future<Map<String, dynamic>> getCashClosingPreview(String type) =>
      _cashRegisterRequest(
        'GET',
        '/cash-register/closings/${type.toLowerCase()}/preview',
      );

  Future<Map<String, dynamic>> closeCashRegister({
    required String type,
    required Map<String, double> counts,
  }) => _cashRegisterRequest(
    'POST',
    '/cash-register/closings/${type.toLowerCase()}',
    body: {'counts': counts},
  );

  Future<Map<String, dynamic>> _cashRegisterRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = await _authorizedHeaders();
    final response = switch (method) {
      'POST' => await http.post(uri, headers: headers, body: jsonEncode(body)),
      _ => await http.get(uri, headers: headers),
    };
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return Map<String, dynamic>.from(data);
    }
    final errors = data is Map ? data['errors'] : null;
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) {
        throw Exception(first.first.toString());
      }
    }
    throw Exception(
      data is Map
          ? data['message'] ?? 'No se pudo completar la operación de caja.'
          : 'No se pudo completar la operación de caja.',
    );
  }

  Future<Map<String, dynamic>> getPreAccount({required int tableId}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/tables/$tableId/pre-account'),
      headers: await _authorizedHeaders(),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(data);
    }

    throw Exception(data['message'] ?? 'No fue posible generar la precuenta.');
  }

  Future<Map<String, dynamic>> applyPreAccountDiscount({
    required int tableId,
    int? discountId,
    String? customName,
    String? customType,
    double? customValue,
    required List<Map<String, dynamic>> items,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/tables/$tableId/pre-account/discounts'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        ...(discountId == null
            ? {
                'custom_name': customName,
                'custom_type': customType,
                'custom_value': customValue,
              }
            : {'discount_id': discountId}),
        'items': items,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(data as Map);
    }
    throw Exception(
      data['message'] ??
          data['errors']?.toString() ??
          'No fue posible aplicar el descuento a la precuenta.',
    );
  }

  Future<Map<String, dynamic>> replaceCheckoutDiscount({
    required int accountId,
    required int applicationId,
    int? discountId,
    String? customName,
    String? customType,
    double? customValue,
    required List<Map<String, dynamic>> items,
  }) async {
    final response = await http.put(
      Uri.parse(
        '$baseUrl/checkout-accounts/$accountId/discounts/$applicationId',
      ),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        ...(discountId == null
            ? {
                'custom_name': customName,
                'custom_type': customType,
                'custom_value': customValue,
              }
            : {'discount_id': discountId}),
        'items': items,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return Map<String, dynamic>.from(data as Map);
    }
    throw Exception(
      data is Map
          ? data['message'] ??
                data['errors']?.toString() ??
                'No fue posible modificar el descuento.'
          : 'No fue posible modificar el descuento.',
    );
  }

  Future<Map<String, dynamic>> applyCheckoutDiscount({
    required int accountId,
    int? discountId,
    String? customName,
    String? customType,
    double? customValue,
    required List<Map<String, dynamic>> items,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/checkout-accounts/$accountId/discounts'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        ...(discountId == null
            ? {
                'custom_name': customName,
                'custom_type': customType,
                'custom_value': customValue,
              }
            : {'discount_id': discountId}),
        'items': items,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return Map<String, dynamic>.from(data as Map);
    }
    throw Exception(
      data is Map
          ? data['message'] ??
                data['errors']?.toString() ??
                'No fue posible agregar el descuento.'
          : 'No fue posible agregar el descuento.',
    );
  }

  Future<Map<String, dynamic>> removeCheckoutDiscount({
    required int accountId,
    required int applicationId,
  }) async {
    final response = await http.delete(
      Uri.parse(
        '$baseUrl/checkout-accounts/$accountId/discounts/$applicationId',
      ),
      headers: await _authorizedHeaders(),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return Map<String, dynamic>.from(data as Map);
    }
    throw Exception(
      data is Map
          ? data['message'] ??
                data['errors']?.toString() ??
                'No fue posible eliminar el descuento.'
          : 'No fue posible eliminar el descuento.',
    );
  }

  Future<List<Map<String, dynamic>>> getInvoicesForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/tables/$tableId/invoices'),
      headers: await _authorizedHeaders(),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return List<Map<String, dynamic>>.from(
        (data['invoices'] as List? ?? []).map(
          (invoice) => Map<String, dynamic>.from(invoice as Map),
        ),
      );
    }
    throw Exception(data['message'] ?? 'No fue posible cargar las facturas.');
  }

  Future<Map<String, dynamic>> reopenCheckoutAccount({
    required int accountId,
    required String reason,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/checkout-accounts/$accountId/reopen'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({'reason': reason}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(data as Map);
    }
    final errors = data is Map ? data['errors'] : null;
    if (errors is Map && errors.isNotEmpty) {
      final first = errors.values.first;
      if (first is List && first.isNotEmpty) {
        throw Exception(first.first.toString());
      }
    }
    throw Exception(
      data is Map
          ? data['message'] ?? 'No fue posible reabrir la cuenta.'
          : 'No fue posible reabrir la cuenta.',
    );
  }

  Future<Map<String, dynamic>> registerPayments({
    required int accountId,
    required List<Map<String, dynamic>> payments,
    String tipType = 'none',
    double? customTip,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/checkout-accounts/$accountId/payments'),
      headers: await _authorizedHeaders(),
      body: jsonEncode({
        'payments': payments,
        'tip_type': tipType,
        if (tipType == 'custom') 'custom_tip': customTip,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(data);
    }

    if (response.statusCode == 422) {
      final errors = data['errors'];

      if (errors is Map && errors.isNotEmpty) {
        final firstError = errors.values.first;

        if (firstError is List && firstError.isNotEmpty) {
          throw Exception(firstError.first.toString());
        }
      }

      throw Exception(data['message'] ?? 'No se pudieron registrar los pagos.');
    }

    throw Exception(data['message'] ?? 'Error al registrar los pagos.');
  }
}
