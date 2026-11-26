import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:price_check/data/assistant_api.dart';
import 'package:price_check/domain/evaluation.dart'
    show Listing, Message, Session;

http.Response extractionResponse(Map<String, String> fields) => http.Response(
  jsonEncode({
    'fields': fields,
    'price_needs_confirmation': true,
    'notes': ['Check the amount.'],
  }),
  200,
);

void main() {
  test('follow-up chat sends the full earlier explanation', () async {
    final explanation =
        '${List.filled(18, 'Here is a detail from the listing. ').join()}${List.filled(6, 'This also affects its price. ').join()}Keep the last check.';
    expect(explanation.length, greaterThan(800));
    final session = Session(Listing.demo())..messages.add(Message(explanation));
    final client = MockClient((request) async {
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      expect(payload['message'], 'Bakit?');
      expect(payload['history'], [
        {'role': 'assistant', 'content': explanation},
      ]);
      return http.Response('{"reply":"Here is why.","updates":[]}', 200);
    });
    addTearDown(client.close);
    final assistant = AssistantApi('http://localhost:8000', client: client);
    expect((await assistant.chat(session, 'Bakit?')).text, 'Here is why.');
  });

  test(
    'identical screenshots share the request and reuse successful results',
    () async {
      final reply = Completer<http.Response>();
      var calls = 0;
      final client = MockClient((_) {
        calls++;
        return reply.future;
      });
      addTearDown(client.close);
      final assistant = AssistantApi('http://localhost:8000', client: client);
      final sameImage = Uint8List.fromList([1, 2, 3]);

      final first = assistant.extract(sameImage);
      final second = assistant.extract(Uint8List.fromList(sameImage));
      reply.complete(extractionResponse({'asking_price': '22000'}));
      await Future.wait([first, second]);
      final cached = await assistant.extract(sameImage);
      expect(cached.values, {'Asking price': '22000'});
      expect(cached.confirmPrice, isTrue);
      expect(cached.notes, ['Check the amount.']);
      expect(calls, 1);

      await assistant.extract(Uint8List.fromList([1, 2, 4]));
      await AssistantApi(
        'http://localhost:8000',
        client: client,
      ).extract(sameImage);
      expect(calls, 3);
    },
  );

  test('timed-out and empty extractions can be retried', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return switch (calls) {
        1 => http.Response('{"detail":"AI took too long to respond."}', 504),
        2 => extractionResponse({}),
        _ => extractionResponse({'model': 'iPhone 15'}),
      };
    });
    addTearDown(client.close);
    final assistant = AssistantApi('http://localhost:8000', client: client);
    final image = Uint8List.fromList([1, 2, 3]);

    await expectLater(
      assistant.extract(image),
      throwsA(isA<AssistantRequestFailed>()),
    );
    expect((await assistant.extract(image)).values, isEmpty);
    expect((await assistant.extract(image)).values, {'Model': 'iPhone 15'});
    expect((await assistant.extract(image)).values, {'Model': 'iPhone 15'});
    expect(calls, 3);
  });
}
