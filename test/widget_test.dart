import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:price_check/data/assistant_api.dart';
import 'package:price_check/data/evaluation_api.dart';
import 'package:price_check/ui/app.dart';
import 'package:price_check/domain/evaluation.dart' show Listing, pesos;

final appliedChangesToast = find.byKey(const ValueKey('applied-changes-toast'));

Finder changeConfirmation(String message) =>
    find.descendant(of: appliedChangesToast, matching: find.text(message));

Future<void> tapText(WidgetTester t, String text) async {
  final finder = find.text(text);
  if (finder.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      finder,
      240,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder.first);
  await t.pumpAndSettle();
}

Future<void> openHistory(WidgetTester t) async {
  await t.tap(find.byTooltip('Open history'));
  await t.pumpAndSettle();
}

Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
  await t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/previews').create(recursive: true);
    await File('build/previews/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> expectDealMascot(
  WidgetTester t,
  String file, {
  String key = 'deal-verdict-mascot',
}) async {
  final mascot = find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byType(Image),
  );
  final image = t.widget<Image>(mascot);
  expect((image.image as ResizeImage).imageProvider, AssetImage(file));
  expect(image.fit, BoxFit.contain);
  await t.runAsync(() => precacheImage(image.image, t.element(mascot)));
  await t.pumpAndSettle();
}

Future<void> openFixture(WidgetTester t, Listing listing) async {
  Navigator.of(
    t.element(find.byType(StartScreen)),
  ).push(MaterialPageRoute<void>(builder: (_) => ReviewScreen(draft: listing)));
  await t.pumpAndSettle();
}

void mockScreenshotPicker(String? Function() choose) {
  mockScreenshotBatchPicker(() => [?choose()]);
}

void mockScreenshotBatchPicker(List<String> Function() choose) {
  const channel = MethodChannel('plugins.flutter.io/image_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    expect(['pickImage', 'pickMultiImage'], contains(call.method));
    final selected = choose();
    return call.method == 'pickImage' ? selected.firstOrNull : selected;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Future<void> pickScreenshot(WidgetTester t, String label) async {
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(
      (widget) => widget is FilledButton || widget is TextButton,
    ),
  );
  final picker = t.widget<ButtonStyleButton>(button).onPressed;
  await t.runAsync(() async {
    await (picker! as Future<void> Function())();
    await Future<void>.delayed(Duration.zero);
  });
  await t.pump();
}

void main() {
  testWidgets('wide layouts use the window and reflow on resize', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 820);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final preview = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(key: preview, child: const PriceCheckApp()),
    );
    await t.pumpAndSettle();
    final heading = find.text('Got a second hand iPhone to check?');
    final upload = find.widgetWithText(FilledButton, 'Upload screenshots');
    expect(t.getTopRight(heading).dx, lessThan(t.getTopLeft(upload).dx));
    expect(t.getSize(upload).width, greaterThan(500));
    await t.runAsync(
      () => Future.wait([
        for (final key in ['home-wordmark', 'home-upload-mascot'])
          precacheImage(
            t.widget<Image>(find.byKey(ValueKey(key))).image,
            t.element(find.byKey(ValueKey(key))),
          ),
      ]),
    );
    await t.pumpAndSettle();
    await capture(t, preview, 'home-1280');

    t.view.physicalSize = const Size(820, 900);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(upload.hitTestable(), findsOneWidget);
    expect(find.text('Enter details manually').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(1280, 820);
    await t.pumpAndSettle();

    await openFixture(t, Listing.demo());
    final asking = find.text('Asking price');
    final battery = find.text('Battery health');
    expect(t.getTopRight(asking).dx, lessThan(t.getTopLeft(battery).dx));
    await tapText(t, 'Asking price');
    await t.enterText(find.byType(TextField), '22500');
    await tapText(t, 'Save detail');
    await t.pumpAndSettle();
    await capture(t, preview, 'review-1280');

    await tapText(t, 'Compare price');
    final verdict = find.text('Fair Price');
    final details = find.text('Listing details');
    expect(t.getTopRight(verdict).dx, lessThan(t.getTopLeft(details).dx));
    await expectDealMascot(t, 'assets/fair_price.png');
    await capture(t, preview, 'evaluation-1280');
    await tapText(t, '12 compared listings');
    final median = find.text('Median asking price');
    final listings = find.text('Sample listings');
    expect(t.getTopRight(median).dx, lessThan(t.getTopLeft(listings).dx));
    await tapText(t, 'How we matched');
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();

    await tapText(t, 'Ask about this listing');
    final composer = find.byType(TextField);
    expect(t.getSize(composer).width, greaterThan(700));
    await t.enterText(composer, 'Does the battery affect the price?');
    t.view.physicalSize = const Size(390, 820);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(composer).controller!.text, contains('battery'));
    await t.tap(find.byTooltip('Send message'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back to evaluation'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(details).dy, greaterThan(t.getBottomLeft(verdict).dy));
    expect(find.text('₱22,500'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('collected and generated matches show their sources at 320', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 740);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);

    final client = MockClient((request) async {
      expect(request.url.path, '/v1/evaluations');
      return http.Response(
        jsonEncode({
          'status': 'compared',
          'source': 'supplemented_data',
          'minimum_matches': 8,
          'matched_count': 8,
          'recency_days': 90,
          'comparison': {
            'low': 17000,
            'high': 20000,
            'median': 18500,
            'difference': 0,
          },
          'filters': [],
          'warnings': [],
          'seller_questions': [],
          'matches': [
            for (int index = 0; index < 8; index++)
              {
                'id': 'listing-$index',
                'source': index == 1 ? 'generated' : 'collected',
                'asking_price': 17000 + index * 500,
                'location': 'Manila',
                'model': 'iPhone 13',
                'storage': '128 GB',
                'age_days': index == 1 ? 4 : null,
              },
          ],
        }),
        200,
      );
    });
    addTearDown(client.close);
    await t.pumpWidget(
      PriceCheckApp(
        evaluate: EvaluationApi(
          'http://localhost:8000',
          client: client,
        ).evaluate,
      ),
    );
    await openFixture(t, Listing.demo());
    await tapText(t, 'Compare price');
    final sourceCounts = find.text(
      '7 collected listings · 1 generated example',
    );
    expect(sourceCounts, findsNothing);
    await tapText(t, '8 compared listings');
    expect(sourceCounts, findsNothing);
    expect(find.text('8 matches'), findsOneWidget);
    expect(find.text('Listings used'), findsOne);
    expect(find.text('Collected listing · Age unknown'), findsWidgets);
    expect(find.text('Generated example · 4 days ago'), findsOne);
    expect(t.takeException(), isNull);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Inter')
      ..addFont(
        File('assets/Inter.ttf')
            .readAsBytes()
            .then((b) => ByteData.sublistView(b)),
      );
    await loader.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  testWidgets(
    'price breakdown explains an unavailable repair estimate and can retry',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const repair = 'Aftermarket screen replacement';
      const repairNote = 'Assumes a working aftermarket display.';
      const unavailable = 'The AI repair estimate is temporarily unavailable.';
      const inclusions = 'Generic cable, MagSafe charger, Earbuds';
      var repairEstimateAvailable = false;
      final client = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'status': 'compared',
            'minimum_matches': 8,
            'matched_count': 8,
            'recency_days': 90,
            'matches': [
              for (var i = 0; i < 8; i++)
                {
                  'id': 'sample-$i',
                  'asking_price': 15000 + i * 250,
                  'age_days': 15,
                  'location': 'Manila',
                  'model': 'iPhone 13',
                  'storage': '128 GB',
                  'repairs': 'No repairs',
                },
            ],
            'comparison': {
              'low': repairEstimateAvailable ? 14000 : 14600,
              'high': repairEstimateAvailable ? 16000 : 16600,
              'median': repairEstimateAvailable ? 15000 : 15600,
              'difference': 0,
            },
            'ai_estimate_unavailable': !repairEstimateAvailable,
            'repair_impact': {
              'label': jsonDecode(request.body)['repairs'],
              'status': repairEstimateAvailable ? 'adjusted' : 'verify',
              'note': repairEstimateAvailable
                  ? repairNote
                  : 'Ask for the Parts and Service History.',
              if (repairEstimateAvailable) ...{
                'amount': 600,
                'reference_low': 15000,
                'reference_high': 17000,
              } else
                'reason': unavailable,
            },
            'defect_comparison': {
              'defect': 'Speaker issue',
              'method': 'ai_adjusted',
              'adjustment': {
                'deduction': 400,
                'reference_low': 15000,
                'reference_high': 17000,
                'lines': [
                  {
                    'faults': ['Speaker issue'],
                    'amount': 400,
                    'note': 'Assumes a faulty loudspeaker.',
                  },
                ],
              },
            },
            'defect_impacts': [
              {'label': 'Speaker issue', 'status': 'adjusted'},
            ],
            'accessory_values': [
              {'label': 'Generic cable', 'status': 'included'},
              {
                'label': 'MagSafe charger',
                'status': 'estimated',
                'amount': 1200,
                'observations': 3,
              },
              {
                'label': 'Earbuds',
                'status': 'unestimated',
                'note': 'Ask for the exact model.',
              },
              {'label': 'Earpads', 'status': 'seller_stated', 'amount': 1000},
              {
                'label': 'Spare case',
                'status': 'optional_add_on',
                'amount': 250,
              },
              {
                'label': 'Sony WH-1000XM4',
                'status': 'ai_estimated',
                'low': 3200,
                'high': 4500,
                'note': 'Assumes a working used unit.',
              },
            ],
            'filters': [],
            'warnings': [],
            'seller_questions': [],
          }),
          200,
        ),
      );
      addTearDown(client.close);
      final preview = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: preview,
          child: PriceCheckApp(
            evaluate: EvaluationApi(
              'http://localhost:8000',
              client: client,
            ).evaluate,
          ),
        ),
      );
      await openFixture(
        t,
        Listing.demo()
          ..set('Asking price', '15500')
          ..set('Known defects', 'Speaker not working')
          ..set('Repairs', repair)
          ..set('Inclusions', inclusions),
      );
      await tapText(t, 'Compare price');
      await tapText(t, 'Price breakdown');
      await t.scrollUntilVisible(
        find.text('The price range excludes a repair deduction.'),
        140,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Repair deduction'), findsOneWidget);
      expect(find.text('−₱600'), findsNothing);
      repairEstimateAvailable = true;
      await tapText(t, 'Retry AI estimate');
      expect(find.text('₱14,000–₱16,000'), findsOneWidget);
      expect(find.text('Estimated range'), findsOneWidget);
      final session = t
          .widget<EvaluationScreen>(find.byType(EvaluationScreen))
          .session;
      expect(session.evaluation.uses('Repairs'), isTrue);
      expect(session.evaluation.uses('Inclusions'), isFalse);
      expect(session.listing.value('Inclusions'), inclusions);
      expect(
        EvaluationApi.listingPayload(session.listing)['inclusions'],
        inclusions,
      );
      await tapText(t, 'Price breakdown');
      expect(find.text('₱15,000–₱17,000'), findsOneWidget);
      expect(
        find.text('No reported defects · No reported repairs'),
        findsOneWidget,
      );
      expect(find.text('−₱600'), findsOneWidget);
      expect(find.text('−₱400'), findsOneWidget);
      expect(find.text('−₱1,000'), findsOneWidget);
      await capture(t, preview, 'repair-price-breakdown-320');
      expect(find.text(repairNote), findsNothing);
      await t.scrollUntilVisible(
        find.text('Accessory value'),
        125,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Generic cable'), findsOneWidget);
      expect(find.text('Included'), findsOneWidget);
      expect(find.text('₱1,200'), findsOneWidget);
      expect(find.text('From 3 recent used asking prices'), findsOneWidget);
      final unestimated = find.text('Value unestimated');
      await t.scrollUntilVisible(
        unestimated,
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(unestimated.hitTestable(), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Seller-stated value'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('₱1,000'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Optional add-on · Extra charge'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('₱250'), findsOneWidget);
      await t.scrollUntilVisible(
        find.textContaining('AI-estimated used value'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('₱3,200–₱4,500'), findsOneWidget);
      expect(t.takeException(), isNull);
      await tapText(t, repair);
      expect(find.text(repairNote), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'price breakdown expands per deduction and goes full screen at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const notes = 'Broken screen, Speakers crackle during calls';
      var requests = 0;
      final client = MockClient((request) async {
        requests += 1;
        expect(request.url.path, '/v1/evaluations');
        expect(jsonDecode(request.body)['known_defects'], notes);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'status': 'compared',
              'minimum_matches': 8,
              'matched_count': 12,
              'recency_days': 90,
              'matches': [
                for (var i = 0; i < 12; i++)
                  {
                    'id': 'sample-$i',
                    'asking_price': 14000 + i * 240,
                    'age_days': 15,
                    'location': 'Manila',
                    'model': 'iPhone 13',
                    'storage': '128 GB',
                  },
              ],
              'comparison': {
                'low': 13875,
                'high': 16024,
                'median': 15100,
                'difference': 476,
              },
              'defect_comparison': {
                'defect': 'Screen damage, Speakers crackle during calls',
                'method': 'ai_adjusted',
                'adjustment': {
                  'deduction': 850,
                  'reference_low': 14725,
                  'reference_high': 16874,
                  'lines': [
                    {
                      'faults': ['Screen damage'],
                      'amount': 200,
                      'note': 'Assumes the display and touch still work.',
                    },
                    {
                      'faults': ['Speakers crackle during calls'],
                      'amount': 650,
                      'note': 'Assumes the noise occurs only on calls.',
                    },
                  ],
                },
              },
              'defect_impacts': [
                {'label': 'Screen damage', 'status': 'adjusted'},
                {
                  'label': 'Speakers crackle during calls',
                  'status': 'adjusted',
                },
              ],
              'verdict': {
                'kind': 'reported_defects',
                'headline': 'Priced High',
                'summary': notes,
              },
              'filters': [],
              'warnings': [],
              'seller_questions': [],
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);
      final preview = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: preview,
          child: PriceCheckApp(
            evaluate: EvaluationApi(
              'http://localhost:8000',
              client: client,
            ).evaluate,
          ),
        ),
      );
      await openFixture(
        t,
        Listing.demo()
          ..set('Asking price', '16500')
          ..set('Battery health', '100')
          ..set('Listed condition', 'Good')
          ..set('Known defects', notes),
      );
      await tapText(t, 'Compare price');
      expect(requests, 1);
      expect(find.text('Priced High'), findsOneWidget);
      expect(find.text('₱13,875–₱16,024'), findsOneWidget);
      expect(find.text('Base range'), findsNothing);
      expect(find.text('−₱200'), findsNothing);
      expect(
        find.text('Assumes the display and touch still work.'),
        findsNothing,
      );
      await expectDealMascot(t, 'assets/priced_high.png');
      await capture(t, preview, 'evaluation-summary-320');

      await tapText(t, 'Price breakdown');
      expect(find.text('Base range'), findsOneWidget);
      expect(find.text('AI defect estimates'), findsOneWidget);
      expect(find.text('−₱200'), findsOneWidget);
      expect(find.text('−₱650'), findsOneWidget);
      expect(find.text('−₱850'), findsOneWidget);
      expect(find.text('Total deduction').hitTestable(), findsOneWidget);
      expect(find.text('See 12 compared listings →'), findsNothing);
      expect(
        find.text('Assumes the display and touch still work.'),
        findsNothing,
      );
      final expand = find.byTooltip('Expand price breakdown');
      final initialTop = t.getTopLeft(expand).dy;
      await capture(t, preview, 'price-breakdown-320');
      await t.tap(expand);
      await t.pumpAndSettle();
      final collapse = find.byTooltip('Collapse price breakdown');
      final fullScreenTop = t.getTopLeft(collapse).dy;
      expect(fullScreenTop, lessThan(initialTop));
      await tapText(t, 'Screen damage');
      expect(
        find.text('Assumes the display and touch still work.'),
        findsOneWidget,
      );
      expect(
        find.text('Assumes the noise occurs only on calls.'),
        findsNothing,
      );
      await capture(t, preview, 'price-breakdown-full-320');
      await t.tap(collapse);
      await t.pumpAndSettle();
      expect(t.getTopLeft(expand).dy, greaterThan(fullScreenTop));
      await t.tap(find.byTooltip('Close price breakdown'));
      await t.pumpAndSettle();
      await tapText(t, '12 compared listings');
      expect(find.byType(EvidenceScreen), findsOneWidget);
      await tapText(t, 'How we matched');
      expect(find.text('AI defect estimates'), findsOneWidget);
      expect(find.text('−₱650'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'price leads for reported faults and setup guidance leads for restrictions at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const reportedNotes =
          'No Face ID, No front camera portrait, With unknown parts';
      const sellerNotes = '$reportedNotes, No to Reset & Update';
      const faceIdFailure = 'Face ID not working';
      const low = 14725, high = 16874;
      const prices = [
        12800,
        14400,
        14500,
        14800,
        15000,
        15800,
        16100,
        16400,
        16800,
        17096,
        17200,
        17500,
      ];
      final submittedNotes = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final notes = body['known_defects'] as String;
        submittedNotes.add(notes);
        final needsSetup = notes == sellerNotes;
        final adjusted = notes == faceIdFailure;
        final deduction = adjusted ? 1500 : 0;
        final askingPrice = (body['asking_price'] as num).toInt();
        final difference =
            askingPrice - askingPrice.clamp(low - deduction, high - deduction);
        final priceLabel = switch (difference) {
          > 0 => 'Priced High',
          < 0 => 'Good Deal',
          _ => 'Fair Price',
        };
        final result = {
          'status': 'compared',
          'minimum_matches': 8,
          'matched_count': prices.length,
          'matches': [
            for (final (index, price) in prices.indexed)
              {
                'id': 'reference-$index',
                'asking_price': price,
                'location': 'Manila',
                'age_days': index + 1,
                'battery_health': 87,
                'model': 'iPhone 13',
                'storage': '128 GB',
              },
          ],
          'recency_days': 90,
          'comparison': {
            'low': low - deduction,
            'high': high - deduction,
            'median': 15950 - deduction,
            'difference': difference,
          },
          if (adjusted)
            'defect_comparison': {
              'defect': 'Face ID failure',
              'method': 'adjusted',
              'adjustment': {
                'deduction': deduction,
                'reference_low': low,
                'reference_high': high,
                'sample_pairs': 8,
                'sample_start': '2026-07-19',
                'sample_end': '2026-08-19',
              },
            },
          'verdict': {
            'kind': needsSetup ? 'verify_before_buying' : 'reported_defects',
            'headline': needsSetup ? 'Verify before buying' : priceLabel,
            'summary': needsSetup
                ? 'The listing reports a reset or update restriction. Face ID is also reported unavailable.'
                : notes,
            'next_step': needsSetup
                ? 'Ask the seller to demonstrate that the phone can be reset and activated before paying.'
                : adjusted
                ? 'Ask the seller to demonstrate the affected features before paying.'
                : 'Ask the seller for the phone’s Parts and Service History.',
          },
          'filters': [
            {
              'field': 'battery_health',
              'value': 'battery health from 80% to 89%',
              'matching_count': prices.length,
              'applied': true,
            },
          ],
          'warnings': [
            if (!adjusted)
              'The price reference uses listings with no reported defects.',
          ],
          'seller_questions': [],
        };
        return http.Response.bytes(utf8.encode(jsonEncode(result)), 200);
      });
      addTearDown(client.close);
      final key = GlobalKey();
      final api = EvaluationApi('http://localhost:8000', client: client);
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: PriceCheckApp(evaluate: api.evaluate),
        ),
      );
      const range = '₱14,725–₱16,874';
      for (final (price, label, mascot) in [
        ('14000', 'Good Deal', 'assets/good_deal.png'),
        ('15950', 'Fair Price', 'assets/fair_price.png'),
        ('18000', 'Priced High', 'assets/priced_high.png'),
      ]) {
        await openFixture(
          t,
          Listing.uploadDemo()
            ..set('Asking price', price)
            ..set('Known defects', sellerNotes),
        );
        await tapText(t, 'Compare price');
        expect(find.text('Verify before buying').hitTestable(), findsOneWidget);
        expect(find.byKey(const ValueKey('deal-verdict-mascot')), findsNothing);
        expect(find.textContaining('reset and activated'), findsOneWidget);
        expect(find.text(range), findsOneWidget);
        final source = find.text('From listings with no reported defects.');
        expect(source, findsNothing);
        expect(find.text(label), findsNothing);
        await tapText(t, 'Price breakdown');
        expect(source, findsOneWidget);
        expect(find.text(label), findsOneWidget);
        await expectDealMascot(t, mascot, key: 'reference-price-mascot');
        await t.tap(find.byTooltip('Close price breakdown'));
        await t.pumpAndSettle();
        if (label == 'Fair Price') {
          expect(find.text('Within the reference range'), findsNothing);
          await capture(t, key, 'verify-before-buying-320');
        }
        if (price != '18000') await tapText(t, 'New +');
      }

      await tapText(t, '12 compared listings');
      await tapText(t, 'How we matched');
      expect(find.text('Price reference'), findsOneWidget);
      expect(find.text('₱1,126 above the reference range'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await tapText(t, 'Listing details');
      await tapEvaluationField(t, 'Known defects');
      await t.enterText(find.byType(TextField), reportedNotes);
      await tapText(t, 'Save detail');
      expect(
        find.descendant(
          of: appliedChangesToast,
          matching: find.textContaining('Buying guidance updated.'),
        ),
        findsOneWidget,
      );
      final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(submittedNotes, [
        sellerNotes,
        sellerNotes,
        sellerNotes,
        reportedNotes,
      ]);
      final priceHeadline = find.text('Priced High');
      final warning = find.text('Reported defects');
      expect(priceHeadline, findsOneWidget);
      expect(warning, findsNothing);
      expect(find.text('₱1,126 above the reference range'), findsOneWidget);
      await tapText(t, 'Before you buy');
      expect(appliedChangesToast, findsOneWidget);
      expect(warning, findsOneWidget);
      expect(find.text(reportedNotes), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining('Parts and Service History.'),
        ),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Close before you buy'));
      await t.pumpAndSettle();
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reference-price-mascot')),
        findsNothing,
      );
      await expectDealMascot(t, 'assets/priced_high.png');
      expect(find.text('Verify before buying'), findsNothing);
      expect(find.text(range), findsOneWidget);
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(scroll.position.pixels, 0);
      await capture(t, key, 'reported-defects-priced-high-320');

      await tapEvaluationField(t, 'Asking price');
      await t.enterText(find.byType(TextField), '14000');
      await tapText(t, 'Save detail');
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(find.text('Good Deal'), findsOneWidget);
      expect(find.text('₱725 below the reference range'), findsOneWidget);
      expect(warning, findsNothing);
      expect(find.text(range), findsOneWidget);
      await expectDealMascot(t, 'assets/good_deal.png');

      await tapEvaluationField(t, 'Asking price');
      await t.enterText(find.byType(TextField), '16000');
      await tapText(t, 'Save detail');
      await tapEvaluationField(t, 'Known defects');
      await t.enterText(find.byType(TextField), faceIdFailure);
      await tapText(t, 'Save detail');
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(find.text('Priced High'), findsOneWidget);
      expect(find.text('₱626 above the estimated range'), findsOneWidget);
      expect(find.text('₱13,225–₱15,374'), findsOneWidget);
      expect(find.text('Estimated range'), findsOneWidget);
      expect(find.text('−₱1,500'), findsNothing);
      await expectDealMascot(t, 'assets/priced_high.png');
      scroll.position.jumpTo(0);
      await t.pumpAndSettle();
      await capture(t, key, 'face-id-estimate-320');

      await tapText(t, '12 compared listings');
      await tapText(t, 'How we matched');
      expect(find.text('Base range'), findsOneWidget);
      expect(find.text(range), findsOneWidget);
      expect(find.text('Estimated deductions'), findsOneWidget);
      expect(find.text('−₱1,500'), findsOneWidget);
      expect(find.text('Estimated median'), findsOneWidget);
      final pairedSource = find.text(
        'Based on 8 pairs of sample asking prices.',
      );
      expect(pairedSource, findsNothing);
      await tapText(t, 'Face ID failure');
      expect(pairedSource, findsOneWidget);
      expect(find.textContaining('Jul 19'), findsOneWidget);
      await capture(t, key, 'face-id-estimate-evidence-320');
      expect(t.takeException(), isNull);
    },
  );

  for (final sample in [
    (
      model: 'iPhone 11',
      reported: 'No Face ID, Boken Screen',
      unpriced: null,
      condition: 'Good',
      battery: null,
      asking: 15500,
      referenceLow: 8400,
      referenceHigh: 10100,
      prices: [
        7900,
        8200,
        8300,
        8400,
        8500,
        8700,
        9000,
        9200,
        9300,
        10100,
        10300,
        11200,
        11399,
      ],
      deduction: 2500,
      pairs: 8,
      verdict: 'Priced High',
      mascot: 'assets/priced_high.png',
      previewName: 'iphone-11-combined-adjustment-320',
    ),
    (
      model: 'iPhone 13',
      reported: 'No Face ID, Broken Screen, restarts during calls',
      unpriced: 'Restarts during calls',
      condition: 'Good',
      battery: 80,
      asking: 10000,
      referenceLow: 14725,
      referenceHigh: 16874,
      prices: [
        12800,
        13200,
        13300,
        15200,
        15400,
        15600,
        16300,
        16500,
        16799,
        17100,
        17300,
        17500,
      ],
      deduction: 3400,
      pairs: 8,
      verdict: 'Good Deal',
      mascot: 'assets/good_deal.png',
      previewName: 'iphone-13-partial-defect-estimate-320',
    ),
  ]) {
    testWidgets('${sample.model} shows the combined defect adjustment at 320', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final low = sample.referenceLow - sample.deduction;
      final high = sample.referenceHigh - sample.deduction;
      final difference = sample.asking - sample.asking.clamp(low, high);
      final unpriced = sample.unpriced;
      final client = MockClient((request) async {
        final listing = jsonDecode(request.body) as Map<String, dynamic>;
        expect(listing['model'], sample.model);
        expect(listing['known_defects'], sample.reported);
        expect(listing['battery_health'], sample.battery);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'status': 'compared',
              'minimum_matches': 8,
              'matched_count': sample.prices.length,
              'recency_days': 90,
              'matches': [
                for (final (index, price) in sample.prices.indexed)
                  {
                    'id': 'sample-$index',
                    'model': sample.model,
                    'storage': '128 GB',
                    'asking_price': price,
                    'location': 'Manila',
                    'age_days': index + 1,
                    'listed_condition': 'Good',
                  },
              ],
              'comparison': {
                'low': low,
                'high': high,
                'median':
                    sample.prices[sample.prices.length ~/ 2] - sample.deduction,
                'difference': difference,
              },
              'defect_comparison': {
                'defect': 'Face ID failure and screen damage',
                'method': 'adjusted',
                'adjustment': {
                  'deduction': sample.deduction,
                  'reference_low': sample.referenceLow,
                  'reference_high': sample.referenceHigh,
                  'sample_pairs': sample.pairs,
                },
              },
              'defect_impacts': [
                {'label': 'Face ID failure', 'status': 'adjusted'},
                {'label': 'Screen damage', 'status': 'adjusted'},
                if (unpriced != null) ...[
                  {'label': unpriced, 'status': 'unknown'},
                  {
                    'label': 'Minor scratches',
                    'status': 'included_in_condition',
                  },
                ],
              ],
              'verdict': {
                'kind': 'reported_defects',
                'headline': sample.verdict,
                'summary': sample.reported,
                'next_step': 'Ask to inspect the display and test its touch response before paying.',
              },
              'filters': [],
              'warnings': [],
              'seller_questions': [],
            }),
          ),
          200,
        );
      });
      addTearDown(client.close);
      final preview = GlobalKey();
      final api = EvaluationApi('http://localhost:8000', client: client);
      await t.pumpWidget(
        RepaintBoundary(
          key: preview,
          child: PriceCheckApp(evaluate: api.evaluate),
        ),
      );
      await openFixture(
        t,
        Listing()
          ..set('Model', sample.model)
          ..set('Storage', '128 GB')
          ..set('Asking price', '${sample.asking}')
          ..set('Battery health', sample.battery?.toString() ?? '')
          ..set('Listed condition', sample.condition)
          ..set('Known defects', sample.reported),
      );
      await tapText(t, 'Compare price');
      final side = difference < 0 ? 'below' : 'above';
      final rangeDescription = unpriced == null
          ? 'estimated range'
          : 'partial estimate';
      expect(
        find.text('${pesos(difference.abs())} $side the $rangeDescription'),
        findsOneWidget,
      );
      expect(find.text(pesos(sample.asking)), findsOneWidget);
      expect(
        t.getRect(find.text(sample.verdict)).top,
        lessThan(t.getRect(find.text('Seller asks')).top),
      );
      expect(find.text('${pesos(low)}–${pesos(high)}'), findsOneWidget);
      expect(find.text('−${pesos(sample.deduction)}'), findsNothing);
      if (unpriced != null) {
        expect(find.text('Partial estimate'), findsOneWidget);
        expect(find.text('Price impact unknown'), findsNothing);
        expect(find.text(unpriced), findsNothing);
        expect(find.text('Already reflected in condition'), findsNothing);
      }
      await expectDealMascot(t, sample.mascot);
      await capture(t, preview, sample.previewName);

      if (unpriced != null) {
        t.view.physicalSize = const Size(390, 844);
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpAndSettle();
        expect(find.text('Partial estimate').hitTestable(), findsOneWidget);
        await tapText(t, 'Price breakdown');
        expect(find.text('Estimated deductions').hitTestable(), findsOneWidget);
        await capture(
          t,
          preview,
          'iphone-13-partial-defect-estimate-390-large-text',
        );
        await t.tap(find.byTooltip('Close price breakdown'));
        await t.pumpAndSettle();
        t.view.physicalSize = const Size(320, 780);
        t.platformDispatcher.clearTextScaleFactorTestValue();
        await t.pumpAndSettle();
      }

      await tapText(t, '${sample.prices.length} compared listings');
      await tapText(t, 'How we matched');
      expect(
        find.text(
          '${pesos(sample.referenceLow)}–${pesos(sample.referenceHigh)}',
        ),
        findsOneWidget,
      );
      expect(find.text('−${pesos(sample.deduction)}'), findsOneWidget);
      if (unpriced != null) {
        await t.scrollUntilVisible(
          find.text('Price impact unknown'),
          100,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Price impact unknown'), findsOneWidget);
        expect(find.text(unpriced), findsOneWidget);
        expect(find.text('Already reflected in condition'), findsOneWidget);
      }
      final source = find.text(
        'Based on ${sample.pairs} pairs of sample asking prices.',
      );
      expect(source, findsNothing);
      await tapText(t, 'Face ID failure and screen damage');
      expect(source, findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('screenshot extraction and reviewable follow-up updates at 320', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    const firstQuestion = 'How does this price compare?';
    const firstReply = 'Check the asking price against the comparison range.';
    const correction = 'The seller meant 90 percent of battery. Palit LCD din.';
    final requests = <String>[];
    final extractions = <Completer<http.Response>>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final Map<String, Object?> result;
      if (path == '/v1/extractions') {
        expect(body.keys, ['image_base64']);
        expect(
          base64Decode(body['image_base64'] as String).length,
          greaterThan(8),
        );
        final response = Completer<http.Response>();
        extractions.add(response);
        return response.future;
      } else {
        expect(path, '/v1/chat');
        expect(body['listing']['storage'], '128 GB');
        expect(body['listing']['battery_health'], 87);
        if (body['message'] == firstQuestion) {
          expect(body['history'], isEmpty);
          result = {'reply': firstReply, 'updates': []};
        } else {
          expect(body['message'], correction);
          expect(body['history'], [
            {'role': 'user', 'content': firstQuestion},
            {'role': 'assistant', 'content': firstReply},
          ]);
          result = {
            'reply': 'I found two details to check.',
            'updates': [
              {
                'field': 'repairs',
                'value': 'Screen replaced',
                'evidence': 'Palit LCD',
              },
              {
                'field': 'battery_health',
                'value': '90',
                'evidence': '90 percent of battery',
              },
            ],
          };
        }
      }
      return http.Response.bytes(
        utf8.encode(jsonEncode(result)),
        200,
        headers: {'Content-Type': 'application/json'},
      );
    });
    addTearDown(client.close);
    mockScreenshotPicker(() => File('assets/sample_listing.png').absolute.path);
    final previewKey = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: previewKey,
        child: PriceCheckApp(
          assistant: AssistantApi('http://localhost:8000', client: client),
        ),
      ),
    );
    await pickScreenshot(t, 'Upload screenshots');
    await t.pump(const Duration(milliseconds: 360));
    expect(requests, ['/v1/extractions']);
    expect(find.text('Reading screenshot…').hitTestable(), findsOneWidget);
    expect(find.text('Check the details'), findsNothing);
    final scan = find.byKey(const ValueKey('screenshot-scan-line'));
    final scanPosition = t.getCenter(scan).dy;
    await t.pump(const Duration(milliseconds: 420));
    expect(t.getCenter(scan).dy, greaterThan(scanPosition));
    final screenshot = find.byType(Screenshot);
    final upload = t.widget<Screenshot>(screenshot).listing;
    await t.runAsync(
      () => precacheImage(MemoryImage(upload.image!), t.element(screenshot)),
    );
    await t.pump();
    await capture(t, previewKey, 'screenshot-extraction-loading-320');

    extractions.single.complete(http.Response('Gateway Timeout', 504));
    await t.pumpAndSettle();
    expect(find.text('Reading the screenshot took too long.'), findsNothing);
    expect(find.text('Continue with listing details'), findsOneWidget);
    expect(find.text('Check the details'), findsNothing);
    await capture(t, previewKey, 'screenshot-extraction-timeout-320');
    await t.tap(find.text('Read again'));
    await t.pump();
    expect(find.text('Reading screenshot…'), findsOneWidget);
    expect(extractions, hasLength(2));
    extractions.last.complete(
      http.Response(
        jsonEncode({
          'fields': {
            'model': 'iPhone 13',
            'storage': '128 GB',
            'asking_price': '22000',
            'battery_health': '87',
          },
          'price_needs_confirmation': true,
          'notes': ['The description may be cut off.'],
        }),
        200,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Check the details'), findsOneWidget);
    expect(find.text('Extract details'), findsNothing);
    expect(
      find.text('Review the extracted details against the screenshot.'),
      findsOneWidget,
    );
    await tapText(t, 'Compare price');
    expect(find.byType(ReviewScreen), findsOneWidget);
    await tapText(t, 'Confirm ₱22,000');
    await tapText(t, 'Compare price');
    final session = t
        .widget<EvaluationScreen>(find.byType(EvaluationScreen))
        .session;
    expect(session.listing.battery, 87);
    expect(session.listing.source('Battery health'), 'Screenshot extraction');
    await tapText(t, 'Ask about this listing');
    expect(find.textContaining('Groq'), findsNothing);
    await t.enterText(find.byType(TextField), firstQuestion);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Send message'));
    await t.pumpAndSettle();
    expect(find.text(firstReply), findsOneWidget);
    await t.enterText(find.byType(TextField), correction);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Send message'));
    await t.pumpAndSettle();
    expect(requests, [
      '/v1/extractions',
      '/v1/extractions',
      '/v1/chat',
      '/v1/chat',
    ]);
    expect(session.pendingUpdates.map((update) => update.field), [
      'Repairs',
      'Battery health',
    ]);
    expect(session.listing.battery, 87);
    await tapText(t, 'Review update');
    expect(find.text('“Palit LCD”'), findsOneWidget);
    await tapText(t, 'Apply update');
    expect(session.listing.battery, 90);
    expect(session.listing.value('Repairs'), 'Screen replaced');
    expect(session.pendingUpdates, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'screenshots combine, resolve conflicts, and preserve edits at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);

      final first = File('assets/sample_listing.png').absolute.path;
      final second = File('assets/sample_shorthand.png').absolute.path;
      final third = File('assets/good_deal.png').absolute.path;
      var selected = [first, second, third];
      const originalDefect = "naay kang'a sa upper left side";
      const interpretedDefect =
          'Possible gap or separation at the upper-left corner.';
      mockScreenshotBatchPicker(() => selected);
      final requestSizes = <int>[];
      final client = MockClient((request) async {
        final images = jsonDecode(request.body)['images_base64'] as List;
        requestSizes.add(images.length);
        return http.Response(
          jsonEncode({
            'fields': {
              'model': 'iPhone 13',
              if (images.length == 2) 'storage': '128 GB',
              'battery_health': '87',
              if (images.length == 3) 'known_defects': originalDefect,
            },
            'price_needs_confirmation': false,
            'notes': [],
            'readings': [
              if (images.length == 3)
                {
                  'field': 'known_defects',
                  'original': originalDefect,
                  'meaning': interpretedDefect,
                  'question': 'Ask the seller for a close-up.',
                },
            ],
            'conflicts': {
              'asking_price': [
                {'value': '22000', 'screenshot': 1},
                {'value': '24000', 'screenshot': 2},
              ],
            },
          }),
          200,
        );
      });
      addTearDown(client.close);
      await t.pumpWidget(
        PriceCheckApp(
          assistant: AssistantApi('http://localhost:8000', client: client),
        ),
      );
      await pickScreenshot(t, 'Upload screenshots');
      await t.pumpAndSettle();
      expect(find.text('Review screenshots'), findsOneWidget);
      expect(requestSizes, isEmpty);
      await t.tap(find.byTooltip('Remove screenshot 3'));
      await t.pumpAndSettle();
      await tapText(t, 'Read screenshots');
      expect(requestSizes, [2]);
      expect(find.text('Review conflicting details'), findsOneWidget);
      await tapText(t, 'Compare price');
      expect(
        find.text('Review conflicting details before comparing prices.'),
        findsOneWidget,
      );
      await tapText(t, 'Choose a value');
      expect(find.text('Screenshot 2'), findsOneWidget);
      await tapText(t, '₱24,000');
      expect(find.text('Review conflicting details'), findsNothing);
      await tapText(t, 'Battery health');
      await t.enterText(find.byType(TextField), '92');
      await tapText(t, 'Save detail');
      await t.drag(find.byType(ListView), const Offset(0, 600));
      await t.pumpAndSettle();

      selected = [third];
      await pickScreenshot(t, 'Add screenshots');
      expect(find.text('Review screenshots'), findsOneWidget);
      await tapText(t, 'Read screenshots');
      expect(requestSizes, [2, 3]);
      expect(find.text('Review conflicting details'), findsNothing);
      final listing = t
          .widget<Screenshot>(find.byType(Screenshot).first)
          .listing;
      expect(listing.price, 24000);
      expect(listing.battery, 92);
      expect(listing.value('Storage'), '128 GB');
      expect(listing.value('Known defects'), originalDefect);
      await tapText(t, 'View 3 screenshots');
      await tapText(t, 'Screenshot 3');
      expect(t.widget<Screenshot>(find.byType(Screenshot).last).index, 2);
      await t.tap(find.byTooltip('Close screenshot'));
      await t.pumpAndSettle();
      await tapText(t, 'How we read the listing');
      expect(find.text('Known defects · $interpretedDefect'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('unreadable screenshots can be replaced or entered manually', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);

    final extractions = <Completer<http.Response>>[];
    final client = MockClient((request) {
      expect(request.url.path, '/v1/extractions');
      final reply = Completer<http.Response>();
      extractions.add(reply);
      return reply.future;
    });
    addTearDown(client.close);
    var selected = File('assets/sample_listing.png');
    mockScreenshotPicker(() => selected.absolute.path);
    http.Response extracted(Map<String, String> fields) => http.Response(
      jsonEncode({
        'fields': fields,
        'price_needs_confirmation': false,
        'notes': [],
      }),
      200,
    );
    Future<void> completeReplacement(Map<String, String> fields) async {
      await t.runAsync(() async {
        extractions.last.complete(extracted(fields));
        await Future<void>.delayed(Duration.zero);
      });
      await t.pumpAndSettle();
    }

    await t.pumpWidget(
      PriceCheckApp(
        assistant: AssistantApi('http://localhost:8000', client: client),
      ),
    );

    await pickScreenshot(t, 'Upload screenshots');
    await t.pumpAndSettle();
    expect(find.text('Reading screenshot…'), findsOneWidget);
    expect(find.byKey(const ValueKey('screenshot-scan-line')), findsNothing);
    extractions.single.complete(extracted({}));
    await t.pumpAndSettle();
    expect(find.text('Continue with listing details'), findsOneWidget);
    expect(find.text('Read again'), findsNothing);

    selected = File('assets/sample_shorthand.png');
    await pickScreenshot(t, 'Choose another screenshot');
    expect(extractions, hasLength(2));
    await completeReplacement({
      'model': 'iPhone 13',
      'storage': '128 GB',
      'asking_price': '22000',
    });
    Listing review() => t.widget<Screenshot>(find.byType(Screenshot)).listing;
    final original = review().image;
    expect(review().value('Battery health'), 'Unknown');
    await tapText(t, 'Asking price');
    await t.enterText(find.byType(TextField), '23000');
    await tapText(t, 'Save detail');
    expect(find.byType(FieldEditor), findsNothing);
    await t.drag(find.byType(ListView), const Offset(0, 500));
    await t.pumpAndSettle();
    expect(review().price, 23000);

    selected = File('assets/sample_listing.png');
    await pickScreenshot(t, 'Replace');
    expect(extractions, hasLength(3));
    expect(find.text('Reading screenshot…'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(review().image, same(original));
    expect(review().price, 23000);
    expect(review().value('Model'), 'iPhone 13');

    await pickScreenshot(t, 'Replace');
    final replacement = review().image;
    expect(replacement, isNot(same(original)));
    await tapText(t, 'Enter details manually');
    await completeReplacement({'asking_price': '16000'});
    expect(find.text('Check the details'), findsOneWidget);
    expect(review().image, same(replacement));
    expect(review().source('Asking price'), 'Buyer entry');
    expect(review().price, 23000);
    expect(review().value('Model'), 'Unknown');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'sent chat appears while typing and gets a fallback reply at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 780);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final requests = <Map<String, dynamic>>[];
      final responses = <Completer<http.Response>>[];
      final client = MockClient((request) {
        expect(request.url.path, '/v1/chat');
        requests.add(jsonDecode(request.body) as Map<String, dynamic>);
        final response = Completer<http.Response>();
        responses.add(response);
        return response.future;
      });
      addTearDown(client.close);
      final preview = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: preview,
          child: PriceCheckApp(
            assistant: AssistantApi('http://localhost:8000', client: client),
          ),
        ),
      );
      await openFixture(t, Listing.conditionDemo(76));
      await tapText(t, 'Compare price');
      await tapText(t, 'Ask about this listing');

      const message = 'What should I check with the seller?';
      const draft = 'Does replacing the battery change the price?';
      const error = 'AI took too long to respond. Try again.';
      const reply = 'Ask the seller to demonstrate Face ID and the cameras.';
      final composer = find.byType(TextField);
      final send = find.byTooltip('Send message');
      final typing = find.bySemanticsLabel('Second Look is typing');
      await t.enterText(composer, message);
      await t.pump();
      await t.tap(send);
      await t.pump();
      await t.pump(const Duration(milliseconds: 240));
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(typing, findsOneWidget);
      expect(t.widget<TextField>(composer).controller!.text, isEmpty);
      expect(requests.single['message'], message);
      expect(requests.single['history'], isEmpty);
      await capture(t, preview, 'chat-typing-320');

      await t.enterText(composer, draft);
      await t.pump();
      final sendButton = find.widgetWithIcon(IconButton, Icons.arrow_upward);
      expect(t.widget<IconButton>(sendButton).onPressed, isNull);
      responses.first.complete(
        http.Response(jsonEncode({'detail': error}), 504),
      );
      await t.pumpAndSettle();
      expect(typing, findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(find.text(error), findsNothing);
      expect(find.text('Retry'), findsNothing);
      final session = t.widget<ChatScreen>(find.byType(ChatScreen)).session;
      final fallback = session.evaluation.sellerCheck;
      expect(find.text(fallback), findsOneWidget);
      expect(t.widget<TextField>(composer).controller!.text, draft);

      await t.tap(send);
      await t.pump();
      expect(typing, findsOneWidget);
      expect(requests, hasLength(2));
      expect(requests.last['message'], draft);
      expect(requests.last['history'], [
        {'role': 'user', 'content': message},
        {'role': 'assistant', 'content': fallback},
      ]);

      await t.tap(find.byTooltip('Back to evaluation'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsNothing);
      await t.tap(find.widgetWithText(FilledButton, 'Ask about this listing'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(typing, findsOneWidget);
      expect(find.text(message), findsOneWidget);
      responses.last.complete(
        http.Response(jsonEncode({'reply': reply, 'updates': []}), 200),
      );
      await t.pumpAndSettle();
      expect(typing, findsNothing);
      expect(find.text(message), findsOneWidget);
      expect(find.text(reply), findsOneWidget);
      expect(requests, hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('chat highlights the answer, prices, and buying checks', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    const headline = 'Mukhang good deal sa ₱6,800';
    const reason = 'Mas mababa ito sa ₱7,900–₱10,050 na range.';
    const firstCheck = 'Hingin ang Parts and Service History.';
    const nextHeadline = 'I-check muna ang pinalitang screen';
    var response =
        '**$headline**\nBasta maayos ang mga pinalitang parts.\n\n'
        '**Bakit?**\n$reason\n\n'
        '## Bago bilhin\n- $firstCheck\n- I-test ang front at rear camera.';
    final client = MockClient(
      (_) async => http.Response.bytes(
        utf8.encode(jsonEncode({'reply': response, 'updates': []})),
        200,
      ),
    );
    addTearDown(client.close);
    final preview = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: preview,
        child: PriceCheckApp(
          assistant: AssistantApi('http://localhost:8000', client: client),
        ),
      ),
    );
    await openFixture(t, Listing.conditionDemo(76));
    await tapText(t, 'Compare price');
    await tapText(t, 'Ask about this listing');

    Future<void> send(String message) async {
      await t.enterText(find.byType(TextField), message);
      await t.pump();
      await t.tap(find.byTooltip('Send message'));
      await t.pumpAndSettle();
    }

    await send('Sulit ba sa ₱6,800?');
    expect(find.text(headline).hitTestable(), findsOneWidget);
    expect(find.text('Bakit?'), findsOneWidget);
    expect(find.text('Bago bilhin'), findsOneWidget);
    expect(find.text('•'), findsNWidgets(2));
    expect(find.text(firstCheck), findsOneWidget);
    final formattedPrice =
        t.widget<Text>(find.text(reason)).textSpan! as TextSpan;
    expect(
      formattedPrice.children!.cast<TextSpan>().any(
        (span) =>
            span.text == '₱7,900–₱10,050' &&
            span.style?.fontWeight == FontWeight.w700,
      ),
      isTrue,
    );
    expect(
      t.getTopLeft(find.text(headline)).dy,
      lessThan(t.getTopLeft(find.text('Bakit?')).dy),
    );
    await capture(t, preview, 'chat-advice-320');

    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    response =
        '**$nextHeadline**\n\n**Bago bilhin**\n${List.filled(7, '- Hilingin sa seller na subukan ang lahat ng bahagi at ipakita kung gumagana ang bawat isa.').join('\n')}';
    await send('Ano pa ang dapat kong i-check?');
    expect(find.text(nextHeadline).hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'comparison animates, returns to the draft, and supports chat retry at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final requests = <Map<String, dynamic>>[];
      final firstComparison = Completer<void>();
      final failedUpdate = Completer<void>();
      final slowRetry = Completer<void>();
      final client = MockClient((request) async {
        expect(request.url.path, '/v1/evaluations');
        final listing = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(listing);
        final battery = listing['battery_health'];
        if (requests.length == 1) await firstComparison.future;
        if (battery == 76 && requests.length == 3) {
          await failedUpdate.future;
          return http.Response('', 503);
        }
        if (requests.length == 4) await slowRetry.future;
        final lowBattery = battery == 76;
        final prices = lowBattery
            ? [18000, 18500, 19000, 19500, 20000, 20500, 21000, 21500, 22000]
            : [25000, 25500, 26000, 26000, 26500, 27000, 27500, 28000];
        return http.Response(
          jsonEncode({
            'status': 'compared',
            'recency_days': 90,
            'minimum_matches': 8,
            'matched_count': prices.length,
            'matches': [
              for (final (index, price) in prices.indexed)
                {
                  'id': '$battery-$index',
                  'model': 'iPhone 13',
                  'storage': '256 GB',
                  'asking_price': price,
                  'location': 'Manila',
                  'age_days': 32,
                  'battery_health': battery,
                },
            ],
            'filters': [
              {
                'field': 'battery_health',
                'value': lowBattery
                    ? 'battery health below 80%'
                    : 'battery health of 90% or higher',
                'matching_count': prices.length,
                'applied': true,
              },
            ],
            'warnings': [],
            'seller_questions': [],
            'comparison': {
              'low': lowBattery ? 19000 : 25875,
              'high': lowBattery ? 21000 : 27125,
              'median': lowBattery ? 20000 : 26250,
              'difference': lowBattery ? 3500 : -1375,
            },
          }),
          200,
          headers: {'Content-Type': 'application/json'},
        );
      });
      addTearDown(client.close);
      final api = EvaluationApi('http://localhost:8000', client: client);
      final preview = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: preview,
          child: PriceCheckApp(evaluate: api.evaluate),
        ),
      );
      await openFixture(t, Listing.conditionDemo(94));
      await t.tap(find.text('Compare price'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 220));
      expect(find.text('Comparing prices…').hitTestable(), findsOneWidget);
      expect(find.text('iPhone 13 · 256 GB'), findsOneWidget);
      expect(find.text('Check the details'), findsNothing);
      final bar = find.byKey(const ValueKey('comparison-bar-0'));
      final firstHeight = t.getSize(bar).height;
      await t.pump(const Duration(milliseconds: 450));
      expect(t.getSize(bar).height, isNot(closeTo(firstHeight, .1)));
      await capture(t, preview, 'comparison-loading-320');

      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      firstComparison.complete();
      await t.pumpAndSettle();
      expect(find.text('Check the details'), findsOneWidget);
      expect(find.byType(EvaluationScreen), findsNothing);
      expect(find.text('₱24,500'), findsOneWidget);

      await t.tap(find.text('Compare price'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1199));
      expect(find.text('Comparing prices…'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1));
      expect(find.text('Comparing prices…'), findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Good Deal'), findsOneWidget);
      expect(
        requests.last.keys,
        unorderedEquals([
          'model',
          'storage',
          'asking_price',
          'battery_health',
          'listed_condition',
          'repairs',
          'known_defects',
          'network_lock',
        ]),
      );
      await tapText(t, '8 compared listings');
      expect(find.text('Last 90 days'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      final session = t
          .widget<EvaluationScreen>(find.byType(EvaluationScreen))
          .session;
      await tapText(t, 'Ask about this listing');
      await t.enterText(
        find.byType(TextField),
        'The seller says battery health is 76%.',
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Send message'));
      await t.pumpAndSettle();
      await tapText(t, 'Review update');
      await t.tap(find.text('Apply update'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 220));
      expect(find.text('Comparing prices…'), findsOneWidget);
      expect(session.listing.battery, 94);
      failedUpdate.complete();
      await t.pump();
      expect(
        find.text('Your details are still here. Try the comparison again.'),
        findsOneWidget,
      );
      expect(session.listing.battery, 94);
      expect(session.pendingBattery, 76);
      expect(appliedChangesToast, findsNothing);
      await t.tap(find.text('Apply update'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1500));
      expect(find.text('Comparing prices…'), findsOneWidget);
      slowRetry.complete();
      await t.pump();
      expect(find.text('Comparing prices…'), findsNothing);
      await t.pumpAndSettle();
      expect(requests.map((body) => body['battery_health']), [94, 94, 76, 76]);
      expect(session.listing.battery, 76);
      expect(session.pendingBattery, isNull);
      expect(find.text('Priced High'), findsOneWidget);
      expect(find.text('9 compared listings'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'sample through evidence, canceled edits and applied chat at $width',
      (t) async {
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(key: key, child: const PriceCheckApp()),
        );
        await t.pumpAndSettle();
        final header = t.element(find.byType(SessionHeader));
        final historyMenu = find.byTooltip('Open history');
        expect(historyMenu, findsOneWidget);
        expect(t.getSize(historyMenu).shortestSide, greaterThanOrEqualTo(44));
        expect(t.getRect(historyMenu).right, lessThan(width / 2));
        expect(find.text('New +'), findsNothing);
        await capture(t, key, 'start-${width.toInt()}');
        await openFixture(t, Listing.demo());
        await capture(t, key, 'review-${width.toInt()}');
        await tapText(t, 'View screenshot');
        await t.tap(find.byTooltip('Close screenshot'));
        await t.pumpAndSettle();
        await tapText(t, 'Compare price');
        expect(
          identical(t.element(find.byType(SessionHeader)), header),
          isTrue,
        );
        expect(find.text('Your evaluation'), findsNothing);
        expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
        expect(find.text('History'), findsNothing);
        expect(historyMenu, findsOneWidget);
        expect(
          t.getRect(historyMenu).right,
          lessThan(t.getRect(find.widgetWithText(TextButton, 'New +')).left),
        );
        expect(find.byTooltip('Back'), findsNothing);
        expect(
          Navigator.of(t.element(find.byType(StartScreen))).canPop(),
          isFalse,
        );
        expect(find.text('Fair Price'), findsOneWidget);
        await capture(t, key, 'evaluation-${width.toInt()}');
        await tapText(t, '12 compared listings');
        expect(find.byType(HomeProfileBar), findsNothing);
        expect(find.text('12 sample listings'), findsOneWidget);
        expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
        expect(find.text('Last 28 days'), findsOneWidget);
        expect(find.text('Median asking price').hitTestable(), findsOneWidget);
        expect(find.text('Sample listings').hitTestable(), findsOneWidget);
        expect(find.text('3 days ago · 81% battery'), findsOneWidget);
        final samplePrice = find.text('₱18,000').hitTestable();
        expect(samplePrice, findsOneWidget);
        expect(t.getRect(samplePrice).right, closeTo(width - 16, 0.1));
        expect(find.text('Repairs'), findsNothing);
        expect(find.byType(PriceRange), findsNothing);
        await capture(t, key, 'compared-listings-${width.toInt()}');
        await tapText(t, '₱18,000');
        expect(find.text('Battery health'), findsOneWidget);
        expect(find.text('81%'), findsOneWidget);
        expect(find.text('Repairs'), findsOneWidget);
        await tapText(t, '₱18,000');
        expect(find.text('Repairs'), findsNothing);
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(
          identical(t.element(find.byType(SessionHeader)), header),
          isTrue,
        );
        expect(
          t
              .widget<EvaluationScreen>(find.byType(EvaluationScreen))
              .session
              .listing
              .value('Model'),
          'iPhone 13',
        );
        await tapText(t, 'Listing details');
        await tapEvaluationField(t, 'Asking price');
        expect(find.byType(FieldEditor), findsOneWidget);
        await t.enterText(find.byType(TextField), '18000');
        await t.tap(find.byTooltip('Cancel edit'));
        await t.pumpAndSettle();
        final evaluation = t.widget<EvaluationScreen>(
          find.byType(EvaluationScreen),
        );
        expect(evaluation.session.listing.price, 22000);
        await tapText(t, 'Ask about this listing');
        expect(find.byType(HomeProfileBar), findsNothing);
        final chatTitle = find.text('Ask Second Look');
        final chatListing = find.text('iPhone 13 · 128 GB');
        final chatBack = find.byTooltip('Back to evaluation');
        expect(t.getRect(chatBack).right, lessThan(t.getRect(chatTitle).left));
        expect(
          t.getRect(chatTitle).bottom,
          lessThan(t.getRect(chatListing).top),
        );
        expect(
          find.text(
            'Ask about the comparison, or share a detail from the seller.',
          ),
          findsNothing,
        );
        expect(
          find.text('The seller says battery health is 76%.'),
          findsNothing,
        );
        const comparisonQuestion = 'How does this price compare?';
        const sellerQuestion = 'What should I ask the seller?';
        const fairOffer = 'What’s a fair offer?';
        final firstPrompt = find.widgetWithText(
          OutlinedButton,
          comparisonQuestion,
        );
        final lastPrompt = find.widgetWithText(OutlinedButton, fairOffer);
        expect(firstPrompt, findsOneWidget);
        expect(lastPrompt, findsOneWidget);
        expect(
          t.getTopLeft(firstPrompt).dy - t.getBottomLeft(chatListing).dy,
          lessThan(56),
        );
        expect(
          t.getRect(lastPrompt).bottom,
          lessThan(t.getRect(find.byType(TextField)).top),
        );
        expect(
          t
              .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.arrow_upward),
              )
              .onPressed,
          isNull,
        );
        await capture(t, key, 'chat-empty-${width.toInt()}');
        if (width == 390) {
          await tapText(t, fairOffer);
          expect(
            find.textContaining('₱20,000 is a starting offer'),
            findsOneWidget,
          );
          await t.enterText(find.byType(TextField), sellerQuestion);
          await t.pump();
          await t.tap(find.byTooltip('Send message'));
          await t.pumpAndSettle();
        } else {
          await tapText(t, sellerQuestion);
        }
        expect(firstPrompt, findsNothing);
        expect(lastPrompt, findsNothing);
        expect(
          find.widgetWithText(OutlinedButton, sellerQuestion),
          findsNothing,
        );
        expect(find.text(sellerQuestion), findsOneWidget);
        expect(
          find.text('Ask the seller for a Battery Health screenshot.'),
          findsOneWidget,
        );
        await t.enterText(
          find.byType(TextField),
          'What if the battery is 76%?',
        );
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Send message'));
        await t.pumpAndSettle();
        expect(find.text('What if the battery is 76%?'), findsOneWidget);
        expect(find.text('Review update'), findsNothing);
        await t.enterText(
          find.byType(TextField),
          'The seller says battery health is 76%.',
        );
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Send message'));
        await t.pumpAndSettle();
        expect(find.text('Battery health · Unknown → 76%'), findsOneWidget);
        expect(evaluation.session.listing.battery, isNull);
        await capture(t, key, 'chat-${width.toInt()}');
        await tapText(t, 'Review update');
        await capture(t, key, 'update-sheet-${width.toInt()}');
        await t.tap(find.byTooltip('Close review update'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Back to evaluation'));
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView), const Offset(0, 1500));
        await t.pumpAndSettle();
        expect(find.text('Fair Price'), findsOneWidget);
        await tapText(t, 'Ask about this listing');
        await tapText(t, 'Review update');
        await tapText(t, 'Apply update');
        final confirmation = changeConfirmation(
          'Battery health updated. No change to the price comparison.',
        );
        expect(confirmation, findsOneWidget);
        expect(
          find.text('Ask about this listing').hitTestable(),
          findsOneWidget,
        );
        await t.drag(find.byType(ListView), const Offset(0, 1500));
        await t.pumpAndSettle();
        expect(find.text('Fair Price'), findsOneWidget);
        await capture(t, key, 'updated-${width.toInt()}');
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        expect(confirmation, findsNothing);
        expect(find.text('What changed'), findsNothing);
        await tapText(t, 'New +');
        expect(find.text('Upload screenshots'), findsOneWidget);
        expect(find.text('New +'), findsNothing);
        await openHistory(t);
        expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
        await capture(t, key, 'history-${width.toInt()}');
        await tapText(t, 'iPhone 13 · 128 GB');
        expect(find.text('Fair Price'), findsOneWidget);
        expect(find.text('76% battery · Used, good condition'), findsOneWidget);
        await tapText(t, 'Ask about this listing');
        expect(
          find.text('The seller says battery health is 76%.'),
          findsOneWidget,
        );
        expect(find.text('Review update'), findsNothing);
        await t.tap(find.byTooltip('Back to evaluation'));
        await t.pumpAndSettle();
        await tapText(t, 'New +');
        await tapText(t, 'Enter details manually');
        expect(find.text('₱22,000'), findsNothing);
        await tapText(t, 'Compare price');
        expect(find.text('Choose model'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('manual validation, shorthand confirmation and thin data', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const PriceCheckApp());
    await tapText(t, 'Enter details manually');
    await tapText(t, 'Compare price');
    expect(find.text('Choose model'), findsOneWidget);
    expect(find.text('Enter a price greater than zero'), findsOneWidget);
    await tapText(t, 'Asking price');
    await t.enterText(find.byType(TextField), '28000');
    await tapText(t, 'Save detail');
    await tapText(t, 'Model');
    await tapText(t, 'iPhone 14');
    await tapText(t, 'Storage');
    await tapText(t, '128 GB');
    await tapText(t, 'Compare price');
    expect(find.text('Not enough listings to compare'), findsOneWidget);
    expect(find.text('Typical asking prices'), findsNothing);
    await tapText(t, 'New +');
    await openFixture(t, Listing.demo(shorthand: true));
    await tapText(t, 'Compare price');
    expect(find.byType(EvaluationScreen), findsNothing);
    await tapText(t, 'Confirm ₱22,000');
    await tapText(t, 'Compare price');
    expect(find.text('Fair Price'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('large text and keyboard keep chat usable', (t) async {
    t.view.physicalSize = const Size(320, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(const PriceCheckApp());
    await openFixture(t, Listing.conditionDemo(76));
    await tapText(t, 'Compare price');
    await tapText(t, 'Ask about this listing');
    final session = t.widget<ChatScreen>(find.byType(ChatScreen)).session;
    final composer = find.byType(TextField);
    expect(
      t.widget<TextField>(composer).decoration?.hintText,
      'Ask a question or add a detail…',
    );
    await t.tap(composer);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    expect(t.getRect(composer).bottom, lessThan(544));
    expect(find.text('iPhone 13 · 256 GB').hitTestable(), findsOneWidget);
    await tapText(t, 'Why is the price high?');
    expect(
      find.widgetWithText(OutlinedButton, 'Why is the price high?'),
      findsNothing,
    );
    expect(
      find.textContaining('₱3,500 above the usual range of ₱19,000–₱21,000'),
      findsOneWidget,
    );
    final priorMessages = session.messages.length;
    await t.enterText(composer, 'The seller says battery health is 82%.');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Send message'));
    await t.pumpAndSettle();
    expect(session.messages, hasLength(priorMessages + 2));
    expect(find.text('Battery health · 76% → 82%'), findsOneWidget);
    expect(session.listing.battery, 76);
    await tapText(t, 'Review update');
    expect(find.byType(UpdateSheet), findsOneWidget);
    expect(session.listing.battery, 76);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await tapText(t, 'Apply update');
    expect(find.byType(EvaluationScreen), findsOneWidget);
    expect(session.listing.battery, 82);
    expect(t.takeException(), isNull);
  });
  testWidgets('clean home, empty history, picker cancel and local upload', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final demoKey = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(key: demoKey, child: const PriceCheckApp()),
    );
    final header = t.element(find.byType(SessionHeader));
    final wordmark = find.byKey(const ValueKey('home-wordmark'));
    final mascot = find.byKey(const ValueKey('home-upload-mascot'));
    final uploadCard = find.widgetWithText(FilledButton, 'Upload screenshots');
    expect(wordmark.hitTestable(), findsOneWidget);
    expect(find.descendant(of: uploadCard, matching: mascot), findsOneWidget);
    expect(find.text('Got a second hand\niPhone to check?'), findsOneWidget);
    expect(find.byType(Screenshot), findsNothing);
    expect(find.text('Check a listing'), findsNothing);
    expect(find.text('Try demo listings'), findsNothing);
    expect(find.text('Enter details manually').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Open history'), findsOneWidget);
    expect(t.getCenter(uploadCard).dy, lessThan(422));
    for (final width in [320.0, 390.0]) {
      t.view.physicalSize = Size(width, 844);
      await t.pumpAndSettle();
      await t.runAsync(
        () => Future.wait([
          for (final asset in [wordmark, mascot])
            precacheImage(t.widget<Image>(asset).image, t.element(asset)),
        ]),
      );
      await t.pumpAndSettle();
      await capture(t, demoKey, 'preswise-home-${width.toInt()}');
    }
    t.view.physicalSize = const Size(320, 844);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(uploadCard.hitTestable(), findsOneWidget);
    expect(find.text('Enter details manually').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    t.platformDispatcher.clearTextScaleFactorTestValue();
    await t.pumpAndSettle();
    await openHistory(t);
    expect(find.text('No checks yet'), findsOneWidget);
    await t.tap(find.byTooltip('Close history'));
    await t.pumpAndSettle();
    String? selectedPath;
    var calls = 0;
    mockScreenshotPicker(() {
      calls++;
      return selectedPath;
    });
    Future<void> upload() async {
      await pickScreenshot(t, 'Upload screenshots');
      await t.pumpAndSettle();
    }

    await upload();
    expect(calls, 1);
    expect(find.text('Upload screenshots'), findsOneWidget);
    expect(find.text('Check the details'), findsNothing);
    selectedPath = File('assets/sample_listing.png').absolute.path;
    await upload();
    expect(calls, 2);
    expect(find.text('Check the details'), findsOneWidget);
    expect(wordmark, findsNothing);
    expect(find.text('View screenshot'), findsOneWidget);
    final preview = t.widget<Screenshot>(find.byType(Screenshot));
    expect(preview.listing.image, isNotEmpty);
    await t.runAsync(
      () => precacheImage(
        MemoryImage(preview.listing.image!),
        t.element(find.byType(Screenshot)),
      ),
    );
    await t.pumpAndSettle();
    expect(preview.listing.sample, isFalse);
    expect(preview.listing.values, {
      'Model': 'iPhone 13',
      'Storage': '128 GB',
      'Asking price': '24500',
      'Battery health': '87',
      'Listed condition': 'Good condition',
      'Network lock': 'Factory unlocked',
    });
    expect(preview.listing.sources.values, everyElement('Demo data'));
    expect(preview.listing.value('Location'), 'Unknown');
    expect(find.text('Demo data'), findsWidgets);
    final asking = find.text('Asking price');
    final model = find.text('Model');
    final storage = find.text('Storage');
    expect(
      t.getBottomLeft(find.byType(Screenshot)).dy,
      lessThan(t.getTopLeft(asking).dy),
    );
    expect(t.getBottomLeft(asking).dy, lessThan(t.getTopLeft(model).dy));
    expect(t.getTopLeft(model).dy, t.getTopLeft(storage).dy);
    expect(t.getTopLeft(model).dx, lessThan(t.getTopLeft(storage).dx));
    await capture(t, demoKey, 'demo-upload-review-320');
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    await capture(t, demoKey, 'demo-upload-review-390');
    t.view.physicalSize = const Size(320, 844);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    await t.pumpAndSettle();
    expect(t.getTopLeft(model).dy, lessThan(t.getTopLeft(storage).dy));
    expect(model.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    t.platformDispatcher.clearTextScaleFactorTestValue();
    await t.pumpAndSettle();
    await tapText(t, 'Asking price');
    expect(find.text('Source: Demo data'), findsOneWidget);
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '24500',
    );
    await t.enterText(find.byType(TextField), '23000');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(find.text('₱24,500'), findsOneWidget);
    final compare = find.widgetWithText(FilledButton, 'Compare price');
    await t.ensureVisible(compare);
    await t.pumpAndSettle();
    await t.tap(compare);
    await t.pump();
    await t.pump(const Duration(milliseconds: 220));
    expect(find.text('Comparing prices…'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('Priced High'), findsOneWidget);
    expect(find.text('₱500 above the usual range'), findsOneWidget);
    await expectDealMascot(t, 'assets/priced_high.png');
    expect(find.text('87% battery · Good condition'), findsOneWidget);
    expect(find.text('Seller asks'), findsOneWidget);
    expect(find.text('₱24,500'), findsOneWidget);
    expect(find.text('₱20,000–₱24,000'), findsOneWidget);
    await capture(t, demoKey, 'demo-upload-evaluation-320');
    final range = t
        .widget<EvaluationScreen>(find.byType(EvaluationScreen))
        .session
        .evaluation;
    expect(range.low, 20000);
    expect(range.high, 24000);
    await tapText(t, '8 compared listings');
    final evidence = t
        .widget<EvidenceScreen>(find.byType(EvidenceScreen))
        .evaluation;
    expect(evidence.matches.map((c) => c.price).toList(), [
      18000,
      20000,
      20000,
      22000,
      22000,
      24000,
      24000,
      25000,
    ]);
    expect(evidence.matches, orderedEquals(range.matches));
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await tapText(t, 'Listing details');
    await tapEvaluationField(t, 'Asking price');
    expect(find.textContaining('Source: Demo data'), findsOneWidget);
    await t.enterText(find.byType(TextField), '22000');
    await tapText(t, 'Save detail');
    await t.drag(find.byType(ListView), const Offset(0, 2000));
    await t.pumpAndSettle();
    expect(find.text('Fair Price'), findsOneWidget);
    await expectDealMascot(t, 'assets/fair_price.png');
    expect(find.text('Matches the ₱22,000 median.'), findsNothing);
    await capture(t, demoKey, 'demo-upload-edited-320');
    expect(identical(t.element(find.byType(SessionHeader)), header), isTrue);
    expect(wordmark, findsNothing);
    expect(mascot, findsNothing);
    expect(find.byTooltip('Open history'), findsOneWidget);
    expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    await tapText(t, 'New +');
    expect(identical(t.element(find.byType(SessionHeader)), header), isTrue);
    expect(find.text('Upload screenshots'), findsOneWidget);
    expect(wordmark, findsOneWidget);
    await tapText(t, 'Enter details manually');
    final manual = t.widget<ReviewScreen>(find.byType(ReviewScreen)).draft;
    expect(manual.values, isEmpty);
    expect(manual.sources, isEmpty);
    expect(manual.image, isNull);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await openHistory(t);
    await tapText(t, 'iPhone 13 · 128 GB');
    expect(find.text('Fair Price'), findsOneWidget);
    expect(find.byKey(const ValueKey('deal-verdict-mascot')), findsOneWidget);
    expect(identical(t.element(find.byType(SessionHeader)), header), isTrue);
    expect(find.byTooltip('Close history'), findsNothing);
    expect(Navigator.of(t.element(find.byType(StartScreen))).canPop(), isFalse);
    expect(t.takeException(), isNull);
  });

  testWidgets('manual checks appear newest first without duplicate entries', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const PriceCheckApp());
    await tapText(t, 'Enter details manually');
    await fillRequired(t, model: 'iPhone 14', price: '28000');
    await tapText(t, 'Compare price');
    await tapText(t, 'New +');
    await tapText(t, 'Enter details manually');
    await fillRequired(t, model: 'iPhone 13', price: '21500');
    await tapText(t, 'Compare price');
    await openHistory(t);
    await tapText(t, 'iPhone 14 · 128 GB');
    expect(find.text('Not enough listings to compare'), findsOneWidget);
    expect(find.byTooltip('Close history'), findsNothing);
    expect(Navigator.of(t.element(find.byType(StartScreen))).canPop(), isFalse);
    await tapText(t, 'New +');
    await openHistory(t);
    expect(find.text('₱21,500'), findsOneWidget);
    expect(find.text('₱28,000'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'\w{3} \d{1,2}, \d{4}')),
      findsNWidgets(2),
    );
    expect(
      t.getTopLeft(find.text('iPhone 13 · 128 GB')).dy,
      lessThan(t.getTopLeft(find.text('iPhone 14 · 128 GB')).dy),
    );
    await tapText(t, 'iPhone 14 · 128 GB');
    expect(find.text('Not enough listings to compare'), findsOneWidget);
    await tapText(t, 'Listing details');
    await tapEvaluationField(t, 'Asking price');
    await t.enterText(find.byType(TextField), '27500');
    await tapText(t, 'Save detail');
    await tapText(t, 'New +');
    await openHistory(t);
    expect(find.text('₱27,500'), findsOneWidget);
    expect(find.text('₱28,000'), findsNothing);
    expect(find.text('iPhone 14 · 128 GB'), findsOneWidget);
    expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Home opens the start screen and saves evaluation edits in history at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: const PriceCheckApp()),
      );
      await t.pumpAndSettle();
      Future<void> select(String tab) async {
        await t.tap(find.byKey(ValueKey('$tab-tab')));
        await t.pumpAndSettle();
      }

      await select('profile');
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Upload screenshots'), findsNothing);
      expect(find.byKey(const ValueKey('home-wordmark')), findsNothing);
      await capture(t, key, 'profile-320');
      await select('home');
      expect(find.text('Upload screenshots'), findsOneWidget);
      await openFixture(t, Listing.demo());
      await tapText(t, 'Compare price');
      expect(
        t
            .getBottomLeft(
              find.widgetWithText(FilledButton, 'Ask about this listing'),
            )
            .dy,
        lessThan(t.getTopLeft(find.byType(HomeProfileBar)).dy),
      );
      await tapText(t, 'Listing details');
      await tapEvaluationField(t, 'Asking price');
      await t.enterText(find.byType(TextField), '22500');
      await tapText(t, 'Save detail');

      await select('home');
      expect(find.text('Upload screenshots'), findsOneWidget);
      expect(find.text('Enter details manually'), findsOneWidget);
      expect(find.byType(EvaluationScreen), findsNothing);

      await select('home');
      expect(find.text('Upload screenshots'), findsOneWidget);
      await openHistory(t);
      expect(find.text('₱22,500'), findsOneWidget);
      await tapText(t, 'iPhone 13 · 128 GB');
      expect(
        t
            .widget<EvaluationScreen>(find.byType(EvaluationScreen))
            .session
            .listing
            .price,
        22500,
      );

      await select('profile');
      expect(find.text('Guest'), findsOneWidget);
      await select('home');
      expect(find.text('Upload screenshots'), findsOneWidget);
      expect(find.byType(EvaluationScreen), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'compact evaluation and detail sources at 320 for all match states',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: const PriceCheckApp()),
      );
      for (final model in ['iPhone 13', 'iPhone 14', 'iPhone 15']) {
        await openFixture(t, Listing.demo()..set('Model', model));
        await tapText(t, 'Compare price');
        final enough = model == 'iPhone 13';
        expect(find.byType(PriceRange), findsNothing);
        expect(find.text('Fair Price'), enough ? findsOneWidget : findsNothing);
        expect(find.text('Listing details'), findsOneWidget);
        expect(find.text('Model'), findsNothing);
        if (!enough) {
          expect(
            find.text(
              model == 'iPhone 14'
                  ? 'Not enough listings to compare'
                  : 'Not enough listings to compare',
            ),
            findsOneWidget,
          );
        }
        expect(
          find.textContaining('matched listings · Minimum 8'),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('evaluation-field-Battery health')),
          findsNothing,
        );
        await capture(t, key, 'compact-${model.replaceAll(' ', '-')}-320');
        final count = enough
            ? 12
            : model == 'iPhone 14'
            ? 3
            : 0;
        await tapText(t, '$count compared listings');
        expect(find.text('$count sample listings'), findsOneWidget);
        expect(find.byType(PriceRange), findsNothing);
        expect(
          find.text('At least 8 matches are needed for a price range.'),
          enough ? findsNothing : findsOneWidget,
        );
        if (count == 3) {
          await capture(t, key, 'compared-listings-limited-320');
        }
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        await tapText(t, 'Listing details');
        await tapEvaluationField(t, 'Model');
        expect(
          find.textContaining('Used in comparison'),
          enough ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('Source: Buyer entry'), findsOneWidget);
        await t.tap(find.byTooltip('Cancel edit'));
        await t.pumpAndSettle();
        await tapText(t, 'New +');
      }
      for (final price in ['30000', '10000']) {
        await openFixture(t, Listing.demo()..set('Asking price', price));
        await tapText(t, 'Compare price');
        expect(
          find.text(price == '30000' ? 'Priced High' : 'Good Deal'),
          findsOneWidget,
        );
        await tapText(t, 'New +');
      }
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('repeated route actions keep the main screen mounted', (t) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(const PriceCheckApp());
    await tapText(t, 'Enter details manually');
    await fillRequired(t, model: 'iPhone 13', price: '22000');

    final compare = t
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Compare price'),
        )
        .onPressed!;
    compare();
    compare();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(EvaluationScreen), findsOneWidget);

    await tapText(t, 'Listing details');
    await tapText(t, 'Add custom detail');
    await t.enterText(find.widgetWithText(TextField, 'Detail name'), 'Box');
    await t.enterText(find.widgetWithText(TextField, 'Value'), 'Included');
    final save = t
        .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save detail'))
        .onPressed!;
    save();
    save();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final session = t
        .widget<EvaluationScreen>(find.byType(EvaluationScreen))
        .session;
    expect(session.listing.customDetails, [(name: 'Box', value: 'Included')]);

    await openHistory(t);
    final close = t
        .widget<CircleControl>(
          find.byWidgetPredicate(
            (widget) =>
                widget is CircleControl && widget.label == 'Close history',
          ),
        )
        .onTap;
    close();
    close();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(EvaluationScreen), findsOneWidget);
    expect(find.byTooltip('Close history'), findsNothing);
    await openHistory(t);
    expect(find.text('iPhone 13 · 128 GB'), findsOneWidget);
  });

  testWidgets('custom details carry from review to evaluation and history', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    await t.pumpWidget(const PriceCheckApp());
    await tapText(t, 'Enter details manually');
    await fillRequired(t, model: 'iPhone 13', price: '22000');

    final name = find.widgetWithText(TextField, 'Detail name');
    final value = find.widgetWithText(TextField, 'Value');
    await tapText(t, 'Add custom detail');
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    await tapText(t, 'Save detail');
    expect(find.text('Enter a detail name'), findsOneWidget);
    expect(find.text('Enter a value'), findsOneWidget);
    await t.enterText(name, '  MODEL  ');
    await t.enterText(value, 'Original box included');
    await tapText(t, 'Save detail');
    expect(find.text('This detail name is already in use'), findsOneWidget);
    await t.enterText(name, '  Box  ');
    await tapText(t, 'Save detail');
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('Box'), findsOneWidget);
    await tapText(t, 'Compare price');

    final session = t
        .widget<EvaluationScreen>(find.byType(EvaluationScreen))
        .session;
    expect(session.listing.customDetails, [
      (name: 'Box', value: 'Original box included'),
    ]);
    final originalResult = session.evaluation;
    await tapText(t, 'Listing details');
    await tapText(t, 'Add custom detail');
    await t.enterText(name, 'Meetup');
    await t.enterText(value, 'Near the station');
    await tapText(t, 'Save detail');
    await tapText(t, 'Meetup');
    await t.enterText(value, 'Changed but canceled');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(find.text('Near the station'), findsOneWidget);
    await tapText(t, 'Meetup');
    await t.enterText(value, 'At the mall');
    await tapText(t, 'Save detail');
    expect(changeConfirmation('Listing details updated.'), findsOneWidget);
    expect(session.evaluation.rangeVerdict, originalResult.rangeVerdict);
    expect(session.evaluation.matches, orderedEquals(originalResult.matches));

    await tapText(t, 'New +');
    await openHistory(t);
    await tapText(t, 'iPhone 13 · 128 GB');
    await tapText(t, 'Listing details');
    await tapText(t, 'Meetup');
    expect(t.widget<TextField>(value).controller!.text, 'At the mall');
    await tapText(t, 'Remove detail');
    expect(find.text('Meetup'), findsNothing);
    expect(session.listing.customDetails, [
      (name: 'Box', value: 'Original box included'),
    ]);
    expect(t.takeException(), isNull);
  });

  testWidgets('details expand and preserve edits, drafts and scroll position', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: const PriceCheckApp()));
    await openFixture(t, Listing.demo());
    await tapText(t, 'Compare price');
    final session = t
        .widget<EvaluationScreen>(find.byType(EvaluationScreen))
        .session;
    expect(find.text('Condition'), findsNothing);
    expect(find.byKey(const ValueKey('evaluation-field-Model')), findsNothing);
    expect(find.text('Edit details'), findsNothing);
    await capture(t, key, 'inline-details-320');

    await tapText(t, 'Listing details');
    expect(find.text('Condition'), findsOneWidget);
    final modelRow = find.byKey(const ValueKey('evaluation-field-Model'));
    final priceRow = find.byKey(
      const ValueKey('evaluation-field-Asking price'),
    );
    // One field-row tap opens the editor after expansion.
    final batteryRow = find.byKey(
      const ValueKey('evaluation-field-Battery health'),
    );
    expect(t.getRect(modelRow).bottom, closeTo(t.getRect(priceRow).top, .1));
    expect(t.getRect(priceRow).bottom, closeTo(t.getRect(batteryRow).top, .1));
    await t.ensureVisible(batteryRow);
    await t.pumpAndSettle();
    await t.tap(batteryRow);
    await t.pumpAndSettle();
    expect(find.byType(FieldEditor), findsOneWidget);
    expect(
      t.widget<FieldEditor>(find.byType(FieldEditor)).field,
      'Battery health',
    );
    expect(find.text('Source: Not supplied · Ask seller'), findsOneWidget);
    await t.enterText(find.byType(TextField), '101');
    await tapText(t, 'Save detail');
    expect(find.text('Enter a whole percentage from 1 to 100'), findsOneWidget);
    expect(session.listing.battery, isNull);
    await t.enterText(find.byType(TextField), '76');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(session.listing.battery, isNull);
    expect(session.evaluation.median, 22000);
    expect(session.change, isNull);
    expect(appliedChangesToast, findsNothing);

    await tapEvaluationField(t, 'Battery health');
    await t.enterText(find.byType(TextField), '76');
    await tapText(t, 'Save detail');
    expect(find.byType(FieldEditor), findsNothing);
    expect(session.evaluation.median, 22000);
    expect(session.listing.source('Battery health'), 'Buyer entry');
    t.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.text('76% battery · Used, good condition'), findsOneWidget);

    // More fields stay expanded after saving the battery edit.
    if (priceRow.evaluate().isEmpty) {
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        priceRow,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.ensureVisible(priceRow);
    await t.pumpAndSettle();
    final position = t
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final offset = position.pixels;
    await t.tap(priceRow);
    await t.pumpAndSettle();
    expect(
      t.widget<FieldEditor>(find.byType(FieldEditor)).field,
      'Asking price',
    );
    expect(
      find.textContaining('Source: Sample screenshot · Used in comparison'),
      findsOneWidget,
    );
    await t.enterText(find.byType(TextField), '0');
    await tapText(t, 'Save detail');
    expect(find.text('Enter a price greater than zero'), findsOneWidget);
    await t.enterText(find.byType(TextField), '19000');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(session.listing.price, 22000);
    expect(position.pixels, closeTo(offset, .1));
    expect(
      find.byKey(const ValueKey('evaluation-field-Asking price')),
      findsOneWidget,
    );
    await tapEvaluationField(t, 'Asking price');
    await t.enterText(find.byType(TextField), '19000');
    await tapText(t, 'Save detail');
    expect(session.listing.price, 19000);
    expect(session.evaluation.rangeVerdict, 'Good Deal');
    expect(position.pixels, closeTo(offset, .1));
    await capture(t, key, 'inline-expanded-after-edit-320');

    await tapEvaluationField(t, 'Network lock');
    await tapText(t, 'Carrier locked');
    expect(find.byType(FieldEditor), findsOneWidget);
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(session.listing.value('Network lock'), 'Factory unlocked');
    await tapEvaluationField(t, 'Network lock');
    await tapText(t, 'Carrier locked');
    await tapText(t, 'Save detail');
    expect(session.listing.value('Network lock'), 'Carrier locked');
    expect(session.evaluation.median, 22000);
    final beforeBuying = find.text('Before you buy');
    await t.scrollUntilVisible(
      beforeBuying,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final lastField = find.byKey(
      const ValueKey('evaluation-field-Activation lock'),
    );
    expect(t.getRect(lastField).bottom, lessThan(t.getRect(beforeBuying).top));
    expect(find.text('What changed'), findsNothing);
    position.jumpTo(0);
    await t.pumpAndSettle();
    await tapText(t, 'Listing details');
    expect(find.byKey(const ValueKey('evaluation-field-Model')), findsNothing);
    expect(find.text('Listing details'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'demo listings use their matched evidence and can fall back at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: const PriceCheckApp()),
      );
      final mascot = find.byKey(const ValueKey('deal-verdict-mascot'));
      for (final demo in [
        (
          battery: 94,
          verdict: 'Good Deal',
          mascot: 'assets/good_deal.png',
          support: '₱1,375 below the usual range',
          range: '₱25,875–₱27,125',
          reason: 'battery health of 90% or higher',
          firstMatch: '90%',
          count: 8,
        ),
        (
          battery: 76,
          verdict: 'Priced High',
          mascot: 'assets/priced_high.png',
          support: '₱3,500 above the usual range',
          range: '₱19,000–₱21,000',
          reason: 'battery health below 80%',
          firstMatch: '72%',
          count: 9,
        ),
      ]) {
        await openFixture(t, Listing.conditionDemo(demo.battery));
        expect(
          find.text('Demo data · Simulated details. Review before comparing.'),
          findsOneWidget,
        );
        await tapText(t, 'Compare price');
        expect(find.text('iPhone 13 · 256 GB'), findsOneWidget);
        expect(find.text('₱24,500'), findsOneWidget);
        expect(find.text(demo.verdict), findsOneWidget);
        expect(find.text(demo.support), findsOneWidget);
        await expectDealMascot(t, demo.mascot);
        expect(
          t.getCenter(mascot).dx,
          greaterThan(t.getCenter(find.text(demo.verdict)).dx),
        );
        expect(
          t.getRect(find.text(demo.support)).bottom,
          lessThan(t.getRect(find.text('Seller asks')).top),
        );
        expect(find.text(demo.range), findsOneWidget);
        final explanation = 'Compared with listings reporting ${demo.reason}.';
        expect(find.text(explanation), findsNothing);
        await capture(t, key, 'condition-demo-${demo.battery}-320');
        await tapText(t, '${demo.count} compared listings');
        expect(find.text('${demo.count} sample listings'), findsOneWidget);
        await tapText(t, 'How we matched');
        expect(find.text(explanation), findsOneWidget);
        await t.scrollUntilVisible(
          find.textContaining('${demo.firstMatch} battery'),
          180,
        );
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(find.text(demo.verdict), findsOneWidget);
        if (demo.battery == 94) {
          await tapText(t, 'Listing details');
          for (final endpoint in ['25875', '27125']) {
            await tapEvaluationField(t, 'Asking price');
            await t.enterText(find.byType(TextField), endpoint);
            await tapText(t, 'Save detail');
            await t.drag(find.byType(ListView), const Offset(0, 1200));
            await t.pumpAndSettle();
            expect(find.text('Fair Price'), findsOneWidget);
            expect(find.text('Within the usual range'), findsOneWidget);
            await expectDealMascot(t, 'assets/fair_price.png');
          }
          await capture(t, key, 'condition-demo-fair-320');
          await tapEvaluationField(t, 'Location');
          expect(find.byType(FieldEditor), findsOneWidget);
          await t.tap(find.byTooltip('Cancel edit'));
          await t.pumpAndSettle();
        } else {
          await tapText(t, 'Listing details');
          await tapEvaluationField(t, 'Battery health');
          expect(
            find.text('Source: Demo data · Used in comparison'),
            findsOneWidget,
          );
          await tapText(t, 'Remove value');
          expect(
            changeConfirmation(
              'Battery health updated. Now comparing by model and storage only.',
            ),
            findsOneWidget,
          );
          final session = t
              .widget<EvaluationScreen>(find.byType(EvaluationScreen))
              .session;
          expect(session.listing.battery, isNull);
          expect(session.evaluation.conditionMatched, isFalse);
          await t.drag(find.byType(ListView), const Offset(0, 1200));
          await t.pumpAndSettle();
          expect(find.text('Fair Price'), findsOneWidget);
          expect(find.text('17 compared listings'), findsOneWidget);
          expect(find.text('Compared by model and storage.'), findsNothing);
          await tapText(t, 'Price breakdown');
          expect(find.text('Compared by model and storage.'), findsOneWidget);
          await t.tap(find.byTooltip('Close price breakdown'));
          await t.pumpAndSettle();
          t
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await t.pumpAndSettle();
          await expectDealMascot(t, 'assets/fair_price.png');
          final sellerCheck = find.text(
            'Ask the seller for a Battery Health screenshot.',
          );
          await t.scrollUntilVisible(sellerCheck, 200);
          expect(sellerCheck, findsOneWidget);
          expect(find.text(demo.verdict), findsNothing);
          await capture(t, key, 'condition-demo-fallback-320');
        }
        await tapText(t, 'New +');
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'compact range headline includes endpoints and moves breakdown to evidence at 320',
    (t) async {
      t.view.physicalSize = const Size(320, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(key: key, child: const PriceCheckApp()),
      );
      final scenarios = [
        (
          name: 'below',
          price: '19999',
          battery: '90',
          model: 'iPhone 13',
          verdict: 'Good Deal',
        ),
        (
          name: 'low-endpoint',
          price: '20000',
          battery: '90',
          model: 'iPhone 13',
          verdict: 'Fair Price',
        ),
        (
          name: 'middle',
          price: '22000',
          battery: '90',
          model: 'iPhone 13',
          verdict: 'Fair Price',
        ),
        (
          name: 'high-endpoint',
          price: '24000',
          battery: '90',
          model: 'iPhone 13',
          verdict: 'Fair Price',
        ),
        (
          name: 'price-only-above',
          price: '24500',
          battery: '90',
          model: 'iPhone 13',
          verdict: 'Priced High',
        ),
        (
          name: 'unmatched-battery',
          price: '22000',
          battery: '76',
          model: 'iPhone 13',
          verdict: 'Fair Price',
        ),
        (
          name: 'too-few',
          price: '28000',
          battery: '87',
          model: 'iPhone 14',
          verdict: 'Not enough listings to compare',
        ),
        (
          name: 'zero',
          price: '22000',
          battery: '87',
          model: 'iPhone 15',
          verdict: 'Not enough listings to compare',
        ),
      ];
      for (final scenario in scenarios) {
        final listing = Listing.uploadDemo()
          ..set('Asking price', scenario.price)
          ..set('Model', scenario.model)
          ..set('Battery health', scenario.battery);
        await openFixture(t, listing);
        await tapText(t, 'Compare price');
        final evaluation = t
            .widget<EvaluationScreen>(find.byType(EvaluationScreen))
            .session
            .evaluation;
        expect(find.text(scenario.verdict), findsOneWidget);
        if (evaluation.enough) {
          final asset = switch (scenario.verdict) {
            'Good Deal' => 'assets/good_deal.png',
            'Priced High' => 'assets/priced_high.png',
            _ => 'assets/fair_price.png',
          };
          await expectDealMascot(t, asset);
        } else {
          expect(
            find.byKey(const ValueKey('deal-verdict-mascot')),
            findsNothing,
          );
        }
        final difference = switch (scenario.name) {
          'below' => '₱1 below the usual range',
          'price-only-above' => '₱500 above the usual range',
          _ => null,
        };
        if (difference != null) expect(find.text(difference), findsOneWidget);
        if (scenario.name == 'below') {
          final resultContext = t.element(find.byType(EvaluationScreen));
          await t.runAsync(
            () => precacheImage(
              const AssetImage('assets/second_look_mascot.png'),
              resultContext,
            ),
          );
          await t.pumpAndSettle();
        }
        if (scenario.name == 'price-only-above') {
          final heading = find.text('iPhone 13 · 128 GB');
          expect(t.getTopLeft(heading).dx, 16);
          final sellerLabel = t.getRect(find.text('Seller asks'));
          final sellerPrice = t.getRect(find.text('₱24,500'));
          final rangePrice = t.getRect(find.text('₱20,000–₱24,000'));
          expect(sellerLabel.left, sellerPrice.left);
          expect(sellerPrice.right, lessThan(rangePrice.left));
        }
        expect(find.byType(PriceRange), findsNothing);
        expect(find.textContaining('median'), findsNothing);
        expect(find.text('Above the typical range'), findsNothing);
        expect(
          find.text('Typical asking prices'),
          evaluation.enough ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('₱20,000–₱24,000'),
          evaluation.enough ? findsOneWidget : findsNothing,
        );
        await capture(t, key, 'range-headline-${scenario.name}-320');
        await tapText(t, '${evaluation.matches.length} compared listings');
        expect(
          find.text('${evaluation.matches.length} sample listings'),
          findsOneWidget,
        );
        if (evaluation.enough) {
          expect(find.byType(PriceRange), findsNothing);
          await tapText(t, 'How we matched');
          expect(find.text(comparisonDifference(evaluation)), findsOneWidget);
          await t.scrollUntilVisible(
            find.byType(PriceRange),
            160,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.byType(PriceRange), findsOneWidget);
          if (difference != null) {
            final differenceText = find.text(difference);
            await t.scrollUntilVisible(
              differenceText,
              100,
              scrollable: find.byType(Scrollable).first,
            );
            expect(differenceText, findsOneWidget);
          }
          expect(find.text('This listing'), findsWidgets);
          expect(find.text('Median'), findsWidgets);
        } else {
          expect(find.byType(PriceRange), findsNothing);
          expect(find.text('Not enough listings to compare'), findsOneWidget);
        }
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(find.text(scenario.verdict), findsOneWidget);
        expect(find.byType(HomeProfileBar), findsOneWidget);
        if (scenario.name == 'price-only-above') {
          final ask = find.widgetWithText(
            FilledButton,
            'Ask about this listing',
          );
          expect(find.bySemanticsLabel('Ask Second Look'), findsOneWidget);
          final askRect = t.getRect(ask);
          expect(askRect.left, 20);
          expect(askRect.right, 300);
          expect(
            askRect.bottom,
            lessThan(t.getTopLeft(find.byType(HomeProfileBar)).dy),
          );
          final details = find.text('Listing details');
          await t.ensureVisible(details);
          await t.pumpAndSettle();
          expect(t.getRect(details).bottom, lessThan(askRect.top));
          final lastDetail = find.byKey(
            const ValueKey('evaluation-field-Location'),
          );
          expect(lastDetail, findsNothing);
          // The summary is part of the disclosure's tap target.
          await tapText(t, '90% battery · Good condition');
          expect(find.byIcon(Icons.expand_more), findsOneWidget);
          await t.scrollUntilVisible(
            lastDetail,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await t.pumpAndSettle();
          expect(lastDetail.hitTestable(), findsOneWidget);
          expect(t.getRect(lastDetail).bottom, lessThan(askRect.top));
          await capture(t, key, 'evaluation-expanded-320');
          await t.tap(lastDetail);
          await t.pumpAndSettle();
          expect(find.byType(FieldEditor), findsOneWidget);
          await t.tap(find.byTooltip('Cancel edit'));
          await t.pumpAndSettle();
          t
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await t.pumpAndSettle();
          await tapText(t, 'Listing details');
          expect(lastDetail, findsNothing);
        }
        expect(t.takeException(), isNull);
        await tapText(t, 'New +');
      }
    },
  );
}

Future<void> fillRequired(
  WidgetTester t, {
  required String model,
  required String price,
}) async {
  await tapText(t, 'Asking price');
  await t.enterText(find.byType(TextField), price);
  await tapText(t, 'Save detail');
  await tapText(t, 'Model');
  await tapText(t, model);
  await tapText(t, 'Storage');
  await tapText(t, '128 GB');
}

Future<void> tapEvaluationField(WidgetTester t, String field) async {
  final row = find.byKey(ValueKey('evaluation-field-$field'));
  if (row.evaluate().isEmpty) {
    t.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      row,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  if (row.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(row);
    await t.pumpAndSettle();
  }
  await t.tap(row);
  await t.pumpAndSettle();
}
