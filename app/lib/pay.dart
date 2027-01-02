import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:in_app_purchase/in_app_purchase.dart';

import 'api.dart';
import 'device.dart' show microsoftStore;

/// The plan's name in the app stores. Every store has to use this one.
const planProduct = String.fromEnvironment('STORE_PRODUCT', defaultValue: 'collabrater_monthly');

/// How a purchase is going, for the words on the screen.
enum PayNews { none, busy, paid, waiting, stopped, failed, inUse, nothing, notOpen, alreadyPaid, noPage, open }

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
  /// google, apple or microsoft, as our server calls them.
  String get store;
  Stream<Sale> get sales;

  /// The price as the store writes it, or null when the store or the plan is not there.
  Future<String?> price();

  /// Opens the store's own payment window. [owner] ties the purchase to this account.
  Future<bool> buy(String owner, {String ticket = ''});

  /// Names what was bought before, if anything.
  Future<void> restore({Future<({String owner, String ticket})> Function()? start});

  /// Names purchases again that never reached our server, without asking the user anything.
  Future<void> catchUp({Future<({String owner, String ticket})> Function()? start});
}

typedef Start = Future<({String owner, String ticket})> Function();

/// Google Play, and Apple's App Store.
class DeviceShop implements Shop {
  static bool get here => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  final _shop = InAppPurchase.instance;
  ProductDetails? _plan;

  @override
  String get store => Platform.isAndroid ? 'google' : 'apple';

  @override
  late final Stream<Sale> sales = _shop.purchaseStream.expand((all) => all).where((p) => p.productID == planProduct).map((p) => switch (p.status) {
        // Google's proof is there already, so our server can ask Google until it is paid or called off.
        PurchaseStatus.pending => Sale('waiting', proof: Platform.isAndroid ? p.verificationData.serverVerificationData : ''),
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
  Future<bool> buy(String owner, {String ticket = ''}) async {
    if (_plan == null && await price() == null) return false;
    return _shop.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: _plan!, applicationUserName: owner));
  }

  @override
  Future<void> restore({Start? start}) => _shop.restorePurchases();

  // Apple names unfinished purchases by itself, and asking there would open its password window.
  @override
  Future<void> catchUp({Start? start}) async {
    if (Platform.isAndroid && await _shop.isAvailable()) await _shop.restorePurchases();
  }
}

/// The Microsoft Store, for a copy of the app that came from there.
class MicrosoftShop implements Shop {
  MicrosoftShop([this.product = const String.fromEnvironment('MICROSOFT_PRODUCT')]);

  /// The plan's own ID in the Microsoft Store. Empty until B² has one.
  final String product;
  final _talk = StreamController<Sale>.broadcast();

  @override
  String get store => 'microsoft';
  @override
  Stream<Sale> get sales => _talk.stream;

  @override
  Future<String?> price() async {
    if (product.isEmpty) return null;
    try {
      final price = await microsoftStore('storePrice', {'product': product});
      return price == null || price.isEmpty ? null : price;
    } on PlatformException {
      return null; // This copy did not come from the Store.
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> buy(String owner, {String ticket = ''}) async {
    final String? how;
    try {
      how = await microsoftStore('storeBuy', {'product': product});
    } on PlatformException {
      _talk.add(const Sale('failed'));
      return true;
    }
    how == 'bought' ? await _prove(owner, ticket) : _talk.add(Sale(how == 'stopped' ? 'stopped' : 'failed'));
    return true;
  }

  /// Lets Windows make the key that says who bought. If that fails now, the money is not lost: the next start tries again.
  Future<void> _prove(String owner, String ticket) async {
    try {
      final key = await microsoftStore('storeKey', {'ticket': ticket, 'owner': owner});
      _talk.add(key == null ? const Sale('waiting') : Sale('bought', proof: key));
    } on PlatformException {
      _talk.add(const Sale('waiting'));
    }
  }

  @override
  Future<void> restore({Start? start}) async {
    if (product.isEmpty || start == null) return;
    try {
      // Only someone who has the plan needs a key. Nothing about anybody else goes to our server.
      if (await microsoftStore('storeOwns', {'product': product}) != 'yes') return;
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    final who = await start();
    await _prove(who.owner, who.ticket);
  }

  @override
  Future<void> catchUp({Start? start}) => restore(start: start);
}

/// Buying the paid plan. Phones and Macs use their own app store, and so does a Windows copy from the Microsoft Store.
/// Other Windows copies and Linux open the payment page on the website.
/// The plan opens only when our server says so, after it has asked the store.
class Pay extends ChangeNotifier {
  Pay(this.api, this.token, {required this.onPaid, this.shop, this.openPage, this.openStore, this.patience = const Duration(seconds: 8)}) {
    _heard = shop?.sales.listen(_sale, onError: (Object _) => _tell(PayNews.failed));
  }
  final Api api;
  final String? Function() token;

  /// Fetches the account again, so the paid plan opens at once.
  final Future<void> Function() onPaid;
  final Shop? shop;

  /// Only where a payment page outside the store is allowed.
  final void Function(String url)? openPage;

  /// Opens the store's own page about the plan that is paid already. Nothing is sold there.
  final void Function(String url)? openStore;

  /// True after that page was opened, until the app has looked at the account again.
  bool wentOut = false;

  /// On a phone only its own store's page is opened: Google and Apple allow no other.
  bool canManage(String? store) => openStore != null && store != null && (openPage != null || store == shop?.store);

  Future<void> manage() async {
    final who = token(), open = openStore;
    if (who == null || open == null || news == PayNews.busy) return;
    _asked = true;
    _tell(PayNews.busy);
    try {
      final url = await api.manage(who);
      // Somebody else signed in, or nobody is signed in, while the server answered. This page belongs to the person before.
      if (_gone || token() != who) return _tell(PayNews.none);
      wentOut = true;
      open(url);
      _tell(PayNews.none);
    } catch (_) {
      _tell(PayNews.noPage);
    }
  }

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
      final who = token();
      if (who != null) await shop?.catchUp(start: () => api.storeStart(who, shop!.store));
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
        'purchase_open' => PayNews.open,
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
      final page = openPage;
      if (page != null && (s == null || (price ??= await s.price()) == null)) {
        final url = await api.checkout(who);
        if (_gone || token() != who) return _tell(PayNews.none);
        page(url);
        return _tell(PayNews.waiting);
      }
      if (s == null) return _tell(PayNews.notOpen);
      final start = await api.storeStart(who, s.store);
      // Rule 3: whatever was asked for one person is never opened for the next.
      if (_gone || token() != who) return _tell(PayNews.none);
      _buyer = who;
      if (!await s.buy(start.owner, ticket: start.ticket)) {
        await _release();
        _tell(PayNews.notOpen);
      }
    } on ApiError catch (e) {
      // There is a plan already, or a renewal to put right. The screen shows which once the account is fetched.
      if (e.name == 'already_paid') await onPaid().catchError((Object _) {});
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
      if (s != null) await s.restore(start: () => api.storeStart(who, s.store));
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

  /// Who opened the store's window, so the reservation is given back by the same sign-in and by no other.
  String? _buyer;
  Future<void> _release() async {
    final who = _buyer;
    _buyer = null;
    // If it can't be told now, the reservation ends by itself within the hour.
    if (who != null) await api.storeRelease(who).catchError((Object _) {});
  }

  Future<void> _sale(Sale sale) async {
    final quiet = !_asked;
    switch (sale.state) {
      case 'waiting':
        final buyer = _buyer ?? token();
        if (buyer != null && sale.proof.isNotEmpty) await api.storeBuy(buyer, shop!.store, sale.proof).then<void>((_) {}).catchError((Object _) {});
        return _tell(PayNews.waiting);
      case 'stopped':
        await _release();
        return _tell(PayNews.stopped);
      case 'failed':
        await sale.done?.call();
        await _release();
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
