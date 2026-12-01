import 'dart:io';
import 'dart:typed_data';

import 'package:collectionner/core/demo/demo_backend.dart';
import 'package:collectionner/core/network/api_client.dart';
import 'package:collectionner/core/network/api_exception.dart';
import 'package:collectionner/core/network/repositories.dart';
import 'package:collectionner/features/sales/domain/sale_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ApiClient api;

  setUp(() {
    final seed = File('assets/demo/seed.json').readAsStringSync();
    final dio = Dio(BaseOptions(baseUrl: 'http://demo.invalid'))
      ..httpClientAdapter = DemoBackend(loadSeed: () async => seed);
    api = ApiClient(dio: dio, readToken: () => null, readLanguage: () => 'es', onUnauthorized: () {});
  });

  test('its auctions are still running whenever the demo is opened', () async {
    final auctions = await AuctionRepository(api).auctions();
    final now = DateTime.now();

    expect(auctions.where((auction) => auction.isLive(now)), isNotEmpty);
    for (final auction in auctions) {
      expect(auction.createdAt!.isAfter(now), isFalse, reason: 'nothing happens in the future');
    }
  });

  test('a new piece and a new auction look as the server would send them', () async {
    final catalog = CatalogRepository(api);
    final piece = await catalog.create(name: 'Nueva', description: 'x', value: 10, communityId: 1);
    expect((piece.rating, piece.reviewCount), (5.0, 0));

    final auction = await AuctionRepository(api)
        .create(collectibleId: piece.id, startingPrice: 40, deadline: DateTime.now().add(const Duration(days: 1)));
    expect(auction.currentHighestBid, 40);
  });

  test('serves the bundled catalogue, auctions and communities', () async {
    expect(await CatalogRepository(api).collectibles(), isNotEmpty);
    expect(await AuctionRepository(api).auctions(), isNotEmpty);
    expect(await CommunityRepository(api).communities(), isNotEmpty);
  });

  test('a bid above the current price updates the auction in memory', () async {
    final auctions = AuctionRepository(api);
    final before = (await auctions.auctions()).first;
    await auctions.placeBid(before.id, before.currentPrice + 10);
    final after = await auctions.auction(before.id);
    expect(after.currentPrice, before.currentPrice + 10);
    expect(after.bidCount, before.bidCount + 1);
    await expectLater(auctions.placeBid(before.id, before.currentPrice), throwsA(isA<ApiException>()));
  });

  test('joining and leaving a community toggles membership', () async {
    final communities = CommunityRepository(api);
    final target = (await communities.communities()).firstWhere((c) => !c.isJoined);
    await communities.join(target.id);
    expect((await communities.community(target.id)).isJoined, isTrue);
    await communities.leave(target.id);
    expect((await communities.community(target.id)).isJoined, isFalse);
  });

  test('a sale follows the server rules: reserve, no double purchase, own pieces listed but not bought', () async {
    final sales = SaleRepository(api);
    final listed = (await sales.active()).first;
    final reserved = await sales.purchase(listed.id);
    expect(reserved.status, SaleStatus.reserved);
    expect((await sales.mine('buyer')).map((s) => s.id), contains(listed.id));
    await expectLater(
      sales.purchase(listed.id),
      throwsA(isA<ApiException>().having((e) => e.errorCode, 'errorCode', 'SALE_NOT_AVAILABLE')),
    );
    // The demo user can receive but not deliver someone else's piece.
    await expectLater(sales.confirmDelivery(listed.id), throwsA(isA<ApiException>()));
    expect((await sales.confirmReceipt(listed.id)).buyerConfirmed, isTrue);

    final own = (await CatalogRepository(api).collectibles()).firstWhere((c) => c.ownerId == 1 && !c.isLinkedToProcess);
    final mine = await sales.create(collectibleId: own.id, price: 500);
    expect(mine.status, SaleStatus.active);
    await expectLater(
      sales.purchase(mine.id),
      throwsA(isA<ApiException>().having((e) => e.errorCode, 'errorCode', 'SELF_PURCHASE_FORBIDDEN')),
    );
    expect((await sales.cancel(mine.id)).status, SaleStatus.cancelled);
    expect((await CatalogRepository(api).collectible(own.id)).saleId, isNull);
  });

  test('editing a piece keeps its photo when none is sent', () async {
    final catalog = CatalogRepository(api);
    final before = (await catalog.collectibles()).firstWhere((c) => c.ownerId == 1 && c.primaryImageUrl != null);
    await catalog.update(before.id, name: 'Nombre corregido', description: before.description, value: before.value);

    final after = await catalog.collectible(before.id);
    expect(after.name, 'Nombre corregido');
    expect(after.primaryImageUrl, before.primaryImageUrl);
  });

  test('a new profile picture stays on the demo account', () async {
    final auth = AuthRepository(api);
    final updated = await auth.uploadAvatar(Uint8List.fromList([1, 2, 3]));
    expect(updated.avatarUrl, 'data:image/jpeg;base64,AQID');
    expect((await auth.me()).avatarUrl, updated.avatarUrl);
  });

  test('a comment and a note can be corrected and removed in the demo', () async {
    final communities = CommunityRepository(api);
    final piece = (await CatalogRepository(api).collectibles()).first;
    final added = await CatalogRepository(api).addComment(piece.id, 'Para borrar');
    await communities.deleteComment(added.id);
    expect((await CatalogRepository(api).comments(piece.id)).map((c) => c.id), isNot(contains(added.id)));

    final note = await communities.createPost(communityId: 1, title: 'Antes', content: 'Contenido de prueba');
    await communities.updatePost(note.id, title: 'Después', content: 'Contenido corregido');
    expect((await communities.post(note.id)).title, 'Después');
    expect((await communities.feed(1)).map((item) => item.title), contains('Después'));
  });

  test('HU09: a demo profile has an honest empty reputation, not an error', () async {
    final reputation = await RatingRepository(api).reputation(2);

    expect((reputation.count, reputation.average), (0, null));
  });

  test('HU07: the demo has no exchanges and says that proposing needs the server', () async {
    final exchanges = ExchangeRepository(api);

    expect(await exchanges.mine(), isEmpty);
    await expectLater(
      exchanges.propose(offeredCollectibleId: 1, requestedCollectibleId: 2),
      throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.unavailable)),
    );
  });

  test('recognition reports unavailable instead of pretending to analyse', () async {
    expect(await RecognitionRepository(api).isEnabled(), isFalse);
  });
}
