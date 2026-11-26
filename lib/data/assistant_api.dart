import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../domain/evaluation.dart';
import 'evaluation_api.dart';

class AssistantRequestFailed implements Exception {
  const AssistantRequestFailed({this.canRetry = true});
  final bool canRetry;
}

class AssistantApi {
  AssistantApi(this.baseUrl, {this._client});

  final String baseUrl;
  final http.Client? _client;
  static const maxChatMessageLength = 1600;
  static const chatLengthError = 'Shorten your message to 1,600 characters.';
  static const _maxCachedExtractions = 32;
  final _extractions = <Digest, ListingExtraction>{};
  final _pendingExtractions = <Digest, Future<ListingExtraction>>{};

  static const _fields = {
    'model': 'Model',
    'storage': 'Storage',
    'asking_price': 'Asking price',
    'battery_health': 'Battery health',
    'network_lock': 'Network lock',
    'activation_lock': 'Activation lock',
    'listed_condition': 'Listed condition',
    'screen_condition': 'Screen condition',
    'warranty': 'Warranty',
    'repairs': 'Repairs',
    'known_defects': 'Known defects',
    'inclusions': 'Inclusions',
    'location': 'Location',
  };
  static const _chatDetails = ['warranty', 'location'];

  Future<ListingExtraction> extract(Uint8List image) =>
      extractScreenshots([image]);

  Future<ListingExtraction> extractScreenshots(List<Uint8List> images) async {
    final screenshots = List<Uint8List>.of(images);
    if (screenshots.isEmpty || screenshots.length > maxListingScreenshots) {
      throw const AssistantRequestFailed(canRetry: false);
    }
    if (screenshots.any((image) => image.length > 3 * 1024 * 1024)) {
      throw const AssistantRequestFailed(canRetry: false);
    }
    final key = sha256.convert([
      for (final screenshot in screenshots) ...sha256.convert(screenshot).bytes,
    ]);
    final cached = _extractions.remove(key);
    if (cached != null) {
      _extractions[key] = cached;
      return cached;
    }
    return _pendingExtractions.putIfAbsent(key, () async {
      try {
        final result = await _post(
          'extractions',
          screenshots.length == 1
              ? {'image_base64': base64Encode(screenshots.single)}
              : {'images_base64': screenshots.map(base64Encode).toList()},
          (data) {
            final values = data['fields'] as Map<String, dynamic>;
            final conflicts =
                (data['conflicts'] as Map<String, dynamic>?) ?? const {};
            return ListingExtraction(
              Map.unmodifiable({
                for (final entry in values.entries)
                  ?_fields[entry.key]: entry.value as String,
              }),
              data['price_needs_confirmation'] as bool,
              List.unmodifiable(data['notes'] as List),
              readings: ListingReading.decode(data['readings'] as List?),
              conflicts: {
                for (final entry in conflicts.entries)
                  ?_fields[entry.key]: [
                    for (final choice
                        in (entry.value as List).cast<Map<String, dynamic>>())
                      (
                        value: choice['value'] as String,
                        screenshot: choice['screenshot'] as int,
                      ),
                  ],
              },
            );
          },
        );
        if (result.values.isNotEmpty || result.conflicts.isNotEmpty) {
          _extractions[key] = result;
          if (_extractions.length > _maxCachedExtractions) {
            _extractions.remove(_extractions.keys.first);
          }
        }
        return result;
      } finally {
        _pendingExtractions.remove(key);
      }
    });
  }

  Future<ListingChatReply> chat(Session session, String message) async {
    if (message.runes.length > maxChatMessageLength) {
      throw const AssistantRequestFailed(canRetry: false);
    }
    final listing = session.listing;
    final history = session.messages.reversed
        .where(
          (turn) =>
              turn.text.isNotEmpty &&
              !identical(turn, session.replyingTo.value),
        )
        .take(6)
        .toList()
        .reversed;
    return _post(
      'chat',
      {
        'listing': {
          ...EvaluationApi.listingPayload(listing),
          for (final key in _chatDetails)
            if (listing.value(_fields[key]!) != 'Unknown')
              key: listing.value(_fields[key]!),
        },
        'message': message,
        'history': [
          for (final turn in history)
            {
              'role': turn.buyer ? 'user' : 'assistant',
              'content': String.fromCharCodes(
                turn.text.runes.take(maxChatMessageLength),
              ),
            },
        ],
      },
      (data) {
        final reply = (data['reply'] as String).trim();
        if (reply.isEmpty) throw const FormatException('Empty chat reply');
        return ListingChatReply(reply, [
          for (final item
              in (data['updates'] as List).cast<Map<String, dynamic>>())
            if (_fields[item['field']] case final field?)
              ListingUpdate(
                field,
                item['value'] as String,
                evidence: item['evidence'] as String,
                source: 'Reported in chat',
              ),
        ]);
      },
    );
  }

  Future<T> _post<T>(
    String route,
    Map<String, Object?> body,
    T Function(Map<String, dynamic>) decode,
  ) async {
    final extracting = route == 'extractions';
    try {
      final base = Uri.parse(baseUrl);
      final url = base.replace(
        path: '${base.path.replaceFirst(RegExp(r'/+$'), '')}/v1/$route',
      );
      final post = _client?.post ?? http.post;
      final response = await post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ).timeout(Duration(seconds: extracting ? 25 : 20));
      if (response.statusCode != 200) {
        throw AssistantRequestFailed(
          canRetry:
              !extracting ||
              !const {400, 413, 415, 422}.contains(response.statusCode),
        );
      }
      return decode(
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } on TimeoutException {
      throw const AssistantRequestFailed();
    } on http.ClientException {
      throw const AssistantRequestFailed();
    } on FormatException {
      throw const AssistantRequestFailed();
    } on TypeError {
      throw const AssistantRequestFailed();
    } on ArgumentError {
      throw const AssistantRequestFailed();
    }
  }
}
