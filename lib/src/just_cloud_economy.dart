/// The economy in the cloud: currencies, items, earn rules and store
/// purchases (docs/design/economy.md in just_cloud_services).
library;

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth.dart';

/// A store the game sells in.
enum CloudStore {
  play('play'),
  appStore('appstore');

  const CloudStore(this.id);

  /// As the API names it.
  final String id;

  static CloudStore? of(String id) {
    for (final s in values) {
      if (s.id == id) return s;
    }
    return null;
  }
}

/// Whether an item is used up or kept.
enum CloudItemKind {
  /// Used up, like a potion: bought again and again.
  consumable,

  /// Held once and kept, like a sword or a level unlock.
  durable;

  static CloudItemKind of(String name) =>
      name == 'durable' ? durable : consumable;
}

/// One of the game's currencies, with the player's balance.
class CloudCurrency {
  const CloudCurrency({
    required this.id,
    required this.name,
    this.icon,
    required this.max,
    required this.balance,
  });

  factory CloudCurrency.fromJson(Map<String, Object?> json) => CloudCurrency(
    id: stringOf(json, 'id'),
    name: stringOf(json, 'name'),
    icon: json['icon'] is String ? json['icon'] as String : null,
    max: intOf(json, 'max'),
    balance: intOf(json, 'balance'),
  );

  final String id;
  final String name;

  /// One of the game's files, by its path, for `JustCloudFiles`; null for
  /// none.
  final String? icon;

  /// The most a player holds: what would go past it is lost.
  final int max;

  /// What the player holds.
  final int balance;
}

/// One of the game's items, with how many the player holds.
class CloudItem {
  const CloudItem({
    required this.id,
    required this.name,
    this.description = '',
    this.icon,
    required this.kind,
    required this.max,
    this.prices = const {},
    required this.held,
  });

  factory CloudItem.fromJson(Map<String, Object?> json) => CloudItem(
    id: stringOf(json, 'id'),
    name: stringOf(json, 'name'),
    description: stringOf(json, 'description'),
    icon: json['icon'] is String ? json['icon'] as String : null,
    kind: CloudItemKind.of(stringOf(json, 'kind')),
    max: intOf(json, 'max', 1),
    prices: _counts(objectOf(json, 'prices')),
    held: intOf(json, 'held'),
  );

  final String id;
  final String name;
  final String description;
  final String? icon;
  final CloudItemKind kind;

  /// The most a player may hold: 1 for a durable item.
  final int max;

  /// What one costs, by currency ID. Empty: it isn't for sale, and comes
  /// only from store products and the developer's grants.
  final Map<String, int> prices;

  /// How many the player holds.
  final int held;

  bool get forSale => prices.isNotEmpty;
}

/// One of the game's earn rules: how players get currency for free, with
/// the player's uses of it today.
class CloudEarnRule {
  const CloudEarnRule({
    required this.id,
    required this.name,
    required this.currency,
    required this.amount,
    required this.perDay,
    required this.every,
    required this.today,
    this.next,
  });

  factory CloudEarnRule.fromJson(Map<String, Object?> json) => CloudEarnRule(
    id: stringOf(json, 'id'),
    name: stringOf(json, 'name'),
    currency: stringOf(json, 'currency'),
    amount: intOf(json, 'amount'),
    perDay: intOf(json, 'perDay', 1),
    every: Duration(seconds: intOf(json, 'every')),
    today: intOf(json, 'today'),
    next: timeOf(json, 'next'),
  );

  final String id;
  final String name;

  /// The currency it grants.
  final String currency;

  /// How much each time.
  final int amount;

  /// How many times a player may earn it in a day (UTC).
  final int perDay;

  /// The least time between two.
  final Duration every;

  /// The player's uses today.
  final int today;

  /// When the player may earn it again; null: now.
  final DateTime? next;

  /// Whether the player may earn it at [now] (the device's clock).
  bool canEarn([DateTime? now]) =>
      today < perDay && (next == null || !next!.isAfter(now ?? DateTime.now()));
}

/// What a store product, a purchase or a grant gives: amounts by currency
/// and by item.
class CloudGrants {
  const CloudGrants({this.currencies = const {}, this.items = const {}});

  factory CloudGrants.fromJson(Map<String, Object?> json) => CloudGrants(
    currencies: _counts(objectOf(json, 'currencies')),
    items: _counts(objectOf(json, 'items')),
  );

  final Map<String, int> currencies;
  final Map<String, int> items;

  bool get isEmpty => currencies.isEmpty && items.isEmpty;
}

/// One of the game's store products: what a Google Play or App Store
/// product grants once bought.
class CloudProduct {
  const CloudProduct({
    required this.store,
    required this.sku,
    required this.name,
    required this.kind,
    required this.grants,
  });

  factory CloudProduct.fromJson(Map<String, Object?> json) => CloudProduct(
    store: CloudStore.of(stringOf(json, 'store')) ?? CloudStore.play,
    sku: stringOf(json, 'sku'),
    name: stringOf(json, 'name'),
    kind: CloudItemKind.of(stringOf(json, 'kind')),
    grants: CloudGrants.fromJson(objectOf(json, 'grants')),
  );

  final CloudStore store;

  /// The store's product ID: what the game asks in_app_purchase for.
  final String sku;
  final String name;

  /// Consumable products are bought again and again; durable ones once.
  final CloudItemKind kind;
  final CloudGrants grants;
}

/// The game's catalog, with the signed-in player's balances, items and
/// earn rules' uses.
class CloudWallet {
  const CloudWallet({
    required this.currencies,
    required this.items,
    required this.earn,
    required this.products,
    required this.account,
  });

  factory CloudWallet.fromJson(Map<String, Object?> json) => CloudWallet(
    currencies: [
      for (final c in listOf(json, 'currencies')) CloudCurrency.fromJson(c),
    ],
    items: [for (final i in listOf(json, 'items')) CloudItem.fromJson(i)],
    earn: [for (final r in listOf(json, 'earn')) CloudEarnRule.fromJson(r)],
    products: [
      for (final p in listOf(json, 'products')) CloudProduct.fromJson(p),
    ],
    account: stringOf(json, 'account'),
  );

  /// Each list is in the order the developer gave it.
  final List<CloudCurrency> currencies;
  final List<CloudItem> items;
  final List<CloudEarnRule> earn;
  final List<CloudProduct> products;

  /// What the game passes the store when the player buys, as
  /// in_app_purchase's `PurchaseParam.applicationUserName`: a purchase made
  /// with it can only be redeemed by this player. A UUID made from a hash
  /// of the game and player, not the player's ID.
  final String account;

  /// The player's balance of [currency]; 0 for one the game hasn't.
  int balance(String currency) {
    for (final c in currencies) {
      if (c.id == currency) return c.balance;
    }
    return 0;
  }

  /// How many of [item] the player holds; 0 for one the game hasn't.
  int held(String item) {
    for (final i in items) {
      if (i.id == item) return i.held;
    }
    return 0;
  }

  /// The product the catalog has for [store]'s [sku], or null.
  CloudProduct? product(CloudStore store, String sku) {
    for (final p in products) {
      if (p.store == store && p.sku == sku) return p;
    }
    return null;
  }

  /// The product IDs on [store], for in_app_purchase's
  /// `queryProductDetails`.
  Set<String> skus(CloudStore store) => {
    for (final p in products)
      if (p.store == store) p.sku,
  };
}

/// What a buy, a use or an earn changed: the new balance of each currency
/// and item it touched.
class CloudWalletChange {
  const CloudWalletChange({required this.balances, required this.items});

  factory CloudWalletChange.fromJson(Map<String, Object?> json) =>
      CloudWalletChange(
        balances: _counts(objectOf(json, 'balances')),
        items: _counts(objectOf(json, 'items')),
      );

  /// New balances, by currency ID.
  final Map<String, int> balances;

  /// New held counts, by item ID.
  final Map<String, int> items;
}

/// What an earn did.
class CloudEarned extends CloudWalletChange {
  const CloudEarned({
    required super.balances,
    required super.items,
    required this.granted,
    required this.today,
  });

  factory CloudEarned.fromJson(Map<String, Object?> json) => CloudEarned(
    balances: _counts(objectOf(json, 'balances')),
    items: _counts(objectOf(json, 'items')),
    granted: intOf(json, 'granted'),
    today: intOf(json, 'today'),
  );

  /// What it gave: less than the rule's amount when the balance reached
  /// its max.
  final int granted;

  /// The player's uses of the rule today, this one too.
  final int today;
}

/// What redeeming a store purchase did.
class CloudPurchase extends CloudWalletChange {
  const CloudPurchase({
    required super.balances,
    required super.items,
    required this.already,
    required this.granted,
    required this.test,
  });

  factory CloudPurchase.fromJson(Map<String, Object?> json) => CloudPurchase(
    balances: _counts(objectOf(json, 'balances')),
    items: _counts(objectOf(json, 'items')),
    already: json['already'] == true,
    granted: CloudGrants.fromJson(objectOf(json, 'granted')),
    test: json['test'] == true,
  );

  /// It was granted before, by an earlier send: nothing changed now, and
  /// [balances] and [items] are empty. Read the wallet again for them.
  final bool already;

  /// What the purchase granted.
  final CloudGrants granted;

  /// A test purchase: Play's license testers, or Apple's sandbox.
  final bool test;
}

/// A game's economy in Just Cloud Services, for its signed-in player:
///
/// ```dart
/// final economy = JustCloudEconomy(auth);
/// var wallet = await economy.wallet();
/// await economy.buy('potion', quantity: 2);
/// final bonus = await economy.earn('daily');
/// ```
///
/// The developer makes the catalog in the dashboard: currencies, items
/// with their prices, earn rules, and store products. The server keeps each
/// player's balances and items, and changes them only by those rules: the
/// game never sets a balance. There is no built-in shop: draw what
/// [wallet] returns. Calls throw [DataException], whose `code` says why a
/// change was refused: `not-enough`, `held-max`, `not-for-sale`,
/// `not-consumable`, `too-soon`, `earn-limit`, `purchase-pending`,
/// `purchase-refused`, `purchase-taken` or `store-off`.
///
/// Store purchases are made with flutter.dev's in_app_purchase, then
/// redeemed here: [redeemPlay] and [redeemAppStore]. Each grants once.
class JustCloudEconomy {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudEconomy(JustCloudAuth auth, {String? apiUrl, http.Client? client})
    : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudEconomy.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The sign-in whose player's wallet this is.
  JustCloudAuth get auth => _api.auth;

  /// Lets go of the HTTP client it made; a client it was given stays open.
  Future<void> dispose() async => _api.close();

  /// The game's catalog, with the player's balances and items.
  Future<CloudWallet> wallet() async =>
      CloudWallet.fromJson(await _api.call('GET', 'economy'));

  /// Buys [quantity] (1 to 1,000) of [item] with its prices. Refused (409)
  /// when a balance doesn't cover it (`not-enough`), past the item's max
  /// (`held-max`), or for an item that isn't for sale (`not-for-sale`).
  Future<CloudWalletChange> buy(String item, {int quantity = 1}) =>
      _change('buy', item, quantity);

  /// Uses up [quantity] (1 to 1,000) of a consumable [item]. Refused (409)
  /// for more than the player holds (`not-enough`), or a durable item
  /// (`not-consumable`).
  Future<CloudWalletChange> use(String item, {int quantity = 1}) =>
      _change('use', item, quantity);

  /// Earns by [rule]. Refused (429) sooner than its gap (`too-soon`) or past
  /// its uses for the day (`earn-limit`): [CloudEarnRule.next] says when.
  Future<CloudEarned> earn(String rule) async => CloudEarned.fromJson(
    await _api.call('POST', 'economy/earn/${Uri.encodeComponent(rule)}'),
  );

  /// Redeems a Google Play purchase: [token] is in_app_purchase's
  /// `verificationData.serverVerificationData`, and [packageName] the
  /// app's. The server asks Play what was bought, grants what the catalog's
  /// product grants, then consumes or acknowledges it with Play: buy with
  /// `autoConsume: false`, and don't complete it in the game.
  ///
  /// Keep a purchase this didn't redeem and send it again later: a 409
  /// `purchase-pending` once Play says it's paid, a 503 or no answer at all
  /// in a while. Play refunds a purchase not finished in three days.
  Future<CloudPurchase> redeemPlay({
    required String packageName,
    required String token,
  }) => _redeem({'store': 'play', 'packageName': packageName, 'token': token});

  /// Redeems an App Store purchase: [transaction] is StoreKit 2's signed
  /// transaction, which in_app_purchase_storekit 0.4.2 and later gives as
  /// `verificationData.serverVerificationData`. The server checks Apple's
  /// signature, then grants what the catalog's product grants. Complete the
  /// purchase (`completePurchase`) once this answers, granted or `already`.
  Future<CloudPurchase> redeemAppStore(String transaction) =>
      _redeem({'store': 'appstore', 'transaction': transaction});

  Future<CloudPurchase> _redeem(Map<String, Object?> body) async =>
      CloudPurchase.fromJson(
        // Not sent again on a 503: the server takes one purchase every 2
        // seconds a player, so a quick second try would only be refused.
        await _api.call(
          'POST',
          'economy/purchases',
          body: body,
          retryBusy: false,
        ),
      );

  Future<CloudWalletChange> _change(
    String what,
    String item,
    int quantity,
  ) async {
    if (quantity < 1 || quantity > 1000) {
      throw const DataException(400, [
        '"quantity" is a whole number from 1 to 1,000.',
      ]);
    }
    return CloudWalletChange.fromJson(
      await _api.call(
        'POST',
        'economy/$what/${Uri.encodeComponent(item)}',
        body: {'quantity': quantity},
      ),
    );
  }
}

Map<String, int> _counts(Map<String, Object?> json) => {
  for (final MapEntry(:key, :value) in json.entries)
    if (value is num) key: value.toInt(),
};
