import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pwa/components/app_modal.dart';
import 'package:pwa/models/xero_product.dart';
import 'package:pwa/services/admin_dashboard_service.dart';
import 'package:pwa/services/xero_product_service.dart';
import 'package:pwa/theme.dart';

/// Opens the edit form for an existing purchase. Returns true when Make accepts the update.
Future<bool> showEditPurchaseOrder(BuildContext context, AdminPurchaseOrderRecord order) async {
  final updated = await showDialog<bool>(
    context: context,
    builder: (context) => AppCenteredModalDialog(child: _EditPurchaseOrderDialog(order: order)),
  );
  return updated == true;
}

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
  bool _saving = false;
  String? _supplierId;
  String? _supplierName;
  String? _warning;

  @override
  void dispose() {
    _referenceController.dispose();
    _countController.dispose();
    super.dispose();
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
      final message = _purchaseError(e);
      setState(() {
        _saving = false;
        _warning = message;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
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
          _SupplierMenuField(
            supplierId: _supplierId,
            supplierName: _supplierName,
            enabled: !_saving,
            onSelected: (supplier) {
              setState(() {
                _supplierId = supplier.id;
                _supplierName = supplier.name;
                _warning = null;
              });
            },
            onError: (message) => setState(() => _warning = message),
          ),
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

}

class _EditPurchaseOrderDialog extends StatefulWidget {
  final AdminPurchaseOrderRecord order;
  const _EditPurchaseOrderDialog({required this.order});

  @override
  State<_EditPurchaseOrderDialog> createState() => _EditPurchaseOrderDialogState();
}

class _EditPurchaseOrderDialogState extends State<_EditPurchaseOrderDialog> {
  late final TextEditingController _referenceController;
  late final TextEditingController _countController;
  bool _saving = false;
  String? _supplierId;
  String? _supplierName;
  String? _warning;

  @override
  void initState() {
    super.initState();
    final reference = widget.order.reference == '—' ? '' : widget.order.reference;
    _referenceController = TextEditingController(text: reference);
    _countController = TextEditingController(text: widget.order.quantity == '—' ? '' : widget.order.quantity);
    _supplierId = widget.order.supplierId.isEmpty ? null : widget.order.supplierId;
    final supplierName = widget.order.supplier == '—' ? '' : widget.order.supplier;
    _supplierName = supplierName.isEmpty ? null : supplierName;
  }

  @override
  void dispose() {
    _referenceController.dispose();
    _countController.dispose();
    super.dispose();
  }

  double? get _unitPrice {
    final raw = widget.order.price.replaceAll('\$', '').trim();
    return double.tryParse(raw);
  }

  String get _costLabel {
    final unit = _unitPrice;
    final count = double.tryParse(_countController.text.trim());
    if (unit == null || count == null || count <= 0) return '\$0.00';
    return '\$${(unit * count).toStringAsFixed(2)}';
  }

  Future<void> _update() async {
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
      await AdminDashboardService.updatePurchaseOrder(
        purchaseId: widget.order.id,
        externalOrderId: widget.order.externalOrderId,
        itemCode: widget.order.code,
        itemName: widget.order.name,
        quantity: count,
        reference: reference,
        supplierId: supplierId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final message = _purchaseError(e);
      setState(() {
        _saving = false;
        _warning = message;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final order = widget.order;
    return AppModalSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Edit order', style: theme.textTheme.titleLarge?.semiBold)),
              IconButton(
                tooltip: 'Close',
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
                icon: Icon(Icons.close, color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _InfoLine(label: 'Order number', value: order.orderNum),
          _InfoLine(label: 'Code', value: order.code),
          _InfoLine(label: 'Product name', value: order.name),
          _InfoLine(label: 'Price', value: order.price),
          _InfoLine(label: 'Cost', value: _costLabel),
          const SizedBox(height: AppSpacing.md),
          _SupplierMenuField(
            supplierId: _supplierId,
            supplierName: _supplierName,
            enabled: !_saving,
            onSelected: (supplier) {
              setState(() {
                _supplierId = supplier.id;
                _supplierName = supplier.name;
                _warning = null;
              });
            },
            onError: (message) => setState(() => _warning = message),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _referenceController,
            enabled: !_saving,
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
            onPressed: _saving ? null : _update,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Text('Update'),
          ),
        ],
      ),
    );
  }
}

class _SupplierMenuField extends StatefulWidget {
  final String? supplierId;
  final String? supplierName;
  final bool enabled;
  final ValueChanged<AdminSupplierOption> onSelected;
  final ValueChanged<String> onError;

  const _SupplierMenuField({
    required this.supplierId,
    required this.supplierName,
    required this.enabled,
    required this.onSelected,
    required this.onError,
  });

  @override
  State<_SupplierMenuField> createState() => _SupplierMenuFieldState();
}

class _SupplierMenuFieldState extends State<_SupplierMenuField> {
  final _fieldKey = GlobalKey();
  OverlayEntry? _entry;
  bool _loading = false;
  bool _loaded = false;
  List<AdminSupplierOption> _suppliers = const [];

  bool get _menuOpen => _entry != null;

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _SupplierMenuField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _menuOpen) _closeMenu();
  }

  void _closeMenu() {
    if (_entry == null) return;
    _entry?.remove();
    _entry = null;
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    if (!widget.enabled) return;
    if (_menuOpen) {
      _closeMenu();
      return;
    }
    if (!_loaded) {
      if (_loading) return;
      setState(() => _loading = true);
      try {
        final rows = await AdminDashboardService.listSuppliers();
        if (!mounted) return;
        setState(() {
          _suppliers = rows;
          _loading = false;
          _loaded = true;
        });
        if (rows.isEmpty) {
          widget.onError('No suppliers yet.');
          return;
        }
        final currentId = widget.supplierId;
        if (currentId == null || currentId.isEmpty) {
          final currentName = (widget.supplierName ?? '').trim();
          for (final supplier in rows) {
            if (supplier.name == currentName) {
              widget.onSelected(supplier);
              break;
            }
          }
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _loading = false);
        widget.onError(_purchaseError(e));
        return;
      }
    }
    _showMenu();
  }

  void _showMenu() {
    final fieldBox = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    if (fieldBox == null || !fieldBox.hasSize || _suppliers.isEmpty) return;
    final origin = fieldBox.localToGlobal(Offset.zero);
    final width = fieldBox.size.width;
    final top = origin.dy + fieldBox.size.height - 1;
    _entry = OverlayEntry(
      builder: (overlayContext) {
        final theme = Theme.of(context);
        final cs = theme.colorScheme;
        final outline = cs.outline.withValues(alpha: 0.22);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _closeMenu,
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
                            widget.onSelected(supplier);
                            _closeMenu();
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
    Overlay.of(context, rootOverlay: true).insert(_entry!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final selected = (widget.supplierName ?? '').trim();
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
      key: _fieldKey,
      onTap: widget.enabled ? _open : null,
      borderRadius: fieldRadius,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Supplier',
          border: fieldBorder,
          enabledBorder: fieldBorder,
          focusedBorder: fieldBorder,
          disabledBorder: fieldBorder,
          suffixIcon: _loading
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
  if (text.contains('admin_update_purchase_order')) {
    return 'Updating a purchase order is not set up yet. Run supabase/migrations/0038_admin_update_purchase_order.sql in the Supabase SQL editor.';
  }
  if (text.contains('new_order_id') || text.contains('purchase_orders.order_id')) {
    return 'Purchase order id is not set up yet. Run supabase/migrations/0036_purchase_order_external_id.sql in the Supabase SQL editor.';
  }
  if (text.contains('purchase_orders.status') || text.contains('new_status')) {
    return 'Purchase status is not set up yet. Run supabase/migrations/0035_purchase_order_status.sql in the Supabase SQL editor.';
  }
  if (text.contains('order_num') || text.contains('admin_set_purchase_order_number')) {
    return 'Order number is not set up yet. Run supabase/migrations/0034_purchase_order_number.sql in the Supabase SQL editor.';
  }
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
