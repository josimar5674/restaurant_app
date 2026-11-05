import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

class ApiService {
  static const String baseUrl = 'http://10.0.2.2:8000/api';

  Future<bool> checkDevice(String deviceId) async {
    final response = await http.post(
      Uri.parse('$baseUrl/device/check'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'device_id': deviceId}),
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'table_id': tableId}),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 201) {
      return data;
    }

    return {
      'success': false,
      'message': data['message'] ?? 'No fue posible crear la orden.',
    };
  }

  Future<Map<String, dynamic>> getOpenOrderForTable({
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/orders/table/$tableId'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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
      headers: {'Accept': 'application/json'},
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
      headers: {'Accept': 'application/json'},
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(data['message'] ?? 'No fue posible cargar las órdenes.');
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      return;
    }

    final data = jsonDecode(response.body);

    throw Exception(data['message'] ?? 'No fue posible eliminar el producto.');
  }

  Future<Map<String, dynamic>> getProduct(int productId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/catalog/products/$productId'),
      headers: {'Accept': 'application/json'},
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data;
    }

    throw Exception(
      data['message'] ?? 'No fue posible enviar la orden a cocina.',
    );
  }

  Future<Map<String, dynamic>> markItemReceived({
    required int orderId,
    required int itemId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/orders/$orderId/items/$itemId/received'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );

    final data = jsonDecode(response.body);

    if (response.statusCode == 200) {
      return data['checkout'];
    }

    throw Exception(data['message'] ?? 'No fue posible consultar la cuenta.');
  }

  Future<Map<String, dynamic>> createCheckoutAccount({
    required int tableId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/tables/$tableId/checkout/accounts'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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

  Future<Map<String, dynamic>> getCheckoutAccount({
    required int accountId,
    required int tableId,
  }) async {
    final response = await http.get(
      Uri.parse('$baseUrl/checkout-accounts/$accountId?table_id=$tableId'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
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

  Future<Map<String, dynamic>> registerPayments({
    required int accountId,
    required List<Map<String, dynamic>> payments,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/checkout-accounts/$accountId/payments'),
      headers: {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'payments': payments}),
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
