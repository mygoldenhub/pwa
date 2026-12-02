import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pwa/components/app_modal.dart';
import 'package:pwa/models/xero_product.dart';
import 'package:pwa/services/xero_product_service.dart';
import 'package:pwa/theme.dart';

Future<void> showCheckStockDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const AppCenteredModalDialog(child: _CheckStockDialog()),
  );
}

class _CheckStockDialog extends StatefulWidget {
  const _CheckStockDialog();

  @override
  State<_CheckStockDialog> createState() => _CheckStockDialogState();
}

class _CheckStockDialogState extends State<_CheckStockDialog> {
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
  XeroProduct? _selected;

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
    if (_searching || _loadingMore || !_hasMore || _selected != null) return;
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
        _selected = null;
      });
      return;
    }
    setState(() => _selected = null);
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
    final hints = await XeroProductService.searchByNameOrCode(text, limit: _pageSize);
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
    final rows = await XeroProductService.searchByNameOrCode(text, limit: _pageSize, offset: offset);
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

  void _pick(XeroProduct product) {
    _debounce?.cancel();
    _searchGen++;
    setState(() {
      _selected = product;
      _hints = const [];
      _searching = false;
      _loadingMore = false;
      _hasMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final query = _controller.text.trim();
    final canBuy = _selected != null && (_selected!.quantityOnHand ?? 0) > 0;
    return AppModalSurface(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(Icons.inventory_2_outlined, color: cs.onPrimaryContainer),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: Text('Check stock', style: theme.textTheme.titleLarge?.semiBold)),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close, color: cs.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Type a product name or code, then choose a product.',
            style: theme.textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: _onChanged,
            decoration: InputDecoration(
              labelText: 'Product name or code',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : null,
              border: const OutlineInputBorder(),
            ),
          ),
          if (_selected != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _ResultCard(
              icon: canBuy ? Icons.check_circle_outline : Icons.cancel_outlined,
              iconColor: canBuy ? cs.primary : cs.error,
              title: _selected!.name,
              subtitle: (_selected!.code ?? '').trim().isEmpty ? null : 'Code: ${_selected!.code}',
              stock: _selected!.stockLabel,
              status: canBuy ? 'Can buy' : 'Cannot buy',
            ),
          ] else if (query.isNotEmpty && !_searching && _hints.isEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'No products match that name or code.',
              style: theme.textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
            ),
          ] else if (_hints.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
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
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  final product = _hints[index];
                  final code = (product.code ?? '').trim();
                  return _HintTile(
                    name: product.name,
                    code: code.isEmpty ? null : code,
                    onTap: () => _pick(product),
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

class _HintTile extends StatelessWidget {
  final String name;
  final String? code;
  final VoidCallback onTap;

  const _HintTile({required this.name, required this.code, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: theme.textTheme.bodyLarge?.semiBold),
              if (code != null)
                Text(code!, style: theme.textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String stock;
  final String status;

  const _ResultCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.stock,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: AppSpacing.paddingLg,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: cs.outline.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 32),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium?.semiBold),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: theme.textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
                ],
                const SizedBox(height: 2),
                Text(status, style: theme.textTheme.bodyMedium?.withColor(iconColor).semiBold),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('Available', style: theme.textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
              Text(stock, style: theme.textTheme.headlineSmall?.semiBold),
            ],
          ),
        ],
      ),
    );
  }
}
