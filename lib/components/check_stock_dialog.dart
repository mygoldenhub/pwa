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
  final _controller = TextEditingController();
  bool _searching = false;
  bool _emptyWarning = false;
  XeroProduct? _product;
  bool _missed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _controller.text.trim();
    if (_searching) return;
    if (text.isEmpty) {
      setState(() {
        _emptyWarning = true;
        _product = null;
        _missed = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _emptyWarning = false;
      _product = null;
      _missed = false;
    });
    final product = await XeroProductService.findByExactNameOrCode(text);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _product = product;
      _missed = product == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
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
            'Enter the full product name or the product code.',
            style: theme.textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _controller,
            enabled: !_searching,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              if (_emptyWarning) setState(() => _emptyWarning = false);
            },
            onSubmitted: (_) => _check(),
            decoration: InputDecoration(
              labelText: 'Product name or code',
              prefixIcon: const Icon(Icons.search),
              errorText: _emptyWarning ? 'Enter a product name or code.' : null,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            onPressed: _searching ? null : _check,
            icon: _searching
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.search),
            label: Text(_searching ? 'Searching…' : 'Check Stock Levels'),
          ),
          if (_product != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _ResultCard(
              icon: (_product!.quantityOnHand ?? 0) > 0 ? Icons.check_circle_outline : Icons.cancel_outlined,
              iconColor: (_product!.quantityOnHand ?? 0) > 0 ? cs.primary : cs.error,
              title: _product!.name,
              subtitle: (_product!.code ?? '').trim().isEmpty ? null : 'Code: ${_product!.code}',
              stock: _product!.stockLabel,
            ),
          ] else if (_missed) ...[
            const SizedBox(height: AppSpacing.lg),
            _ResultCard(
              icon: Icons.search_off,
              iconColor: cs.error,
              title: 'No product found',
              subtitle: 'Check the full name or code and try again.',
            ),
          ],
        ],
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String? stock;

  const _ResultCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.stock,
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
          Icon(icon, color: iconColor, size: 28),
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
              ],
            ),
          ),
          if (stock != null) ...[
            const SizedBox(width: AppSpacing.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('Available', style: theme.textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
                Text(stock!, style: theme.textTheme.headlineSmall?.semiBold),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
