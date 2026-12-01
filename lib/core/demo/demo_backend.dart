import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Offline stand-in for the Spring backend, used only in builds made with
/// `--dart-define=DEMO_MODE=true` so the app can be explored without a server.
///
/// It serves a snapshot of the backend's development seed
/// (`assets/demo/seed.json`) and keeps writes (bids, joins, comments, new
/// pieces) in memory for the session. Nothing leaves the phone; the UI shows a
/// "demo" notice so this is never mistaken for the real service. Camera
/// recognition and photo upload need the server and answer "unavailable".
class DemoBackend implements HttpClientAdapter {
  DemoBackend({Future<String> Function()? loadSeed})
    : _loadSeed = loadSeed ?? (() => rootBundle.loadString('assets/demo/seed.json'));

  final Future<String> Function() _loadSeed;
  Map<String, dynamic>? _db;
  int _nextId = 1000;

  static const _latency = Duration(milliseconds: 280);

  Future<Map<String, dynamic>> _data() async => _db ??= _asOfNow(jsonDecode(await _loadSeed()) as Map<String, dynamic>);

  static final _timestamp = RegExp(r'^\d{4}-\d{2}-\d{2}T');

  /// The sample data was taken some time ago. Every date moves forward so that the newest thing in
  /// it happened just now, and each auction moves again until its own latest activity did, so its
  /// time left is the one it had: running auctions are still running whenever the demo is opened.
  static Map<String, dynamic> _asOfNow(Map<String, dynamic> seed) {
    final now = DateTime.now();
    final db = _moved(seed, _since(seed, now))! as Map<String, dynamic>;
    db['auctions'] = <dynamic>[
      for (final auction in db['auctions'] as List<dynamic>) _moved(auction, _since(auction, now)),
    ];
    return db;
  }

  /// The time from the latest creation anywhere inside [node] until [now].
  static Duration _since(Object? node, DateTime now) {
    DateTime? newest;
    void look(Object? value) {
      if (value is Map) {
        final created = DateTime.tryParse('${value['createdAt']}');
        if (created != null && (newest == null || created.isAfter(newest!))) newest = created;
        value.values.forEach(look);
      } else if (value is List) {
        value.forEach(look);
      }
    }

    look(node);
    return newest == null ? Duration.zero : now.difference(newest!);
  }

  static Object? _moved(Object? node, Duration by) => switch (node) {
    final Map<String, dynamic> map => <String, dynamic>{
      for (final entry in map.entries) entry.key: _moved(entry.value, by),
    },
    final List<dynamic> list => <dynamic>[for (final item in list) _moved(item, by)],
    final String text when _timestamp.hasMatch(text) =>
      DateTime.tryParse(text)?.add(by).toUtc().toIso8601String() ?? text,
    _ => node,
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) await requestStream.drain<void>();
    await Future<void>.delayed(_latency);
    final db = await _data();
    final (status, body) = _route(db, options.method, options.uri.path, options.uri.queryParameters, options.data);
    return ResponseBody.fromString(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  (int, Object?) _route(
    Map<String, dynamic> db,
    String method,
    String fullPath,
    Map<String, String> query,
    Object? raw,
  ) {
    final path = fullPath.replaceFirst('/api/v1', '');
    final body = raw is Map ? raw.cast<String, dynamic>() : const <String, dynamic>{};
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    int? idAt(int index) => segments.length > index ? int.tryParse(segments[index]) : null;
    final me = db['me'] as Map<String, dynamic>;

    List<dynamic> list(String key) => db[key] as List<dynamic>;
    Map<String, dynamic> map(String key) => db[key] as Map<String, dynamic>;
    Map<String, dynamic>? byId(String key, int? id) =>
        list(key).cast<Map<String, dynamic>>().where((e) => e['id'] == id).firstOrNull;
    String now() => DateTime.now().toUtc().toIso8601String();

    switch ((method, segments)) {
      // Auth: any credentials open the demo account; nothing is checked or sent.
      case ('POST', ['auth', 'login']) || ('POST', ['auth', 'register']):
        return (
          200,
          {
            'token': _demoToken(),
            'userId': me['id'],
            'username': me['username'],
            'name': me['name'],
            'email': me['email'],
            'user': me,
          },
        );
      case ('GET', ['auth', 'me']) || ('GET', ['users', 'me']):
        return (200, me);
      case ('GET', ['auth', 'oauth', 'providers']):
        return (200, {'google': false, 'github': false});
      case ('POST', ['auth', 'logout']):
        return (204, null);
      case ('GET', ['users', _]):
        final user = map('users')['${idAt(1)}'];
        return user == null ? _notFound() : (200, user);
      case ('PUT', ['users', 'me', 'avatar']):
        me['avatarUrl'] = 'data:${body['contentType']};base64,${body['content']}';
        return (200, me);
      case ('PUT', ['users', 'me']) || ('PATCH', ['users', 'me']):
        me.addAll(body);
        return (200, me);

      // Nobody has rated anyone in the sample data, and there are no exchanges in it.
      case ('GET', ['users', _, 'reputation']):
        return (200, {'userId': idAt(1), 'average': null, 'count': 0, 'ratings': const <Object>[]});
      case ('GET', ['exchanges', 'mine']):
        return (200, const <Object>[]);

      // Catalogue.
      case ('GET', ['collectibles']):
        return (200, list('collectibles'));
      case ('GET', ['collectibles', _]):
        final item = byId('collectibles', idAt(1));
        return item == null ? _notFound() : (200, item);
      case ('POST', ['collectibles']):
        final item = <String, dynamic>{
          ...body,
          'id': ++_nextId,
          'ownerId': me['id'],
          'ownerName': me['username'],
          // As the server does until someone reviews it.
          'rating': 5.0,
          'reviewCount': 0,
          'createdAt': now(),
          'images': const <String>[],
        };
        list('collectibles').insert(0, item);
        return (201, item);
      case ('PUT', ['collectibles', _]):
        final item = byId('collectibles', idAt(1));
        if (item == null) return _notFound();
        // Like the server, a missing main image keeps the stored one.
        item.addAll({...body}..removeWhere((key, value) => key == 'primaryImageUrl' && value == null));
        return (200, item);
      case ('DELETE', ['collectibles', _]):
        list('collectibles').removeWhere((e) => (e as Map)['id'] == idAt(1));
        return (204, null);
      case ('GET', ['collectibles', _, 'comments']):
        return (200, map('comments')['${idAt(1)}'] ?? const []);
      case ('POST', ['collectibles', _, 'comments']):
        final comment = _comment(me, body['body'], now());
        ((map('comments')['${idAt(1)}'] ??= <dynamic>[]) as List<dynamic>).add(comment);
        return (201, comment);
      case ('GET', ['collectibles', _, 'reviews']):
        return (200, map('reviews')['${idAt(1)}'] ?? const []);
      case ('POST', ['collectibles', _, 'reviews']):
        final review = {
          'id': ++_nextId,
          'userId': me['id'],
          'userName': me['username'],
          'collectibleId': idAt(1),
          'content': body['content'],
          'rating': body['rating'],
          'createdAt': now(),
        };
        ((map('reviews')['${idAt(1)}'] ??= <dynamic>[]) as List<dynamic>).insert(0, review);
        return (201, review);

      // Auctions.
      case ('GET', ['auctions']):
        return (200, list('auctions'));
      case ('GET', ['auctions', _]):
        final auction = byId('auctions', idAt(1));
        return auction == null ? _notFound() : (200, auction);
      case ('POST', ['auctions', 'bids']):
        final auction = byId('auctions', (body['auctionId'] as num?)?.toInt());
        if (auction == null) return _notFound();
        final amount = (body['amount'] as num).toDouble();
        final current = ((auction['currentHighestBid'] ?? auction['startingPrice']) as num).toDouble();
        // Like the server: the first bid may equal the starting price.
        final first = ((auction['bidCount'] ?? 0) as num) == 0;
        if (first ? amount < current : amount <= current) {
          return (400, {'title': 'Puja inválida', 'detail': 'La puja debe superar la oferta actual.'});
        }
        final bid = {
          'id': ++_nextId,
          'auctionId': auction['id'],
          'amount': amount,
          'bidderId': me['id'],
          'bidderName': me['username'],
          'createdAt': now(),
        };
        auction['currentHighestBid'] = amount;
        auction['bidCount'] = ((auction['bidCount'] as num?) ?? 0) + 1;
        (auction['bids'] as List<dynamic>).insert(0, bid);
        return (201, bid);
      case ('POST', ['auctions']):
        final piece = byId('collectibles', (body['collectibleId'] as num?)?.toInt());
        final auction = {
          'id': ++_nextId,
          'communityId': piece?['communityId'] ?? 0,
          'auctioneerId': me['id'],
          'auctioneerName': me['username'],
          'collectibleId': body['collectibleId'],
          'collectibleName': piece?['name'],
          'collectibleImage': piece?['imageUrl'],
          'startingPrice': body['startingPrice'],
          'currentHighestBid': body['startingPrice'],
          'bidCount': 0,
          'deadline': body['deadline'],
          'isOpen': true,
          'createdAt': now(),
          'bids': <dynamic>[],
        };
        list('auctions').insert(0, auction);
        if (piece != null) piece['auctionId'] = auction['id'];
        return (201, auction);
      case ('DELETE', ['auctions', _]):
        byId('auctions', idAt(1))?['isOpen'] = false;
        return (204, null);

      // Fixed-price sales (HU05), with the server's rules: no buying your own piece or one that
      // is taken; both confirmations complete the sale and hand the piece to the buyer.
      case ('GET', ['sales']):
        final status = query['status'] ?? 'active';
        return (200, (db['sales'] as List<dynamic>? ?? const []).where((s) => (s as Map)['status'] == status).toList());
      case ('GET', ['sales', 'mine']):
        final key = query['role'] == 'seller' ? 'sellerId' : 'buyerId';
        return (200, (db['sales'] as List<dynamic>? ?? const []).where((s) => (s as Map)[key] == me['id']).toList());
      case ('GET', ['sales', _]):
        final sale = _sale(db, idAt(1));
        return sale == null ? _notFound() : (200, sale);
      case ('POST', ['sales']):
        final piece = byId('collectibles', (body['collectibleId'] as num?)?.toInt());
        if (piece == null) return _notFound();
        if (piece['ownerId'] != me['id']) {
          return (
            403,
            {'detail': 'Solo el propietario puede poner esta pieza en venta.', 'errorCode': 'ACCESS_DENIED'},
          );
        }
        if (piece['isLinkedToProcess'] == true || piece['auctionId'] != null || piece['saleId'] != null) {
          return (
            400,
            {
              'detail': 'La pieza ya se encuentra vinculada a un proceso de subasta o venta activa.',
              'errorCode': 'ALREADY_IN_PROCESS',
            },
          );
        }
        final sale = <String, dynamic>{
          'id': ++_nextId,
          'collectibleId': piece['id'],
          'collectibleName': piece['name'],
          'collectibleImage': piece['primaryImageUrl'],
          'sellerId': me['id'],
          'sellerName': me['username'],
          'buyerId': null,
          'buyerName': null,
          'price': body['price'],
          'status': 'active',
          'sellerConfirmed': false,
          'buyerConfirmed': false,
          'createdAt': now(),
        };
        ((db['sales'] ??= <dynamic>[]) as List<dynamic>).insert(0, sale);
        piece
          ..['saleId'] = sale['id']
          ..['isLinkedToProcess'] = true;
        return (201, sale);
      case ('POST', ['sales', _, final action]):
        final sale = _sale(db, idAt(1));
        if (sale == null) return _notFound();
        return _saleTransition(db, sale, action, me, now());

      // Communities.
      case ('GET', ['communities']):
        return (200, list('communities').map((c) => _withJoined(db, c)).toList());
      case ('GET', ['communities', 'search']):
        final term = (query['SearchTerm'] ?? '').toLowerCase();
        return (
          200,
          list('communities')
              .where((c) => '${(c as Map)['name']} ${c['description']}'.toLowerCase().contains(term))
              .map((c) => _withJoined(db, c))
              .toList(),
        );
      case ('GET', ['communities', 'user', _]):
        final mine = (db['myCommunities'] as List<dynamic>).toSet();
        return (
          200,
          list('communities').where((c) => mine.contains((c as Map)['id'])).map((c) => _withJoined(db, c)).toList(),
        );
      case ('GET', ['communities', _]):
        final community = byId('communities', idAt(1));
        return community == null ? _notFound() : (200, _withJoined(db, community));
      case ('POST', ['communities']):
        final community = {
          'id': ++_nextId,
          'name': body['name'],
          'description': body['description'],
          'imageUrl': null,
          'memberCount': 1,
          'postCount': 0,
        };
        list('communities').add(community);
        (db['myCommunities'] as List<dynamic>).add(community['id']);
        return (201, _withJoined(db, community));
      case ('POST', ['communities', _, 'join']):
        final mine = db['myCommunities'] as List<dynamic>;
        if (!mine.contains(idAt(1))) {
          mine.add(idAt(1));
          final c = byId('communities', idAt(1));
          if (c != null) c['memberCount'] = ((c['memberCount'] as num?) ?? 0) + 1;
        }
        return (204, null);
      case ('DELETE', ['communities', _, 'join']):
        final mine = db['myCommunities'] as List<dynamic>;
        if (mine.remove(idAt(1))) {
          final c = byId('communities', idAt(1));
          if (c != null) c['memberCount'] = ((c['memberCount'] as num?) ?? 1) - 1;
        }
        return (204, null);
      case ('GET', ['communities', _, 'feed']):
        final term = (query['query'] ?? '').toLowerCase();
        final feed = (map('feeds')['${idAt(1)}'] as List<dynamic>?) ?? const [];
        return (
          200,
          term.isEmpty
              ? feed
              : feed.where((f) => '${(f as Map)['title']} ${f['description']}'.toLowerCase().contains(term)).toList(),
        );

      // Posts.
      case ('POST', ['posts']):
        final post = {
          'id': ++_nextId,
          'title': body['title'],
          'content': body['content'],
          'authorId': me['id'],
          'authorName': me['username'],
          'communityId': body['communityId'],
          'createdAt': now(),
          'commentsCount': 0,
        };
        map('posts')['${post['id']}'] = post;
        ((map('feeds')['${body['communityId']}'] ??= <dynamic>[]) as List<dynamic>).insert(0, {
          'id': post['id'],
          'title': post['title'],
          'description': post['content'],
          'createdAt': post['createdAt'],
          'username': me['username'],
          'userId': me['id'],
          'communityId': body['communityId'],
          'itemType': 'post',
        });
        return (201, post);
      case ('GET', ['posts', _]):
        final post = map('posts')['${idAt(1)}'];
        return post == null ? _notFound() : (200, post);
      case ('PUT', ['communities', _]):
        final community = byId('communities', idAt(1));
        if (community == null) return _notFound();
        community.addAll(body);
        return (200, community);
      case ('DELETE', ['communities', _]):
        list('communities').removeWhere((c) => (c as Map)['id'] == idAt(1));
        return (204, null);
      case ('PUT', ['posts', _]):
        final post = map('posts')['${idAt(1)}'] as Map<String, dynamic>?;
        if (post == null) return _notFound();
        post.addAll(body);
        for (final feed in map('feeds').values) {
          for (final item in (feed as List<dynamic>).cast<Map<String, dynamic>>()) {
            if (item['id'] == idAt(1) && item['itemType'] == 'post') {
              item.addAll({'title': post['title'], 'description': post['content']});
            }
          }
        }
        return (200, post);
      case ('DELETE', ['comments', _]):
        for (final key in ['comments', 'postComments']) {
          for (final thread in map(key).values) {
            (thread as List<dynamic>).removeWhere((c) => (c as Map)['id'] == idAt(1));
          }
        }
        return (204, null);
      case ('DELETE', ['reviews', _]):
        for (final reviews in map('reviews').values) {
          (reviews as List<dynamic>).removeWhere((r) => (r as Map)['id'] == idAt(1));
        }
        return (204, null);
      case ('DELETE', ['posts', _]):
        map('posts').remove('${idAt(1)}');
        for (final feed in map('feeds').values) {
          (feed as List<dynamic>).removeWhere((f) => (f as Map)['id'] == idAt(1) && f['itemType'] == 'post');
        }
        return (204, null);
      case ('GET', ['posts', _, 'comments']):
        return (200, map('postComments')['${idAt(1)}'] ?? const []);
      case ('POST', ['posts', _, 'comments']):
        final comment = _comment(me, body['body'], now());
        ((map('postComments')['${idAt(1)}'] ??= <dynamic>[]) as List<dynamic>).add(comment);
        return (201, comment);

      // Needs the real server.
      case ('GET', ['recognition', 'status']):
        return (200, {'enabled': false, 'model': null});
      case (_, ['recognition', ...]) || (_, ['media', ...]) || (_, ['exchanges', ...]) || (_, ['ratings', ...]):
        return (
          503,
          {'title': 'No disponible', 'detail': 'Esta función no está disponible por ahora. Inténtalo más tarde.'},
        );
    }
    return _notFound();
  }

  Map<String, dynamic> _withJoined(Map<String, dynamic> db, Object? community) {
    final c = (community as Map).cast<String, dynamic>();
    return {...c, 'isJoined': (db['myCommunities'] as List<dynamic>).contains(c['id'])};
  }

  Map<String, dynamic> _comment(Map<String, dynamic> me, Object? text, String createdAt) => {
    'id': ++_nextId,
    'authorId': me['id'],
    'authorName': me['username'],
    'body': text,
    'createdAt': createdAt,
  };

  Map<String, dynamic>? _sale(Map<String, dynamic> db, int? id) =>
      (db['sales'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>().where((s) => s['id'] == id).firstOrNull;

  (int, Object?) _saleTransition(
    Map<String, dynamic> db,
    Map<String, dynamic> sale,
    String action,
    Map<String, dynamic> me,
    String now,
  ) {
    (int, Object?) rule(int status, String code, String detail) => (status, {'detail': detail, 'errorCode': code});
    final mine = me['id'];
    final seller = sale['sellerId'] == mine;
    final buyer = sale['buyerId'] == mine;
    final piece = (db['collectibles'] as List<dynamic>).cast<Map<String, dynamic>>().firstWhere(
      (c) => c['id'] == sale['collectibleId'],
      orElse: () => <String, dynamic>{},
    );
    void release() => piece
      ..['saleId'] = null
      ..['isLinkedToProcess'] = false;

    switch (action) {
      case 'purchase':
        if (sale['status'] != 'active') {
          return rule(409, 'SALE_NOT_AVAILABLE', 'Esta pieza ya no está disponible para la compra.');
        }
        if (seller) return rule(400, 'SELF_PURCHASE_FORBIDDEN', 'No puedes comprar una pieza que publicaste tú.');
        sale
          ..['status'] = 'reserved'
          ..['buyerId'] = mine
          ..['buyerName'] = me['username']
          ..['reservedAt'] = now;
      case 'confirm-delivery' || 'confirm-receipt':
        if (sale['status'] != 'reserved') {
          return rule(400, 'SALE_NOT_RESERVED', 'La operación no está pendiente de confirmación.');
        }
        final delivery = action == 'confirm-delivery';
        if (delivery ? !seller : !buyer) return rule(403, 'ACCESS_DENIED', 'Esa confirmación le toca a la otra parte.');
        sale[delivery ? 'sellerConfirmed' : 'buyerConfirmed'] = true;
        if (sale['sellerConfirmed'] == true && sale['buyerConfirmed'] == true) {
          sale
            ..['status'] = 'completed'
            ..['completedAt'] = now;
          release();
          piece
            ..['ownerId'] = sale['buyerId']
            ..['ownerName'] = sale['buyerName'];
        }
      case 'cancel':
        final status = sale['status'];
        final allowed = status == 'active'
            ? seller
            : status == 'reserved' &&
                  (seller || buyer) &&
                  sale['sellerConfirmed'] != true &&
                  sale['buyerConfirmed'] != true;
        if (!allowed) return rule(400, 'SALE_NOT_CANCELLABLE', 'Esta operación ya no se puede anular.');
        sale
          ..['status'] = 'cancelled'
          ..['cancelledAt'] = now;
        release();
      default:
        return _notFound();
    }
    return (200, sale);
  }

  (int, Object?) _notFound() => (404, {'title': 'No encontrado', 'detail': 'No existe o ya no está disponible.'});

  /// Unsigned token in JWT shape so the session logic (expiry check) works.
  static String _demoToken() {
    String part(Map<String, Object> value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final exp = DateTime.now().add(const Duration(days: 30)).millisecondsSinceEpoch ~/ 1000;
    return '${part({'alg': 'none'})}.${part({'sub': 'demo', 'exp': exp})}.demo';
  }
}
