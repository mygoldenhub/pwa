import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pwa/app_state.dart';
import 'package:pwa/components/app_header.dart';
import 'package:pwa/components/credit_limit_alert.dart';
import 'package:pwa/components/app_modal.dart';
import 'package:pwa/components/new_invoice_sheet.dart';
import 'package:pwa/components/xero_product_name_picker.dart';
import 'package:pwa/components/quantity_input.dart';
import 'package:pwa/models/cart_item.dart';
import 'package:pwa/models/xero_product.dart';
import 'package:pwa/nav.dart';
import 'package:pwa/services/cart_service.dart';
import 'package:pwa/services/credit_service.dart';
import 'package:pwa/services/invoice_webhook_service.dart';
import 'package:pwa/services/pending_invoice_payment_storage.dart';
import 'package:pwa/services/pending_invoice_storage.dart';
import 'package:pwa/services/stripe_checkout_service.dart';
import 'package:pwa/services/xero_product_service.dart';
import 'package:pwa/theme.dart';
import 'package:url_launcher/url_launcher.dart';

class ProductsPage extends StatefulWidget {
  final AppState appState;
  const ProductsPage({super.key, required this.appState});

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

enum _ScanChoice { barcode, productName }

class _ScanChoiceSheet extends StatelessWidget {
  const _ScanChoiceSheet();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppModalSurface(
      // Scrolls instead of overflowing when the window is very short.
      child: SingleChildScrollView(
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Add item', style: Theme.of(context).textTheme.titleLarge?.semiBold),
          const SizedBox(height: AppSpacing.xs),
          Text('Choose how you want to add an item.', style: Theme.of(context).textTheme.bodyMedium?.withColor(cs.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.lg),
          _ScanChoiceTile(
            icon: Icons.qr_code_scanner,
            title: 'Barcode mode',
            subtitle: 'Use your camera to scan a barcode.',
            onTap: () => Navigator.of(context).pop(_ScanChoice.barcode),
          ),
          const SizedBox(height: AppSpacing.md),
          _ScanChoiceTile(
            icon: Icons.text_fields,
            title: 'Product name mode',
            subtitle: 'Enter the item name manually.',
            onTap: () => Navigator.of(context).pop(_ScanChoice.productName),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        ),
      ),
    );
  }
}

class _ScanChoiceTile extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ScanChoiceTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  State<_ScanChoiceTile> createState() => _ScanChoiceTileState();
}

class _ScanChoiceTileState extends State<_ScanChoiceTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          padding: AppSpacing.paddingLg,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            color: _hovered ? cs.primaryContainer.withValues(alpha: 0.55) : cs.surface,
            border: Border.all(color: _hovered ? cs.primary.withValues(alpha: 0.35) : cs.outline.withValues(alpha: 0.12)),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(widget.icon, color: cs.onPrimaryContainer),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, style: Theme.of(context).textTheme.titleMedium?.semiBold),
                    const SizedBox(height: 2),
                    Text(widget.subtitle, style: Theme.of(context).textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Icon(Icons.chevron_right, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductsPageState extends State<ProductsPage> {
  String _query = '';
  bool _handledRouteExtra = false;

  // Optimistic cart UI overrides so the summary updates instantly, without
  // waiting for the Supabase stream round-trip.
  final Map<String, int> _qtyOverrides = <String, int>{};
  final Set<String> _pendingRemovals = <String>{};

  // The cart branch stays mounted in the shell, so the stream can miss rows
  // that were added on another screen. Reload from the table whenever the
  // cart page becomes the current page.
  List<CartItem>? _cartItems;
  Object? _cartError;
  bool _cartReady = false;
  bool _cartLoading = true;
  bool _ignoreStream = false;
  StreamSubscription<List<CartItem>>? _cartSub;
  GoRouter? _router;
  String? _lastPath;
  int _cartLoad = 0;

  @override
  void initState() {
    super.initState();
    _cartSub = CartService.streamMyCart().listen((items) {
      if (!mounted || _ignoreStream) return;
      final load = _cartLoad;
      setState(() {
        if (load != _cartLoad || _ignoreStream) return;
        _cartItems = items;
        _cartReady = true;
        _cartError = null;
      });
    }, onError: (Object e) {
      debugPrint('ProductsPage(cart): stream error: $e');
      if (!mounted || _cartItems != null) return;
      setState(() {
        _cartError = e;
        _cartReady = true;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _router = GoRouter.of(context);
      _lastPath = _router!.state.uri.path;
      _router!.routerDelegate.addListener(_onRouter);
      if (_lastPath == AppRoutes.cart) _reloadCart();
    });
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRouter);
    _cartSub?.cancel();
    super.dispose();
  }

  void _onRouter() {
    if (!mounted) return;
    final path = GoRouter.of(context).state.uri.path;
    final openedCart = path == AppRoutes.cart && _lastPath != AppRoutes.cart;
    _lastPath = path;
    if (openedCart) _reloadCart();
  }

  Future<void> _reloadCart() async {
    final load = ++_cartLoad;
    _ignoreStream = true;
    if (mounted) setState(() => _cartLoading = true);
    try {
      final items = await CartService.listMyCart();
      if (!mounted || load != _cartLoad) return;
      setState(() {
        _cartItems = items;
        _cartReady = true;
        _cartLoading = false;
        _cartError = null;
        _qtyOverrides.clear();
        _pendingRemovals.clear();
      });
    } catch (e) {
      debugPrint('ProductsPage(cart): reload failed: $e');
      if (!mounted || load != _cartLoad) return;
      setState(() {
        _cartLoading = false;
        _cartReady = true;
        if (_cartItems == null) _cartError = e;
      });
    } finally {
      if (load == _cartLoad) _ignoreStream = false;
    }
  }

  void _showSavedNotification() {
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          showCloseIcon: true,
          margin: const EdgeInsets.all(AppSpacing.lg),
          content: Row(
            children: [
              Icon(Icons.check_circle_outline, color: cs.onInverseSurface),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('Product saved')),
            ],
          ),
        ),
      );
  }


  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    // Handle one-time route extras (e.g. ProductFormPage navigates back with
    // extra: {'product_saved': true}). We clear it via replace to prevent the
    // snackbar from reappearing on rebuilds / refresh.
    if (_handledRouteExtra) return;
    final extra = GoRouterState.of(context).extra;
    final isSaved = extra is Map && extra['product_saved'] == true;
    if (isSaved) {
      _handledRouteExtra = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showSavedNotification();
        context.replace(AppRoutes.cart);
      });
    }
  }

  Future<void> _openViaBarcode() async {
    await context.push(AppRoutes.barcodeScan);
  }

  Future<void> _openViaProductName() async {
    final selected = await showXeroProductNamePicker(context, initialQuery: _query.trim());
    if (!mounted || selected == null) return;
    context.push(AppRoutes.xeroProduct(selected.xeroItemId));
  }

  Future<void> _openScanChooser() async {
    final cs = Theme.of(context).colorScheme;
    final choice = await showGeneralDialog<_ScanChoice>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: cs.scrim.withValues(alpha: 0.52),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).pop(),
                child: const SizedBox.shrink(),
              ),
            ),
            const Center(child: AppCenteredModalDialog(child: _ScanChoiceSheet())),
          ],
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (!mounted || choice == null) return;
    switch (choice) {
      case _ScanChoice.barcode:
        await _openViaBarcode();
      case _ScanChoice.productName:
        await _openViaProductName();
    }
  }

  Future<void> _openNewInvoiceSheet({required int totalBudgetCents, required List<CartItem> cartItems}) async {
    final termDays = await NewInvoiceSheet.loadTermDays();
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    final draft = await showDialog<InvoiceDraft>(
      context: context,
      barrierDismissible: true,
      barrierColor: cs.scrim.withValues(alpha: 0.52),
      builder: (context) => AppCenteredModalDialog(
        child: AppModalSurface(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: NewInvoiceSheet(totalBudgetCents: totalBudgetCents, termDays: termDays),
        ),
      ),
    );
    if (!mounted || draft == null) return;

    // Requirement: Ask “Pay now?” immediately after the user taps Create,
    // without running the invoice-creation logic first.
    final payNow = await _confirmPayNow();
    if (!mounted) return;

    // If user closes the dialog (X or tap outside), do nothing.
    if (payNow == null) return;

    if (payNow) {
      await _startStripeCheckout(draft: draft, cartItems: cartItems);
      return;
    }

    await _createInvoice(draft: draft, cartItems: cartItems);
  }

  Future<bool?> _confirmPayNow() async {
    final cs = Theme.of(context).colorScheme;
    final choice = await showDialog<bool?>(
      context: context,
      barrierDismissible: true,
      barrierColor: cs.scrim.withValues(alpha: 0.52),
      builder: (context) => AppCenteredModalDialog(
        child: AppModalSurface(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(AppRadius.lg)),
                    child: Icon(Icons.payments_outlined, color: cs.onSecondaryContainer),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: Text('Pay now?', style: Theme.of(context).textTheme.titleLarge?.semiBold)),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(null),
                    icon: Icon(Icons.close, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Pay now or charge account please.',
                style: Theme.of(context).textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
              ),
              const SizedBox(height: AppSpacing.lg),
              // Same fixed size for both buttons and one shared font size for both
              // labels: shrink only as much as the longer label needs to fit on one line.
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = AppSpacing.md;
                  const hPad = 12.0, iconSize = 18.0, iconGap = 8.0, border = 2.0;
                  final baseStyle = Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 15);
                  final textScaler = MediaQuery.textScalerOf(context);
                  final labelWidth = (constraints.maxWidth - gap) / 2 - hPad * 2 - iconSize - iconGap - border;
                  final longest = TextPainter(
                    text: TextSpan(text: 'Account customer', style: baseStyle),
                    maxLines: 1,
                    textDirection: TextDirection.ltr,
                    textScaler: textScaler,
                  )..layout();
                  final baseSize = baseStyle.fontSize ?? 15;
                  final fontSize = longest.width <= labelWidth ? baseSize : baseSize * labelWidth / longest.width;
                  final labelStyle = baseStyle.copyWith(fontSize: fontSize);
                  const padding = EdgeInsets.symmetric(horizontal: hPad);

                  return SizedBox(
                    height: 52,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => Navigator.of(context).pop(true),
                            style: FilledButton.styleFrom(padding: padding),
                            icon: Icon(Icons.lock_outline, size: iconSize, color: cs.onPrimary),
                            label: Text('Pay now', maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: labelStyle.copyWith(color: cs.onPrimary)),
                          ),
                        ),
                        const SizedBox(width: gap),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.of(context).pop(false),
                            style: OutlinedButton.styleFrom(padding: padding),
                            icon: Icon(Icons.schedule, size: iconSize, color: cs.onSurface),
                            label: Text('Account customer', maxLines: 1, softWrap: false, overflow: TextOverflow.clip, style: labelStyle.copyWith(color: cs.onSurface)),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    return choice;
  }

  Future<void> _launchCheckoutUrl(Uri url) async {
    try {
      final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!ok) throw 'Could not open Stripe Checkout.';
    } catch (e) {
      debugPrint('Failed to launch Stripe checkout URL: $e');
      rethrow;
    }
  }

  /// Pay now:
  /// 1) If credit_plan is below credit_used plus this charge, stop. No invoice is created.
  /// 2) Make creates the Xero invoice — its response carries the invoice id and the
  ///    customer's Xero discount %.
  /// 3) Stripe charges the discounted total + GST (exactly what Xero's invoice shows).
  /// 4) After payment, the success page posts the saved payload (with `invoice_id`) to Make to
  ///    mark that invoice paid — the same flow as paying an existing invoice.
  /// If the customer cancels Stripe, the invoice stays unpaid on their Invoice page.
  Future<void> _startStripeCheckout({required InvoiceDraft draft, required List<CartItem> cartItems}) async {
    final cs = Theme.of(context).colorScheme;
    final contactId = widget.appState.auth.currentUser?.xeroAccountId?.trim() ?? '';
    if (contactId.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Missing Xero contactID. Please set users.xero_account_id first.')),
        );
      return;
    }

    // Decide before Make. Creating the invoice first would leave it behind when the limit is full.
    try {
      final credit = await CreditService.loadMine();
      final estimated = StripeCheckoutService.buildDiscountedCartLineItems(
        cartItems: cartItems,
      );
      if (!CreditService.covers(plan: credit.plan, used: credit.used, payCents: CreditService.totalCents(estimated))) {
        if (!mounted) return;
        await showCreditLimitAlert(context);
        return;
      }
    } catch (e) {
      debugPrint('Pay now: credit check failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            showCloseIcon: true,
            margin: const EdgeInsets.all(AppSpacing.lg),
            content: Text('Could not check your credit plan: $e'),
          ),
        );
      return;
    }

    if (!mounted) return;
    // Small blocking progress dialog.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: cs.scrim.withValues(alpha: 0.52),
      builder: (context) => const AppCenteredModalDialog(
        child: AppModalSurface(
          child: Row(
            children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              SizedBox(width: AppSpacing.md),
              Expanded(child: Text('Opening Stripe Checkout…')),
            ],
          ),
        ),
      ),
    );

    try {
      // 1) Create the invoice in Xero (via Make) to learn the invoice id + discount.
      final uniqueIds = cartItems.map((c) => c.xeroItemId).where((s) => s.trim().isNotEmpty).toSet().toList();
      final products = await Future.wait(uniqueIds.map(XeroProductService.getByXeroItemId));
      final productsById = <String, XeroProduct?>{
        for (var i = 0; i < uniqueIds.length; i++) uniqueIds[i]: products[i],
      };
      final createPayload = InvoiceWebhookService.buildCreateInvoicePayload(
        draft: draft,
        cartItems: cartItems,
        productsByItemId: productsById,
        contactId: contactId,
      );
      final created = await InvoiceWebhookService.submitInvoicePayload(createPayload);
      final invoiceId = created.invoiceId?.trim() ?? '';
      if (invoiceId.isEmpty) {
        throw Exception('Invoice was created, but no invoice id was returned from the webhook.');
      }
      final discount = created.discountPercent;
      debugPrint('Pay now: created invoice=$invoiceId discount=$discount');
      await _reduceStockForCreatedInvoice(cartItems);

      final lineItems = StripeCheckoutService.buildDiscountedCartLineItems(
        cartItems: cartItems,
        discountPercent: discount,
      );
      final payCents = CreditService.totalCents(lineItems);

      // Save the "mark paid" payload for after Stripe; drop any old cart-flow payload so the
      // success page can't create a second invoice.
      await PendingInvoiceStorage.clear();
      await PendingInvoicePaymentStorage.save({
        ...createPayload,
        'invoice_id': invoiceId,
        // Local only — the success page removes these before posting to Make.
        if (discount != null) PendingInvoicePaymentStorage.discountKey: discount,
        PendingInvoicePaymentStorage.payAmountKey: payCents / 100.0,
      });

      // The invoice now holds the cart's items.
      try {
        await CartService.clearMyCart();
      } catch (e) {
        debugPrint('Pay now: failed to clear cart after invoice creation: $e');
      }

      // Tell the customer the invoice exists, so they know they can pay it later.
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              behavior: SnackBarBehavior.floating,
              showCloseIcon: true,
              duration: Duration(seconds: 10),
              margin: EdgeInsets.all(AppSpacing.lg),
              content: Text(
                "Your invoice has been created. If you don't pay now, "
                'you can pay it later from your Invoice page.',
              ),
            ),
          );
      }

      // Stripe: discounted lines + GST, matching the Xero invoice total.
      final checkoutUrl = await StripeCheckoutService.createHostedCheckoutUrl(
        currency: draft.currencyCode,
        reference: draft.reference,
        invoiceId: invoiceId,
        lineItems: lineItems,
        customerEmail: widget.appState.auth.currentUser?.email,
      );

      if (!mounted) return;
      context.pop(); // close loading
      await _launchCheckoutUrl(checkoutUrl);
    } catch (e) {
      debugPrint('_startStripeCheckout failed: $e');
      if (mounted) {
        context.pop(); // close loading
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              showCloseIcon: true,
              margin: const EdgeInsets.all(AppSpacing.lg),
              content: Text('Failed to start Stripe Checkout: ${e.toString()}'),
            ),
          );
      }
    }
  }

  Future<void> _reduceStockForCreatedInvoice(List<CartItem> cartItems) async {
    final lines = [
      for (final item in cartItems)
        if (item.xeroItemId.trim().isNotEmpty && item.quantity > 0)
          {'item_id': item.xeroItemId.trim(), 'quantity': item.quantity},
    ];
    try {
      await XeroProductService.applyPaidStock(lines);
    } catch (e) {
      debugPrint('Invoice created, but stock update failed: $e');
    }
  }

  Future<void> _createInvoice({required InvoiceDraft draft, required List<CartItem> cartItems}) async {
    final cs = Theme.of(context).colorScheme;
    final contactId = widget.appState.auth.currentUser?.xeroAccountId?.trim() ?? '';
    if (contactId.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Missing Xero contactID. Please set users.xero_account_id first.')),
        );
      return;
    }

    // Show a small blocking progress dialog.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: cs.scrim.withValues(alpha: 0.52),
      builder: (context) => const AppCenteredModalDialog(
        child: AppModalSurface(
          child: Row(
            children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              SizedBox(width: AppSpacing.md),
              Expanded(child: Text('Creating invoice…')),
            ],
          ),
        ),
      ),
    );

    try {
      // Enrich cart items with product details (account code, tax code, description, etc.).
      final uniqueIds = cartItems.map((c) => c.xeroItemId).where((s) => s.trim().isNotEmpty).toSet().toList();
      final products = await Future.wait(uniqueIds.map(XeroProductService.getByXeroItemId));
      final map = <String, XeroProduct?>{};
      for (var i = 0; i < uniqueIds.length; i++) {
        map[uniqueIds[i]] = products[i];
      }

      final result = await InvoiceWebhookService.createInvoice(
        draft: draft,
        cartItems: cartItems,
        productsByItemId: map,
        contactId: contactId,
      );
      final createdInvoiceId = result.invoiceId?.trim() ?? '';
      if (createdInvoiceId.isNotEmpty) {
        await _reduceStockForCreatedInvoice(cartItems);
      }

      if (!mounted) return;
      context.pop(); // close loading

      // Webhook succeeded. Clear the customer's cart before going to Invoice Draft.
      try {
        await CartService.clearMyCart();
      } catch (e) {
        debugPrint('Failed to clear cart after invoice creation: $e');
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                behavior: SnackBarBehavior.floating,
                showCloseIcon: true,
                margin: const EdgeInsets.all(AppSpacing.lg),
                content: const Text('Invoice created, but failed to clear your cart. Please refresh and try again.'),
              ),
            );
        }
      }

      // Navigate to a success page (after webhook success + cart clear).
      debugPrint('--------createdInvoiceId--------');
      debugPrint('id=$createdInvoiceId discount=${result.discountPercent} body=${result.body}');
      debugPrint('--------createdInvoiceId--------');
      if (createdInvoiceId.isEmpty) {
        throw Exception('Invoice was created, but no invoice id was returned from the webhook.');
      }
      context.go(AppRoutes.invoiceSuccess(createdInvoiceId, discount: result.discountPercent));
    } catch (e) {
      if (!mounted) return;
      context.pop(); // close loading
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            showCloseIcon: true,
            margin: const EdgeInsets.all(AppSpacing.lg),
            content: Text(e.toString()),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppImpactHeader(
        title: 'Cart',
        actions: [
          AppHeaderActions(
            auth: widget.appState.auth,
            isAdmin: () => widget.appState.auth.isAdmin,
            onAdmin: () => context.go(AppRoutes.admin),
            onAdd: _openScanChooser,
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: AppSpacing.paddingLg,
          child: Column(
            children: [
              Expanded(
                child: Builder(
                  builder: (context) {
                    if (_cartLoading || (!_cartReady && _cartItems == null)) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (_cartError != null && _cartItems == null) {
                      return _EmptyState(
                        title: 'Couldn\'t load cart',
                        subtitle: 'Please try again. If this keeps happening, check your Supabase RLS policies.',
                        onPrimaryAction: _openScanChooser,
                      );
                    }

                    final rawItems = _cartItems ?? <CartItem>[];

                    // If the stream has removed items we optimistically hid, drop them from the pending set.
                    final rawIds = rawItems.map((e) => e.id).toSet();
                    _pendingRemovals.removeWhere((id) => !rawIds.contains(id));

                    final itemsForList = rawItems
                        .map((i) => _qtyOverrides.containsKey(i.id) ? i.copyWith(quantity: _qtyOverrides[i.id]) : i)
                        .toList();

                    // Exclude pending removals from totals, so summary updates instantly.
                    final itemsForSummary = itemsForList.where((i) => !_pendingRemovals.contains(i.id)).toList();

                    // If the stream has caught up, clear redundant overrides.
                    for (final i in rawItems) {
                      final o = _qtyOverrides[i.id];
                      if (o != null && o == i.quantity) {
                        _qtyOverrides.remove(i.id);
                      }
                    }

                    final visibleItems = itemsForList.where((i) => !_pendingRemovals.contains(i.id)).toList();
                    if (visibleItems.isEmpty) {
                      return _EmptyState(
                        title: 'Your cart is empty',
                        subtitle: 'Scan a barcode to add items.',
                        onPrimaryAction: _openScanChooser,
                      );
                    }

                    final subtotalCents = itemsForSummary.fold<int>(0, (sum, i) => sum + (i.unitPriceCents ?? 0) * i.quantity);
                    final subtotal = (subtotalCents / 100).toStringAsFixed(2);
                    final totalUnits = itemsForSummary.fold<int>(0, (sum, i) => sum + i.quantity);

                    return LayoutBuilder(
                      builder: (context, constraints) => Column(
                      children: [
                        // On very short viewports (e.g. landscape phone with the keyboard open
                        // while editing a quantity) the summary card scrolls on its own instead
                        // of overflowing; the widget tree stays identical so focus is kept.
                        ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.6),
                          child: SingleChildScrollView(
                            child: _CartSummaryCard(
                              subtotal: subtotal,
                              distinctCount: itemsForSummary.length,
                              unitCount: totalUnits,
                              onCheckout: itemsForSummary.isEmpty ? null : () => _openNewInvoiceSheet(totalBudgetCents: subtotalCents, cartItems: itemsForSummary),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Expanded(
                          child: _CartList(
                            items: itemsForList,
                            isDeleting: (id) => _pendingRemovals.contains(id),
                            onSetQty: (item, newQty) async {
                              final q = newQty.clamp(1, 999);
                              if (_pendingRemovals.contains(item.id)) return;
                              if (q == item.quantity) return;

                              final prev = item.quantity;
                              setState(() => _qtyOverrides[item.id] = q);
                              try {
                                await CartService.updateQuantity(cartItemId: item.id, quantity: q);
                              } catch (e) {
                                debugPrint('ProductsPage(cart): update qty failed: $e');
                                if (!mounted) return;
                                setState(() {
                                  if (prev == (rawItems.firstWhere((r) => r.id == item.id, orElse: () => item).quantity)) {
                                    _qtyOverrides.remove(item.id);
                                  } else {
                                    _qtyOverrides[item.id] = prev;
                                  }
                                });
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Failed to update quantity.')),
                                );
                              }
                            },
                            onDelete: (item) async {
                              if (_pendingRemovals.contains(item.id)) return;
                              setState(() => _pendingRemovals.add(item.id));
                              try {
                                await CartService.deleteItem(cartItemId: item.id);
                                // Keep the item hidden until the stream confirms removal.
                                if (!mounted) return;
                                setState(() => _qtyOverrides.remove(item.id));
                              } catch (e) {
                                debugPrint('ProductsPage(cart): delete failed: $e');
                                if (!mounted) return;
                                setState(() => _pendingRemovals.remove(item.id));
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Failed to remove item.')),
                                );
                              }
                            },
                          )
                        ),
                      ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

}

class _CartSummaryCard extends StatelessWidget {
  final String subtotal;
  final int distinctCount;
  final int unitCount;
  final VoidCallback? onCheckout;
  const _CartSummaryCard({required this.subtotal, required this.distinctCount, required this.unitCount, required this.onCheckout});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: AppSpacing.paddingLg,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(Icons.shopping_cart, color: cs.onPrimaryContainer),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Cart summary', style: Theme.of(context).textTheme.titleMedium?.semiBold),
                    const SizedBox(height: 2),
                    Text(
                      '$distinctCount product${distinctCount == 1 ? '' : 's'} · $unitCount unit${unitCount == 1 ? '' : 's'}',
                      style: Theme.of(context).textTheme.bodySmall?.withColor(cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('Subtotal', style: Theme.of(context).textTheme.bodySmall?.withColor(cs.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text('\$$subtotal', style: Theme.of(context).textTheme.titleLarge?.semiBold),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onCheckout,
              icon: Icon(Icons.payments_outlined, color: cs.onPrimary),
              label: Text('Checkout', style: TextStyle(color: cs.onPrimary)),
              style: FilledButton.styleFrom(
                backgroundColor: cs.primary,
                disabledBackgroundColor: cs.primary.withValues(alpha: 0.35),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CartList extends StatelessWidget {
  final List<CartItem> items;
  final bool Function(String cartItemId) isDeleting;
  final Future<void> Function(CartItem item, int newQty) onSetQty;
  final Future<void> Function(CartItem item) onDelete;

  const _CartList({required this.items, required this.isDeleting, required this.onSetQty, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: items.length,
      separatorBuilder: (context, index) => const SizedBox(height: AppSpacing.md),
      itemBuilder: (context, index) => _CartItemCard(
        item: items[index],
        isDeleting: isDeleting(items[index].id),
        onSetQty: (q) => onSetQty(items[index], q),
        onDelete: () => onDelete(items[index]),
      ),
    );
  }
}

class _CartItemCard extends StatefulWidget {
  final CartItem item;
  final bool isDeleting;
  final Future<void> Function(int newQty) onSetQty;
  final Future<void> Function() onDelete;
  const _CartItemCard({required this.item, required this.isDeleting, required this.onSetQty, required this.onDelete});

  @override
  State<_CartItemCard> createState() => _CartItemCardState();
}

class _CartItemCardState extends State<_CartItemCard> {
  bool _updating = false;
  Future<void> _setQty(int newQty) async {
    if (_updating || widget.isDeleting) return;
    final q = newQty.clamp(1, 999);
    if (q == widget.item.quantity) return;
    setState(() => _updating = true);
    try {
      await widget.onSetQty(q);
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _delete() async {
    if (widget.isDeleting) return;
    await widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final priceCents = widget.item.unitPriceCents ?? 0;
    final price = (priceCents / 100).toStringAsFixed(2);
    final qty = widget.item.quantity;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: widget.isDeleting ? 0.0 : 1.0,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: widget.isDeleting
            ? const SizedBox.shrink()
            : AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: AppSpacing.paddingLg,
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Avoid IntrinsicHeight + Expanded (can cause under-measured height and bottom overflows).
                    // We still keep the 50/50 split so controls never crowd out product info.
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 1,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.item.productName,
                                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 18),
                                maxLines: 3,
                                softWrap: true,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                (widget.item.productCode == null || widget.item.productCode!.trim().isEmpty)
                                    ? 'SKU: —'
                                    : 'SKU: ${widget.item.productCode}',
                                style: tt.bodyMedium?.withColor(cs.onSurfaceVariant),
                                maxLines: 2,
                                softWrap: true,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '\$$price',
                                  style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          flex: 1,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Align(
                                alignment: Alignment.topRight,
                                child: _QtyStepper(
                                  value: qty,
                                  isLoading: _updating,
                                  onCommitted: _setQty,
                                ),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: Alignment.bottomRight,
                                child: IconButton(
                                  tooltip: 'Remove',
                                  onPressed: (_updating || widget.isDeleting) ? null : _delete,
                                  style: IconButton.styleFrom(
                                    backgroundColor: cs.surface,
                                    foregroundColor: cs.error,
                                    splashFactory: NoSplash.splashFactory,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                                  ),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
      ),
    );
  }
}

class _QtyStepper extends StatelessWidget {
  final int value;
  final bool isLoading;
  final ValueChanged<int> onCommitted;

  const _QtyStepper({
    required this.value,
    required this.isLoading,
    required this.onCommitted,
  });

  @override
  Widget build(BuildContext context) {
    // The cart card splits space 50/50; on very small screens that can get tight.
    // Scale down prevents RenderFlex overflow while keeping the same visual style.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: QuantityInput(
        value: value,
        min: 1,
        max: 999,
        enabled: true,
        isLoading: isLoading,
        compact: true,
        commitWhileTyping: false,
        onCommitted: onCommitted,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onPrimaryAction;

  const _EmptyState({required this.title, required this.subtitle, required this.onPrimaryAction});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Centered when it fits; scrolls instead of overflowing on short viewports.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight, minWidth: constraints.maxWidth),
          child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Container(
          padding: AppSpacing.paddingXl,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.xl),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.surface, cs.surfaceContainerHighest],
            ),
            border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
                child: Icon(Icons.add_box_outlined, color: cs.onPrimaryContainer),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(title, style: Theme.of(context).textTheme.titleLarge?.semiBold),
              const SizedBox(height: AppSpacing.xs),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.withColor(cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: onPrimaryAction,
                icon: Icon(Icons.add, color: cs.onPrimary),
                label: Text('Add product', style: TextStyle(color: cs.onPrimary)),
              ),
            ],
          ),
        ),
      ),
          ),
        ),
      ),
    );
  }
}
