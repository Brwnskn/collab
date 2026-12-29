import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import 'api.dart';

/// The plan's name in the app stores. Every store has to use this one.
const planProduct = String.fromEnvironment('STORE_PRODUCT', defaultValue: 'collabrater_monthly');

/// How a purchase is going, for the words on the screen.
enum PayNews { none, busy, paid, waiting, stopped, failed, inUse, nothing, notOpen, alreadyPaid }

/// Something the store told us: bought (also when restored), waiting, stopped or failed.
class Sale {
  const Sale(this.state, {this.proof = '', this.done});
  final String state;
  final String proof;

  /// Tells the store that the purchase arrived. Called only after our server has it.
  final Future<void> Function()? done;
}

/// The device's own app store.
abstract class Shop {
  /// google or apple, as our server calls them.
  String get store;
  Stream<Sale> get sales;

  /// The price as the store writes it, or null when the store or the plan is not there.
  Future<String?> price();

  /// Opens the store's own payment window. [owner] ties the purchase to this account.
  Future<bool> buy(String owner);
  Future<void> restore();

  /// Names purchases again that never reached our server, without asking the user anything.
  Future<void> catchUp();
}

/// Google Play, and Apple's App Store.
class DeviceShop implements Shop {
  static bool get here => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  final _shop = InAppPurchase.instance;
  ProductDetails? _plan;

  @override
  String get store => Platform.isAndroid ? 'google' : 'apple';

  @override
  late final Stream<Sale> sales = _shop.purchaseStream.expand((all) => all).where((p) => p.productID == planProduct).map((p) => switch (p.status) {
        PurchaseStatus.pending => const Sale('waiting'),
        PurchaseStatus.canceled => const Sale('stopped'),
        PurchaseStatus.error => Sale('failed', done: () => _finish(p)),
        PurchaseStatus.purchased || PurchaseStatus.restored => Sale('bought',
            // Apple's server wants the purchase's number, Google's the long proof.
            proof: Platform.isAndroid ? p.verificationData.serverVerificationData : p.purchaseID ?? '',
            done: () => _finish(p)),
      });

  Future<void> _finish(PurchaseDetails p) async {
    if (p.pendingCompletePurchase) await _shop.completePurchase(p);
  }

  @override
  Future<String?> price() async {
    if (!await _shop.isAvailable()) return null;
    final found = await _shop.queryProductDetails({planProduct});
    _plan = found.productDetails.where((d) => d.id == planProduct).firstOrNull;
    return _plan?.price;
  }

  @override
  Future<bool> buy(String owner) async {
    if (_plan == null && await price() == null) return false;
    return _shop.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: _plan!, applicationUserName: owner));
  }

  @override
  Future<void> restore() => _shop.restorePurchases();

  // Apple names unfinished purchases by itself, and asking there would open its password window.
  @override
  Future<void> catchUp() async {
    if (Platform.isAndroid && await _shop.isAvailable()) await _shop.restorePurchases();
  }
}

/// Buying the paid plan. Phones and Macs use their own app store. Windows and Linux open the payment page on the website.
/// The plan opens only when our server says so, after it has asked the store.
class Pay extends ChangeNotifier {
  Pay(this.api, this.token, {required this.onPaid, this.shop, this.openPage, this.patience = const Duration(seconds: 8)}) {
    _heard = shop?.sales.listen(_sale, onError: (Object _) => _tell(PayNews.failed));
  }
  final Api api;
  final String? Function() token;

  /// Fetches the account again, so the paid plan opens at once.
  final Future<void> Function() onPaid;
  final Shop? shop;
  final void Function(String url)? openPage;

  /// How long to wait for the store to name old purchases.
  final Duration patience;
  StreamSubscription<Sale>? _heard;
  PayNews news = PayNews.none;

  /// False until the user taps something here, so old purchases never bring up words by themselves.
  bool _asked = false;

  /// The store's own price. Null until it is known.
  String? price;

  void _tell(PayNews n) {
    news = n;
    if (!_gone) notifyListeners();
  }

  /// At the start: brings in a purchase that was paid but never reached our server, for example because the phone went off.
  Future<void> catchUp() async {
    try {
      await shop?.catchUp();
    } catch (_) {
      // No store on this device.
    }
  }

  bool _gone = false;
  @override
  void dispose() {
    _gone = true;
    _heard?.cancel();
    super.dispose();
  }

  static PayNews _why(ApiError e) => switch (e.name) {
        'already_paid' => PayNews.alreadyPaid,
        'store_not_connected' || 'payment_not_connected' => PayNews.notOpen,
        'purchase_in_use' => PayNews.inUse,
        _ => PayNews.failed,
      };

  Future<void> lookUpPrice() async {
    try {
      price = await shop?.price();
      if (!_gone) notifyListeners();
    } catch (_) {
      // The usual price stays on the screen. The store shows its own before anyone pays.
    }
  }

  Future<void> buy() async {
    final who = token();
    if (who == null || news == PayNews.busy) return;
    _asked = true;
    _tell(PayNews.busy);
    try {
      final s = shop;
      if (s == null) {
        openPage?.call(await api.checkout(who));
        return _tell(PayNews.waiting);
      }
      final owner = await api.storeStart(who, s.store);
      if (!await s.buy(owner)) _tell(PayNews.notOpen);
    } on ApiError catch (e) {
      _tell(_why(e));
    } catch (_) {
      _tell(PayNews.failed);
    }
  }

  /// Brings back a plan bought on another device or before the app was installed again.
  Future<void> restore() async {
    final who = token(), s = shop;
    if (who == null || news == PayNews.busy) return;
    _asked = true;
    _tell(PayNews.busy);
    try {
      if (s != null) await s.restore();
      // The store says nothing at all when there is nothing.
      if (s != null) await Future<void>.delayed(patience);
      if (news == PayNews.busy) {
        await onPaid();
        _tell(PayNews.nothing);
      }
    } on ApiError catch (e) {
      _tell(_why(e));
    } catch (_) {
      _tell(PayNews.failed);
    }
  }

  Future<void> _sale(Sale sale) async {
    final quiet = !_asked;
    switch (sale.state) {
      case 'waiting':
        return _tell(PayNews.waiting);
      case 'stopped':
        return _tell(PayNews.stopped);
      case 'failed':
        await sale.done?.call();
        return _tell(PayNews.failed);
    }
    final who = token();
    // Nobody is signed in yet. The store names the purchase again at the next start.
    if (who == null) return;
    final bool open;
    try {
      open = await api.storeBuy(who, shop!.store, sale.proof);
    } on ApiError catch (e) {
      if (quiet) return;
      // When it was paid for but could not be checked now, it is left open. The store names it again, so nothing is lost.
      return _tell(switch (e.name) {
        'purchase_in_use' => PayNews.inUse,
        'purchase_not_valid' => PayNews.failed,
        _ => PayNews.waiting,
      });
    }
    try {
      await sale.done?.call();
      await onPaid();
    } catch (_) {
      // The server has it. The next start shows it too.
    }
    // An old purchase that has run out opens nothing.
    if (open || !quiet) _tell(open ? PayNews.paid : PayNews.nothing);
  }
}
