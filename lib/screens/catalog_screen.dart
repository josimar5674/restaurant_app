import 'package:flutter/material.dart';
import '../services/catalog_service.dart';
import 'product_configurator_screen.dart';

class CatalogScreen extends StatefulWidget {
  final int orderId;
  final int tableId;
  final String tableName;

  const CatalogScreen({
    super.key,
    required this.orderId,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final CatalogService _catalogService = CatalogService();

  bool _loading = true;
  String? _error;

  List<dynamic> _categories = [];
  int _selectedCategoryIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    try {
      final result = await _catalogService.getCatalog();

      if (!mounted) return;

      setState(() {
        _categories = result['data']['categories'] ?? [];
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

  dynamic get _selectedCategory {
    if (_categories.isEmpty) return null;

    if (_selectedCategoryIndex >= _categories.length) {
      return _categories.first;
    }

    return _categories[_selectedCategoryIndex];
  }

  List<dynamic> get _products {
    if (_selectedCategory == null) return [];

    return (_selectedCategory['products'] as List?) ?? [];
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: Color(0xFFF6F7F9),
        appBar: _catalogAppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        appBar: _catalogAppBar(),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 50,
                color: Colors.redAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'No se pudo cargar el catálogo',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _error = null;
                  });

                  _loadCatalog();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: _catalogAppBar(),
      body: SafeArea(
        child: Row(
          children: [
            // ============================================
            // CATEGORÍAS
            // ============================================
            Container(
              width: 230,
              color: Colors.white,
              child: Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Row(
                      children: [
                        Icon(
                          Icons.restaurant_menu_rounded,
                          color: Color(0xFFF97316),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Categorías',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Divider(height: 1),

                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: _categories.length,
                      itemBuilder: (context, index) {
                        final category = _categories[index];

                        final selected = index == _selectedCategoryIndex;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Material(
                            color: selected
                                ? const Color(0xFFFFEDD5)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                setState(() {
                                  _selectedCategoryIndex = index;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 13,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.restaurant_rounded,
                                      size: 20,
                                      color: selected
                                          ? const Color(0xFFF97316)
                                          : const Color(0xFF64748B),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        category['name'].toString(),
                                        style: TextStyle(
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selected
                                              ? const Color(0xFF9A3412)
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // ============================================
            // PRODUCTOS
            // ============================================
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Orden #${widget.orderId} · ${widget.tableName}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF97316),
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      _selectedCategory?['name'] ?? 'Productos',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      '${_products.length} productos',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),

                    const SizedBox(height: 20),

                    Expanded(
                      child: GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 16,
                              mainAxisSpacing: 16,
                              childAspectRatio: 1.25,
                            ),
                        itemCount: _products.length,
                        itemBuilder: (context, index) {
                          final product = _products[index];

                          final variants = (product['variants'] as List?) ?? [];

                          return _ProductCard(
                            product: product,
                            variants: variants,
                            orderId: widget.orderId,
                            tableId: widget.tableId,
                            tableName: widget.tableName,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  AppBar _catalogAppBar() => AppBar(
    backgroundColor: Colors.white,
    foregroundColor: const Color(0xFF0F172A),
    elevation: 0,
    title: const Text('Agregar productos'),
    leading: IconButton(
      tooltip: 'Volver a la orden',
      icon: const Icon(Icons.arrow_back_rounded),
      onPressed: () => Navigator.pop(context),
    ),
  );
}

class _ProductCard extends StatelessWidget {
  final dynamic product;
  final List<dynamic> variants;

  final int orderId;
  final int tableId;
  final String tableName;

  const _ProductCard({
    required this.product,
    required this.variants,
    required this.orderId,
    required this.tableId,
    required this.tableName,
  });

  @override
  Widget build(BuildContext context) {
    final name = product['name']?.toString() ?? 'Producto';

    String price = 'Consultar';

    if (variants.isNotEmpty) {
      final firstPrice = variants.first['price'];

      price = 'L ${firstPrice.toString()}';

      if (variants.length > 1) {
        price = 'Desde $price';
      }
    }

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () async {
          final added = await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProductConfiguratorScreen(
                product: product,
                orderId: orderId,
                tableId: tableId,
                tableName: tableName,
              ),
            ),
          );

          if (added == true && context.mounted) {
            Navigator.pop(context, true);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.restaurant_rounded,
                    size: 42,
                    color: Color(0xFFF97316),
                  ),
                ),
              ),

              const SizedBox(height: 12),

              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),

              const SizedBox(height: 5),

              Text(
                price,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFF97316),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
