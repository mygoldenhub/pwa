import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pwa/nav.dart';
import 'package:pwa/services/admin_dashboard_service.dart';
import 'package:pwa/supabase/supabase_config.dart';
import 'package:pwa/utils/app_time.dart';

/// Admin-dashboard bell for low-stock notices created when an invoice leaves on-hand stock
/// at or below the product's stock level.
class StockAlertButton extends StatefulWidget {
  const StockAlertButton({super.key});

  @override
  State<StockAlertButton> createState() => _StockAlertButtonState();
}

class _StockAlertButtonState extends State<StockAlertButton> {
  final MenuController _menu = MenuController();
  List<StockAlert> _alerts = const [];
  int _unread = 0;
  int _total = 0;
  bool _loading = true;
  StreamSubscription? _changes;

  @override
  void initState() {
    super.initState();
    _reload();
    _changes = SupabaseConfig.client
        .from('stock_alerts')
        .stream(primaryKey: const ['id'])
        .listen((_) => _reload(), onError: (Object e) {
      debugPrint('Stock alerts stream failed: $e');
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final result = await AdminDashboardService.listStockAlerts();
      if (!mounted) return;
      setState(() {
        _alerts = result.rows;
        _unread = result.unread;
        _total = result.total;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Stock alerts failed: $e');
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _open() async {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    _menu.open();
    if (_unread == 0) return;
    try {
      await AdminDashboardService.markStockAlertsRead();
      if (!mounted) return;
      setState(() {
        _unread = 0;
        _alerts = [
          for (final alert in _alerts)
            StockAlert(id: alert.id, message: alert.message, createdAt: alert.createdAt, isRead: true),
        ];
      });
    } catch (e) {
      debugPrint('Mark stock alerts read failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MenuAnchor(
      controller: _menu,
      alignmentOffset: const Offset(0, 8),
      style: MenuStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
      menuChildren: [
        _StockAlertPanel(
          alerts: _alerts,
          total: _total,
          loading: _loading,
          onShowMore: () {
            _menu.close();
            context.push(AppRoutes.stockAlerts);
          },
        ),
      ],
      builder: (context, controller, _) {
        return IconButton(
          tooltip: _unread > 0 ? 'Stock alerts, $_unread unread' : 'Stock alerts',
          onPressed: _open,
          icon: Badge(
            isLabelVisible: _unread > 0,
            backgroundColor: cs.error,
            label: Text(_unread > 9 ? '9+' : '$_unread'),
            child: Icon(
              _unread > 0 ? Icons.notifications_active_outlined : Icons.notifications_none,
              size: 18,
            ),
          ),
        );
      },
    );
  }
}

class _StockAlertPanel extends StatelessWidget {
  final List<StockAlert> alerts;
  final int total;
  final bool loading;
  final VoidCallback onShowMore;

  const _StockAlertPanel({
    required this.alerts,
    required this.total,
    required this.loading,
    required this.onShowMore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: width < 380 ? width - 24 : 340,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stock alerts', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            if (loading && alerts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else if (alerts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No stock alerts.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < alerts.length; index++) ...[
                        if (index > 0) Divider(height: 16, color: cs.outline.withValues(alpha: 0.12)),
                        Text(alerts[index].message, style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 2),
                        Text(
                          AppTime.formatDateTime(alerts[index].createdAt),
                          style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            const Divider(height: 16),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: onShowMore,
                child: Text(total > alerts.length ? 'Show more ($total)' : 'Show more'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
