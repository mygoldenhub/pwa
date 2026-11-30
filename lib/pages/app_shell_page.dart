import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pwa/components/check_stock_dialog.dart';

class AppShellPage extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const AppShellPage({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        height: 80,
        backgroundColor: cs.surface,
        indicatorColor: cs.primaryContainer,
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.shopping_cart_outlined, color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.shopping_cart, color: cs.primary),
            label: 'Cart',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined, color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.receipt_long, color: cs.primary),
            label: 'Invoice',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline, color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.person, color: cs.primary),
            label: 'Account',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined, color: cs.onSurfaceVariant),
            selectedIcon: Icon(Icons.inventory_2, color: cs.primary),
            label: 'Check stock',
          ),
        ],
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          if (index == 3) {
            showCheckStockDialog(context);
            return;
          }
          navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex);
        },
      ),
    );
  }
}
