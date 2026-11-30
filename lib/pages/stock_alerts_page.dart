import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pwa/nav.dart';
import 'package:pwa/services/admin_dashboard_service.dart';
import 'package:pwa/utils/app_time.dart';

/// Every stock alert, newest first, paged like the other admin tables.
class StockAlertsPage extends StatefulWidget {
  const StockAlertsPage({super.key});

  @override
  State<StockAlertsPage> createState() => _StockAlertsPageState();
}

class _StockAlertsPageState extends State<StockAlertsPage> {
  static const int _pageSize = AdminDashboardService.pageSize;

  List<StockAlert> _alerts = const [];
  int _total = 0;
  int _page = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await AdminDashboardService.listStockAlertsPage(page: _page);
      if (!mounted) return;
      final pageCount = result.total == 0 ? 1 : (result.total + _pageSize - 1) ~/ _pageSize;
      if (_page > pageCount - 1) {
        setState(() => _page = pageCount - 1);
        await _load();
        return;
      }
      setState(() {
        _alerts = result.rows;
        _total = result.total;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Stock alerts page failed: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final pageCount = _total == 0 ? 1 : (_total + _pageSize - 1) ~/ _pageSize;
    final start = _total == 0 ? 0 : _page * _pageSize + 1;
    final end = _total == 0 ? 0 : (start + _alerts.length - 1).clamp(start, _total);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F4),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: cs.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      onPressed: () => context.go(AppRoutes.admin),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text('Stock alerts', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: cs.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _loading ? 'Loading…' : '$_total records',
                          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        if (_error != null)
                          Text(_error!, style: theme.textTheme.bodyMedium?.copyWith(color: cs.error))
                        else
                          Expanded(
                            child: _loading
                                ? const Center(child: CircularProgressIndicator())
                                : _alerts.isEmpty
                                    ? Center(
                                        child: Text(
                                          'No stock alerts.',
                                          style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                                        ),
                                      )
                                    : ListView.separated(
                                        itemCount: _alerts.length,
                                        separatorBuilder: (_, __) => Divider(height: 1, color: cs.outline.withValues(alpha: 0.12)),
                                        itemBuilder: (context, index) {
                                          final alert = _alerts[index];
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(vertical: 14),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(alert.message, style: theme.textTheme.titleMedium),
                                                const SizedBox(height: 4),
                                                Text(
                                                  AppTime.formatDateTime(alert.createdAt),
                                                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                                ),
                                              ],
                                            ),
                                          );
                                        },
                                      ),
                          ),
                        if (!_loading && _error == null && _total > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Showing $start–$end of $_total',
                                  style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton(
                                      onPressed: _page > 0
                                          ? () {
                                              setState(() => _page -= 1);
                                              _load();
                                            }
                                          : null,
                                      child: const Text('Previous'),
                                    ),
                                    Text('${_page + 1} / $pageCount', style: theme.textTheme.bodyMedium),
                                    TextButton(
                                      onPressed: _page < pageCount - 1
                                          ? () {
                                              setState(() => _page += 1);
                                              _load();
                                            }
                                          : null,
                                      child: const Text('Next'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
