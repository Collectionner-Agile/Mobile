import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../app/config/app_config.dart';
import '../../features/auctions/domain/auction_models.dart';
import '../../features/auth/domain/user.dart';
import '../../features/catalog/domain/catalog_models.dart';
import '../../features/communities/domain/community_models.dart';
import '../../features/condition/domain/condition_models.dart';
import '../../features/exchanges/domain/exchange_models.dart';
import '../../features/ratings/domain/rating_models.dart';
import '../../features/recognition/domain/recognition_models.dart';
import '../../features/sales/domain/sale_models.dart';
import '../utils/json.dart';
import 'api_client.dart';
import 'sse.dart';

const _v1 = '/api/v1';

class AuthResult {
  const AuthResult(this.token, this.user);
  final String token;
  final AppUser user;
}

class AuthRepository {
  AuthRepository(this._api);
  final ApiClient _api;

  Options get _anonymous => Options(extra: {'anonymous': true});

  /// Parses the backend `LoginResponse` shared by password login and the
  /// OAuth ticket exchange.
  AuthResult _loginResult(Object? data, {String fallbackUsername = ''}) => parseObject(
    data,
    (json) => AuthResult(
      json.requireString('token'),
      AppUser(
        id: json.requireInt('userId'),
        username: json.stringOrNull('username') ?? fallbackUsername,
        name: json.stringOrNull('name') ?? '',
        email: json.stringOrNull('email'),
      ),
    ),
  );

  Future<AuthResult> login(String username, String password) => _api.post(
    '$_v1/auth/login',
    (data) => _loginResult(data, fallbackUsername: username),
    body: {'username': username, 'password': password},
    options: _anonymous,
  );

  /// Which external providers the server can complete right now.
  Future<Set<String>> oauthProviders() => _api.get(
    '$_v1/auth/oauth/providers',
    (data) => data is Map<String, dynamic>
        ? {
            for (final entry in data.entries)
              if (entry.value == true) entry.key,
          }
        : const <String>{},
    options: _anonymous,
  );

  /// Whether the server can e-mail a password recovery code.
  Future<bool> passwordRecoveryAvailable() => _api.get(
    '$_v1/auth/features',
    (data) => data is Map<String, dynamic> && data['passwordRecovery'] == true,
    options: _anonymous,
  );

  /// Trades the single-use ticket from the OAuth callback for a session.
  Future<AuthResult> exchangeOAuthTicket(String ticket) =>
      _api.post('$_v1/auth/oauth/exchange', _loginResult, body: {'ticket': ticket}, options: _anonymous);

  Future<AuthResult> register({
    required String username,
    required String email,
    required String password,
    required String name,
  }) => _api.post(
    '$_v1/auth/register',
    (data) => parseObject(
      data,
      (json) => AuthResult(json.requireString('token'), AppUser.fromJson(json.objectOrNull('user')!)),
    ),
    body: {'username': username, 'email': email, 'password': password, 'name': name},
    options: _anonymous,
  );

  /// [bearer] is passed explicitly right after login, before the session is stored.
  Future<AppUser> me({String? bearer}) => _api.get(
    '$_v1/auth/me',
    (data) => parseObject(data, AppUser.fromJson),
    options: bearer == null ? null : Options(extra: {'anonymous': true}, headers: {'Authorization': 'Bearer $bearer'}),
  );

  Future<String?> forgotPassword(String email) => _api.post(
    '$_v1/auth/forgot-password',
    (data) => data is Map<String, dynamic> ? data.stringOrNull('message') : null,
    body: {'email': email},
    options: _anonymous,
  );

  Future<void> resetPassword({required String username, required String token, required String newPassword}) =>
      _api.post(
        '$_v1/auth/reset-password',
        (_) {},
        body: {'username': username, 'recoveryToken': token, 'newPassword': newPassword},
        options: _anonymous,
      );

  Future<void> changePassword(String currentPassword, String newPassword) => _api.post(
    '$_v1/auth/change-password',
    (_) {},
    body: {'currentPassword': currentPassword, 'newPassword': newPassword},
  );

  Future<void> logout() => _api.post('$_v1/auth/logout', (_) {});

  Future<void> deleteAccount(String currentPassword) =>
      _api.post('$_v1/auth/delete-account', (_) {}, body: {'currentPassword': currentPassword});

  /// Replaces the profile picture; [jpegBytes] at most 2 MB.
  Future<AppUser> uploadAvatar(Uint8List jpegBytes) => _api.put(
    '$_v1/users/me/avatar',
    (data) => parseObject(data, AppUser.fromJson),
    body: {'contentType': 'image/jpeg', 'content': base64Encode(jpegBytes)},
  );

  Future<AppUser> updateProfile({required String name, String? bio, String? location, String? avatarUrl}) => _api.put(
    '$_v1/users/me',
    (data) => parseObject(data, AppUser.fromJson),
    body: {'name': name, 'bio': bio, 'location': location, 'avatarUrl': avatarUrl},
  );

  Future<AppUser> publicProfile(int id) => _api.get('$_v1/users/$id', (data) => parseObject(data, AppUser.fromJson));
}

class CatalogRepository {
  CatalogRepository(this._api);
  final ApiClient _api;

  /// The fixed category taxonomy, names in the request's language.
  Future<List<TaxonomyCategory>> taxonomy() =>
      _api.get('$_v1/categories', (data) => parseList(data, TaxonomyCategory.fromJson));

  Future<List<Collectible>> collectibles({String? category, CancelToken? cancelToken}) => _api.get(
    '$_v1/collectibles',
    (data) => parseList(data, Collectible.fromJson),
    query: category == null ? null : {'category': category},
    cancelToken: cancelToken,
  );

  Future<Collectible> collectible(int id) =>
      _api.get('$_v1/collectibles/$id', (data) => parseObject(data, Collectible.fromJson));

  Future<Collectible> create({
    required String name,
    required String description,
    required double value,
    required int communityId,
    String? category,
    int? eraYear,
    String? recognitionAnalysisId,
    String? conditionAssessmentId,
  }) => _api.post(
    '$_v1/collectibles',
    (data) => parseObject(data, Collectible.fromJson),
    body: {
      'name': name,
      'description': description,
      'value': value,
      'communityId': communityId,
      'category': ?category,
      'eraYear': ?eraYear,
      // Links the new piece to the scan that proposed it: the published listing
      // becomes a user-labelled example for that analysis.
      'recognitionAnalysisId': ?recognitionAnalysisId,
      // HU11: only the id. The server copies the score from its own assessment.
      'conditionAssessmentId': ?conditionAssessmentId,
    },
  );

  Future<Collectible> update(
    int id, {
    required String name,
    required String description,
    required double value,
    String? category,
    int? eraYear,
    String? primaryImageUrl,
  }) => _api.put(
    '$_v1/collectibles/$id',
    (data) => parseObject(data, Collectible.fromJson),
    body: {
      'name': name,
      'description': description,
      'value': value,
      'category': category,
      'eraYear': eraYear,
      'primaryImageUrl': primaryImageUrl,
    },
  );

  Future<void> delete(int id) => _api.delete('$_v1/collectibles/$id');

  Future<List<MediaAsset>> media(int collectibleId) => _api.get(
    '$_v1/media',
    (data) => parseList(data, MediaAsset.fromJson),
    query: {'ElementId': collectibleId, 'ElementType': 'collectible'},
  );

  Future<MediaAsset> uploadPhoto(int collectibleId, Uint8List jpegBytes, {void Function(int, int)? onProgress}) =>
      _api.post(
        '$_v1/media/upload',
        (data) => parseObject(data, MediaAsset.fromJson),
        body: {
          'mediaName': 'photo-${DateTime.now().millisecondsSinceEpoch}.jpg',
          'content': base64Encode(jpegBytes),
          'contentType': 'image/jpeg',
          'attachedToId': collectibleId,
          'attachedToType': 'collectible',
        },
        onSendProgress: onProgress,
      );

  Future<List<Comment>> comments(int collectibleId) =>
      _api.get('$_v1/collectibles/$collectibleId/comments', (data) => parseList(data, Comment.fromJson));

  Future<Comment> addComment(int collectibleId, String body) => _api.post(
    '$_v1/collectibles/$collectibleId/comments',
    (data) => parseObject(data, Comment.fromJson),
    body: {'body': body},
  );

  Future<List<Review>> reviews(int collectibleId) =>
      _api.get('$_v1/collectibles/$collectibleId/reviews', (data) => parseList(data, Review.fromJson));

  Future<void> deleteReview(int id) => _api.delete('$_v1/reviews/$id');

  Future<Review> addReview(int collectibleId, String content, int rating) => _api.post(
    '$_v1/collectibles/$collectibleId/reviews',
    (data) => parseObject(data, Review.fromJson),
    body: {'collectibleId': collectibleId, 'content': content, 'rating': rating},
  );
}

/// The signed-in user's server-side lists and notifications.
class MeRepository {
  MeRepository(this._api);
  final ApiClient _api;

  List<int> _ids(Object? data) => data is Map<String, dynamic> && data['ids'] is List
      ? [
          for (final id in data['ids'] as List)
            if (id is num) id.toInt(),
        ]
      : const [];

  /// [list] is `favorites` (piece ids) or `watchlist` (auction ids).
  Future<List<int>> list(String list) => _api.get('$_v1/users/me/$list', _ids);

  Future<void> add(String list, int id) => _api.put('$_v1/users/me/$list/$id', (_) {});

  Future<void> remove(String list, int id) => _api.delete('$_v1/users/me/$list/$id');

  /// Uploads what the phone saved and returns the merged server list.
  Future<List<int>> sync(String list, Iterable<int> ids) =>
      _api.post('$_v1/users/me/$list/sync', _ids, body: {'ids': ids.toList()});

  Future<({List<ServerNotification> items, bool hasNext})> notifications({int page = 0, int size = 50}) => _api.get(
    '$_v1/users/me/notifications',
    (data) => data is Map<String, dynamic>
        ? (items: parseList(data['items'], ServerNotification.fromJson), hasNext: data['hasNext'] == true)
        : (items: <ServerNotification>[], hasNext: false),
    query: {'page': page, 'size': size},
  );

  Future<void> markNotificationRead(int id) => _api.post('$_v1/users/me/notifications/$id/read', (_) {});

  Future<void> markAllNotificationsRead() => _api.post('$_v1/users/me/notifications/read-all', (_) {});
}

/// A notification written by the server (bids, auction results).
class ServerNotification {
  const ServerNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.createdAt,
    required this.read,
    this.targetType,
    this.targetId,
  });

  final int id;
  final String type;
  final String title;
  final String body;
  final DateTime createdAt;
  final bool read;
  final String? targetType;
  final int? targetId;

  factory ServerNotification.fromJson(JsonMap json) => ServerNotification(
    id: json.requireInt('id'),
    type: json.stringOrNull('type') ?? '',
    title: json.stringOrNull('title') ?? '',
    body: json.stringOrNull('body') ?? '',
    createdAt: json.dateOrNull('createdAt') ?? DateTime.now(),
    read: json.boolOr('read'),
    targetType: json.stringOrNull('targetType'),
    targetId: json.intOrNull('targetId'),
  );
}

class AuctionRepository {
  AuctionRepository(this._api);
  final ApiClient _api;

  Future<List<Auction>> auctions() => _api.get('$_v1/auctions', (data) => parseList(data, Auction.fromJson));

  Future<Auction> auction(int id) => _api.get('$_v1/auctions/$id', (data) => parseObject(data, Auction.fromJson));

  /// The backend files the auction under the collectible's own community.
  Future<Auction> create({required int collectibleId, required double startingPrice, required DateTime deadline}) =>
      _api.post(
        '$_v1/auctions',
        (data) => parseObject(data, Auction.fromJson),
        body: {
          'collectibleId': collectibleId,
          'startingPrice': startingPrice,
          'deadline': deadline.toUtc().toIso8601String(),
        },
      );

  Future<Bid> placeBid(int auctionId, double amount) => _api.post(
    '$_v1/auctions/bids',
    (data) => parseObject(data, Bid.fromJson),
    body: {'auctionId': auctionId, 'amount': amount},
  );

  Future<void> cancel(int auctionId) => _api.delete('$_v1/auctions/$auctionId');

  /// Live updates (Server-Sent Events) for one auction or several (up to 50).
  Stream<SseEvent> liveEvents(List<int> ids, {bool single = false, CancelToken? cancelToken}) => single
      ? _api.events('$_v1/auctions/${ids.single}/events', cancelToken: cancelToken)
      : _api.events('$_v1/auctions/events', query: {'ids': ids.join(',')}, cancelToken: cancelToken);
}

/// HU05: fixed-price sales. No payment goes through the app: the server records the purchase and
/// both confirmations, and the piece changes owner when both sides have confirmed.
class SaleRepository {
  SaleRepository(this._api);
  final ApiClient _api;

  static const pageSize = 50;

  /// Newest first, [pageSize] per page; [page] starts at 0.
  Future<List<Sale>> active({int page = 0}) =>
      _api.get('$_v1/sales', (data) => parseList(data, Sale.fromJson), query: {'limit': pageSize, 'page': page});

  Future<Sale> sale(int id) => _api.get('$_v1/sales/$id', (data) => parseObject(data, Sale.fromJson));

  /// [role] is `buyer` (bought or reserved) or `seller` (listed).
  Future<List<Sale>> mine(String role) =>
      _api.get('$_v1/sales/mine', (data) => parseList(data, Sale.fromJson), query: {'role': role});

  Future<Sale> create({required int collectibleId, required double price}) => _api.post(
    '$_v1/sales',
    (data) => parseObject(data, Sale.fromJson),
    body: {'collectibleId': collectibleId, 'price': price},
  );

  Future<Sale> purchase(int id) => _transition(id, 'purchase');
  Future<Sale> confirmDelivery(int id) => _transition(id, 'confirm-delivery');
  Future<Sale> confirmReceipt(int id) => _transition(id, 'confirm-receipt');
  Future<Sale> cancel(int id) => _transition(id, 'cancel');

  Future<Sale> _transition(int id, String action) =>
      _api.post('$_v1/sales/$id/$action', (data) => parseObject(data, Sale.fromJson));
}

/// HU07: exchanging one's own piece for another collector's. The server keeps every rule.
class ExchangeRepository {
  ExchangeRepository(this._api);
  final ApiClient _api;

  Future<Exchange> propose({required int offeredCollectibleId, required int requestedCollectibleId, String? message}) =>
      _api.post(
        '$_v1/exchanges',
        (data) => parseObject(data, Exchange.fromJson),
        body: {
          'offeredCollectibleId': offeredCollectibleId,
          'requestedCollectibleId': requestedCollectibleId,
          'message': ?message,
        },
      );

  /// Newest first, both the ones I proposed and the ones I received.
  Future<List<Exchange>> mine() => _api.get('$_v1/exchanges/mine', (data) => parseList(data, Exchange.fromJson));

  Future<Exchange> exchange(int id) => _api.get('$_v1/exchanges/$id', (data) => parseObject(data, Exchange.fromJson));

  Future<Exchange> accept(int id) => _answer(id, 'accept');
  Future<Exchange> reject(int id) => _answer(id, 'reject');
  Future<Exchange> cancel(int id) => _answer(id, 'cancel');

  Future<Exchange> _answer(int id, String action) =>
      _api.post('$_v1/exchanges/$id/$action', (data) => parseObject(data, Exchange.fromJson));
}

/// HU09: ratings between the two sides of a finished operation, and the reputation they add up to.
class RatingRepository {
  RatingRepository(this._api);
  final ApiClient _api;

  Future<RatingEligibility> eligibility(RatingOperation operation, int operationId) => _api.get(
    '$_v1/ratings/eligibility',
    (data) => parseObject(data, RatingEligibility.fromJson),
    query: {'operationType': operation.name, 'operationId': operationId},
  );

  Future<Rating> create({
    required RatingOperation operation,
    required int operationId,
    required int score,
    String? comment,
  }) => _api.post(
    '$_v1/ratings',
    (data) => parseObject(data, Rating.fromJson),
    body: {'operationType': operation.name, 'operationId': operationId, 'score': score, 'comment': ?comment},
  );

  /// Replaces the rating: a null [comment] removes the one it had.
  Future<Rating> update(int id, {required int score, String? comment}) => _api.put(
    '$_v1/ratings/$id',
    (data) => parseObject(data, Rating.fromJson),
    body: {'score': score, 'comment': comment},
  );

  Future<Reputation> reputation(int userId) =>
      _api.get('$_v1/users/$userId/reputation', (data) => parseObject(data, Reputation.fromJson));
}

class CommunityRepository {
  CommunityRepository(this._api);
  final ApiClient _api;

  Future<List<Community>> communities() => _api.get('$_v1/communities', (data) => parseList(data, Community.fromJson));

  Future<List<Community>> search(String term) =>
      _api.get('$_v1/communities/search', (data) => parseList(data, Community.fromJson), query: {'SearchTerm': term});

  Future<List<Community>> joinedBy(int userId) =>
      _api.get('$_v1/communities/user/$userId', (data) => parseList(data, Community.fromJson));

  Future<Community> community(int id) =>
      _api.get('$_v1/communities/$id', (data) => parseObject(data, Community.fromJson));

  Future<Community> create(String name, String description) => _api.post(
    '$_v1/communities',
    (data) => parseObject(data, Community.fromJson),
    body: {'name': name, 'description': description},
  );

  /// Founder only. The cover image is kept.
  Future<Community> update(int id, {required String name, required String description}) => _api.put(
    '$_v1/communities/$id',
    (data) => parseObject(data, Community.fromJson),
    body: {'name': name, 'description': description},
  );

  /// Founder only; the server refuses a community with auctions.
  Future<void> delete(int id) => _api.delete('$_v1/communities/$id');

  Future<void> join(int id) => _api.post('$_v1/communities/$id/join', (_) {});

  Future<void> leave(int id) => _api.delete('$_v1/communities/$id/join');

  Future<List<FeedItem>> feed(int id, {String? query}) => _api.get(
    '$_v1/communities/$id/feed',
    (data) => parseList(data, FeedItem.fromJson),
    query: query == null || query.trim().isEmpty ? null : {'query': query.trim()},
  );

  Future<Post> createPost({required int communityId, required String title, required String content}) => _api.post(
    '$_v1/posts',
    (data) => parseObject(data, Post.fromJson),
    body: {'communityId': communityId, 'title': title, 'content': content},
  );

  Future<Post> post(int id) => _api.get('$_v1/posts/$id', (data) => parseObject(data, Post.fromJson));

  Future<Post> updatePost(int id, {required String title, required String content}) => _api.put(
    '$_v1/posts/$id',
    (data) => parseObject(data, Post.fromJson),
    body: {'title': title, 'content': content},
  );

  Future<void> deletePost(int id) => _api.delete('$_v1/posts/$id');

  /// Works for comments on notes and on pieces; only the author may.
  Future<void> deleteComment(int id) => _api.delete('$_v1/comments/$id');

  Future<List<Comment>> postComments(int postId) =>
      _api.get('$_v1/posts/$postId/comments', (data) => parseList(data, Comment.fromJson));

  Future<Comment> addPostComment(int postId, String body) =>
      _api.post('$_v1/posts/$postId/comments', (data) => parseObject(data, Comment.fromJson), body: {'body': body});
}

class RecognitionRepository {
  RecognitionRepository(this._api);
  final ApiClient _api;

  Future<bool> isEnabled() =>
      _api.get('$_v1/recognition/status', (data) => data is Map<String, dynamic> && data.boolOr('enabled'));

  Future<RecognitionResult> analyze(
    Uint8List jpegBytes, {
    required String idempotencyKey,
    bool trainingConsent = false,
    CancelToken? cancelToken,
    void Function(int, int)? onProgress,
  }) => _api.post(
    '$_v1/recognition/analyze',
    (data) => parseObject(data, RecognitionResult.fromJson),
    body: FormData.fromMap({
      'image': MultipartFile.fromBytes(jpegBytes, filename: 'scan.jpg', contentType: DioMediaType('image', 'jpeg')),
      // Without it the server must discard the photo after answering.
      'training_consent': trainingConsent.toString(),
    }),
    options: Options(
      headers: {'Idempotency-Key': idempotencyKey},
      sendTimeout: AppConfig.recognitionTimeout,
      receiveTimeout: AppConfig.recognitionTimeout,
    ),
    cancelToken: cancelToken,
    onSendProgress: onProgress,
  );

  /// HU11: the condition of a piece from exactly five photos. The server does not keep them.
  Future<ConditionAssessment> assessCondition(
    List<Uint8List> jpegPhotos, {
    required String idempotencyKey,
    CancelToken? cancelToken,
  }) {
    final form = FormData();
    for (final (index, bytes) in jpegPhotos.indexed) {
      // The same part name five times, which is what the server reads as a list.
      form.files.add(
        MapEntry(
          'images',
          MultipartFile.fromBytes(
            bytes,
            filename: 'condition-${index + 1}.jpg',
            contentType: DioMediaType('image', 'jpeg'),
          ),
        ),
      );
    }
    return _api.post(
      '$_v1/recognition/condition',
      (data) => parseObject(data, ConditionAssessment.fromJson),
      body: form,
      options: Options(
        headers: {'Idempotency-Key': idempotencyKey},
        sendTimeout: AppConfig.recognitionTimeout,
        receiveTimeout: AppConfig.recognitionTimeout,
      ),
      cancelToken: cancelToken,
    );
  }

  /// Tells the backend whether an analysis was right. Last answer wins on the
  /// server, so sending again for the same analysis replaces the earlier one.
  Future<void> sendFeedback(String analysisId, RecognitionFeedback feedback) =>
      _api.post('$_v1/recognition/${Uri.encodeComponent(analysisId)}/feedback', (_) {}, body: feedback.toJson());

  /// The user's own analyses kept by the server, newest first.
  Future<RecognitionHistoryPage> history({int page = 0, int size = 30}) => _api.get(
    '$_v1/recognition/history',
    (data) => parseObject(data, RecognitionHistoryPage.fromJson),
    query: {'page': page, 'size': size},
  );

  /// Withdraws training consent on the server: deletes the photos and answers
  /// kept for training. Safe to repeat.
  Future<TrainingDataDeletion> deleteTrainingData() =>
      _api.deleteParsed('$_v1/recognition/training-data', (data) => parseObject(data, TrainingDataDeletion.fromJson));
}
