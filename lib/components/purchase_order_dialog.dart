import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pwa/components/app_modal.dart';
import 'package:pwa/models/xero_product.dart';
import 'package:pwa/services/admin_dashboard_service.dart';
import 'package:pwa/services/xero_product_service.dart';
import 'package:pwa/theme.dart';

/// Opens the product search, then the purchase form. Returns true when a purchase is saved.
Future<bool> showPurchaseOrderFlow(BuildContext context) async {
  final bought = await showDialog<bool>(
    context: context,
    builder: (context) => const AppCenteredModalDialog(child: _PurchaseSearchDialog()),
  );
  return bought == true;
}

class _PurchaseSearchDialog extends StatefulWidget {
  const _PurchaseSearchDialog();

  @override
  State<_PurchaseSearchDialog> createState() => _PurchaseSearchDialogState();
}

class _PurchaseSearchDialogState extends State<_PurchaseSearchDialog> {
  static const int _pageSize = 20;

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  int _searchGen = 0;
  bool _searching = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _offset = 0;
  String _activeQuery = '';
  List<XeroProduct> _hints = const [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_searching || _loadingMore || !_hasMore) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0) return;
    if (position.pixels >= position.maxScrollExtent - 80) _loadMore();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (text.isEmpty) {
      _searchGen++;
      setState(() {
        _searching = false;
        _loadingMore = false;
        _hasMore = false;
        _offset = 0;
        _activeQuery = '';
        _hints = const [];
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () => _search(text));
  }

  Future<void> _search(String text) async {
    final gen = ++_searchGen;
    setState(() {
      _searching = true;
      _loadingMore = false;
      _hasMore = false;
      _offset = 0;
    });
    final hints = await XeroProductService.searchByNamePrefixPaged(text, limit: _pageSize);
    if (!mounted || gen != _searchGen) return;
    if (_controller.text.trim() != text) return;
    setState(() {
      _searching = false;
      _hints = hints;
      _offset = hints.length;
      _hasMore = hints.length == _pageSize;
      _activeQuery = text;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _searching || _activeQuery.isEmpty) return;
    final gen = _searchGen;
    final text = _activeQuery;
    final offset = _offset;
    setState(() => _loadingMore = true);
    final rows = await XeroProductService.searchByNamePrefixPaged(text, limit: _pageSize, offset: offset);
    if (!mounted || gen != _searchGen) return;
    setState(() {
      final seen = _hints.map((item) => item.xeroItemId).toSet();
      final appended = rows.where((item) => item.xeroItemId.isNotEmpty && seen.add(item.xeroItemId)).toList();
      _hints = [..._hints, ...appended];
      _offset += rows.length;
      _hasMore = rows.length == _pageSize;
      _loadingMore = false;
    });
  }

  Future<void> _pick(XeroProduct product) async {
    final bought = await showDialog<bool>(
      context: context,
      builder: (context) => AppCenteredModalDialog(child: _PurchaseProductDialog(product: product)),
    );
    if (bought == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final query = _controller.text.trim();
    return AppModalSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Purchase order', style: theme.textTheme.titleLarge?.semiBold)),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close, color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Search by product name, then choose a product.',
            style: theme.textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            decoration: InputDecoration(
              labelText: 'Product name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : null,
              border: const OutlineInputBorder(),
            ),
          ),
          if (query.isNotEmpty && !_searching && _hints.isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text('No products match that name.', style: theme.textTheme.bodyMedium?.withColor(cs.onSurfaceVariant)),
          ] else if (_hints.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: ListView.separated(
                controller: _scrollController,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _hints.length + (_loadingMore ? 1 : 0),
                separatorBuilder: (context, index) => const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, index) {
                  if (index >= _hints.length) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                    );
                  }
                  final product = _hints[index];
                  final code = (product.code ?? '').trim();
                  return Material(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: InkWell(
                      onTap: () => _pick(product),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(product.name, style: theme.textTheme.bodyLarge?.semiBold),
                            if (code.isNotEmpty) Text(code, style: theme.textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PurchaseProductDialog extends StatefulWidget {
  final XeroProduct product;
  const _PurchaseProductDialog({required this.product});

  @override
  State<_PurchaseProductDialog> createState() => _PurchaseProductDialogState();
}

class _PurchaseProductDialogState extends State<_PurchaseProductDialog> {
  final _referenceController = TextEditingController();
  final _countController = TextEditingController();
  final _supplierFieldKey = GlobalKey();
  OverlayEntry? _supplierEntry;
  bool _saving = false;
  bool _loadingSuppliers = false;
  bool _suppliersLoaded = false;
  List<AdminSupplierOption> _suppliers = const [];
  String? _supplierId;
  String? _supplierName;
  String? _warning;

  bool get _menuOpen => _supplierEntry != null;

  @override
  void dispose() {
    _supplierEntry?.remove();
    _supplierEntry = null;
    _referenceController.dispose();
    _countController.dispose();
    super.dispose();
  }

  void _closeSupplierMenu() {
    if (_supplierEntry == null) return;
    _supplierEntry?.remove();
    _supplierEntry = null;
    if (mounted) setState(() {});
  }

  String get _budget {
    final cents = widget.product.salePriceCents;
    if (cents == null) return '—';
    return '\$${(cents / 100).toStringAsFixed(2)}';
  }

  String get _costLabel {
    final cents = widget.product.salePriceCents;
    final count = double.tryParse(_countController.text.trim());
    if (cents == null || count == null || count <= 0) return '\$0.00';
    return '\$${((cents / 100) * count).toStringAsFixed(2)}';
  }

  Future<void> _openSuppliers() async {
    if (_saving) return;
    if (_menuOpen) {
      _closeSupplierMenu();
      return;
    }
    if (!_suppliersLoaded) {
      if (_loadingSuppliers) return;
      setState(() {
        _loadingSuppliers = true;
        _warning = null;
      });
      try {
        final rows = await AdminDashboardService.listSuppliers();
        if (!mounted) return;
        setState(() {
          _suppliers = rows;
          _loadingSuppliers = false;
          _suppliersLoaded = true;
          if (rows.isEmpty) _warning = 'No suppliers yet.';
        });
        if (rows.isEmpty) return;
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loadingSuppliers = false;
          _warning = _purchaseError(e);
        });
        return;
      }
    }
    _showSupplierMenu();
  }

  void _showSupplierMenu() {
    final fieldBox = _supplierFieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (fieldBox == null || !fieldBox.hasSize || _suppliers.isEmpty) return;
    final origin = fieldBox.localToGlobal(Offset.zero);
    final width = fieldBox.size.width;
    final top = origin.dy + fieldBox.size.height - 1;
    _supplierEntry = OverlayEntry(
      builder: (overlayContext) {
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final outline = cs.outline.withValues(alpha: 0.22);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _closeSupplierMenu,
              ),
            ),
            Positioned(
              left: origin.dx,
              top: top,
              width: width,
              child: Material(
                color: cs.surface,
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(AppRadius.lg)),
                  side: BorderSide(color: outline),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: 4, bottom: 6),
                    children: [
                      for (final supplier in _suppliers)
                        InkWell(
                          onTap: () {
                            setState(() {
                              _supplierId = supplier.id;
                              _supplierName = supplier.name;
                              _warning = null;
                            });
                            _closeSupplierMenu();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            child: Text(supplier.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(_supplierEntry!);
    setState(() {});
  }

  Future<void> _purchase() async {
    if (_saving) return;
    final supplierId = _supplierId;
    if (supplierId == null || supplierId.isEmpty) {
      setState(() => _warning = 'Choose a supplier.');
      return;
    }
    final reference = _referenceController.text.trim();
    if (reference.isEmpty) {
      setState(() => _warning = 'Enter an order reference.');
      return;
    }
    final raw = _countController.text.trim();
    final count = double.tryParse(raw);
    if (raw.isEmpty || count == null || count <= 0) {
      setState(() => _warning = 'Enter a purchase count greater than 0.');
      return;
    }
    setState(() {
      _saving = true;
      _warning = null;
    });
    try {
      await AdminDashboardService.createPurchaseOrder(
        itemId: widget.product.xeroItemId,
        quantity: count,
        reference: reference,
        supplierId: supplierId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _warning = _purchaseError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final product = widget.product;
    final code = (product.code ?? '').trim();
    return AppModalSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Purchase', style: theme.textTheme.titleLarge?.semiBold)),
              IconButton(
                tooltip: 'Close',
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                icon: Icon(Icons.close, color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _InfoLine(label: 'Product name', value: product.name),
          _InfoLine(label: 'Code', value: code.isEmpty ? '—' : code),
          _InfoLine(label: 'Budget', value: _budget),
          _InfoLine(label: 'Stock', value: product.stockLabel),
          _InfoLine(label: 'Cost', value: _costLabel),
          const SizedBox(height: AppSpacing.md),
          _supplierField(theme, cs),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _referenceController,
            enabled: !_saving,
            autofocus: true,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              if (_warning != null) setState(() => _warning = null);
            },
            decoration: const InputDecoration(
              labelText: 'Order reference',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _countController,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            onChanged: (_) => setState(() => _warning = null),
            decoration: const InputDecoration(
              labelText: 'Purchase count',
              border: OutlineInputBorder(),
            ),
          ),
          if (_warning != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_warning!, style: theme.textTheme.bodyMedium?.withColor(cs.error)),
          ],
          const SizedBox(height: AppSpacing.lg),
          FilledButton(
            onPressed: _saving ? null : _purchase,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Purchase'),
          ),
        ],
      ),
    );
  }

  Widget _supplierField(ThemeData theme, ColorScheme cs) {
    final selected = (_supplierName ?? '').trim();
    final outline = cs.outline.withValues(alpha: 0.22);
    final fieldRadius = BorderRadius.vertical(
      top: const Radius.circular(AppRadius.lg),
      bottom: Radius.circular(_menuOpen ? 0 : AppRadius.lg),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: fieldRadius,
      borderSide: BorderSide(color: outline),
    );
    return InkWell(
      key: _supplierFieldKey,
      onTap: _saving ? null : _openSuppliers,
      borderRadius: fieldRadius,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Supplier',
          border: fieldBorder,
          enabledBorder: fieldBorder,
          focusedBorder: fieldBorder,
          disabledBorder: fieldBorder,
          suffixIcon: _loadingSuppliers
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : Icon(_menuOpen ? Icons.arrow_drop_up : Icons.arrow_drop_down),
        ),
        child: Text(
          selected.isEmpty ? 'Select a supplier' : selected,
          style: selected.isEmpty ? theme.textTheme.bodyLarge?.withColor(cs.onSurfaceVariant) : theme.textTheme.bodyLarge,
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;
  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: theme.textTheme.bodyMedium?.withColor(theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyLarge?.semiBold)),
        ],
      ),
    );
  }
}

String _purchaseError(Object error) {
  final text = error.toString().toLowerCase();
  if (text.contains('xero_suppliers')) {
    return 'Suppliers are not set up yet. Run supabase/migrations/0031_xero_suppliers.sql in the Supabase SQL editor.';
  }
  if (text.contains('supplier_contact_id') ||
      text.contains('supplier_name') ||
      text.contains('purchase_orders.cost') ||
      text.contains('admin_create_purchase_order')) {
    return 'Supplier and order cost are not set up yet. Run supabase/migrations/0033_purchase_order_supplier_cost.sql in the Supabase SQL editor.';
  }
  if (text.contains('purchase_orders')) {
    return 'Purchasing is not set up yet. Run supabase/migrations/0030_purchase_order_reference.sql in the Supabase SQL editor.';
  }
  final message = error.toString().replaceFirst('Exception: ', '');
  return message;
}
