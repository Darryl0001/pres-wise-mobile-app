import 'package:flutter_test/flutter_test.dart' hide Evaluation;
import 'package:price_check/domain/evaluation.dart';

void main() {
  test(
    'range headline includes both endpoints and uses the displayed range',
    () {
      final listing = Listing.uploadDemo()..set('Battery health', '');
      for (final entry in {
        19999: 'Good Deal',
        20000: 'Fair Price',
        24000: 'Fair Price',
        24001: 'Priced High',
        24500: 'Priced High',
        25300: 'Priced High',
      }.entries) {
        listing.set('Asking price', '${entry.key}');
        expect(Evaluation(listing).rangeVerdict, entry.value);
      }
      listing.set('Asking price', '22000');
      listing.set('Battery health', '76');
      expect(Evaluation(listing).median, 22000);
      expect(Evaluation(listing).uses('Battery health'), isFalse);
      expect(Evaluation(listing).rangeVerdict, 'Fair Price');
      listing.set('Model', 'iPhone 14');
      expect(
        Evaluation(listing).rangeVerdict,
        'Not enough listings to compare',
      );
    },
  );
  test('upload demo is explicit, uses exact comparables and recalculates', () {
    final listing = Listing.uploadDemo();
    final session = Session(listing);
    expect(listing.simulated, isTrue);
    expect(listing.battery, 87);
    expect(listing.value('Listed condition'), 'Good condition');
    for (final field in fields.where(
      (field) => !listing.values.containsKey(field),
    )) {
      expect(listing.value(field), 'Unknown');
      expect(listing.source(field), 'Not supplied');
    }
    expect(session.evaluation.prices, [
      18000,
      20000,
      20000,
      22000,
      22000,
      24000,
      24000,
      25000,
    ]);
    expect(session.evaluation.median, 22000);
    expect(session.evaluation.low, 20000);
    expect(session.evaluation.high, 24000);
    expect(session.evaluation.matchedDetails.keys, ['Battery health']);
    expect(session.evaluation.listing.price - session.evaluation.median, 2500);
    expect(session.evaluation.dealVerdict, DealVerdict.pricedHigh);
    expect(
      session.evaluation.rangeDifferenceText,
      '₱500 above the usual range',
    );
    session.commit(listing.copy()..set('Asking price', '22000'));
    expect(session.evaluation.dealVerdict, DealVerdict.fairPrice);
    expect(session.listing.source('Asking price'), 'Buyer entry');
    session.commit(session.listing.copy()..set('Battery health', ''));
    expect(session.evaluation.dealVerdict, DealVerdict.fairPrice);
    expect(session.evaluation.matches, hasLength(12));
    expect(Listing().values, isEmpty);
  });
  test('sample percentiles and seller update are deterministic', () {
    final s = Session(Listing.demo());
    expect(s.evaluation.matches.length, 12);
    expect(s.evaluation.low, 20000);
    expect(s.evaluation.high, 24000);
    expect(s.evaluation.median, 22000);
    expect(s.evaluation.rangeVerdict, 'Fair Price');
    s.send('What if the battery is 76%?');
    expect(s.pendingBattery, isNull);
    s.send('The seller says battery health is 76%.');
    expect(s.pendingBattery, 76);
    expect(s.listing.battery, isNull);
    s.applyPending();
    expect(s.listing.source('Battery health'), 'Seller, via chat');
    expect(s.listing.battery, 76);
    expect(s.evaluation.median, 22000);
    expect(s.evaluation.rangeVerdict, 'Fair Price');
    s.applyPending();
    expect(s.listing.battery, 76);
  });
  test('thin data and nonmatching storage never produce an evaluation', () {
    final l = Listing.demo()..set('Model', 'iPhone 14');
    expect(Evaluation(l).matches.length, 3);
    expect(Evaluation(l).enough, isFalse);
    l.set('Storage', '512 GB');
    expect(Evaluation(l).matches, isEmpty);
  });
  test('invalid seller percentages are rejected; edits remain isolated', () {
    final s = Session(Listing.demo());
    final draft = s.listing.copy()..set('Asking price', '10000');
    expect(s.listing.price, 22000);
    expect(draft.price, 10000);
    s.send('Seller says battery is 101%');
    expect(s.pendingBattery, isNull);
  });
  test(
    'demo verdicts use distinct battery-matched evidence at the same price',
    () {
      final high = Evaluation(Listing.conditionDemo(94));
      final low = Evaluation(Listing.conditionDemo(76));
      expect(high.listing.price, 24500);
      expect(low.listing.price, high.listing.price);
      expect(high.listing.value('Model'), low.listing.value('Model'));
      expect(high.listing.value('Storage'), low.listing.value('Storage'));
      expect(high.rangeVerdict, 'Good Deal');
      expect(high.rangeDifferenceText, '₱1,375 below the usual range');
      expect(low.rangeVerdict, 'Priced High');
      expect(low.rangeDifferenceText, '₱3,500 above the usual range');
      expect((high.low, high.high), (25875, 27125));
      expect((low.low, low.high), (19000, 21000));
      expect(high.matches, hasLength(8));
      expect(low.matches, hasLength(9));
      expect(high.matches.toSet().intersection(low.matches.toSet()), isEmpty);
      expect(high.matchedDetails.keys, ['Battery health']);
      expect(low.matchedDetails.keys, ['Battery health']);
      expect(
        high.matches,
        everyElement(
          predicate<Comparable>(
            (c) => int.parse(c.battery.replaceAll('%', '')) >= 90,
          ),
        ),
      );
      expect(
        low.matches,
        everyElement(
          predicate<Comparable>(
            (c) => int.parse(c.battery.replaceAll('%', '')) < 80,
          ),
        ),
      );
      for (final endpoint in [high.low, high.high]) {
        final within = Evaluation(
          high.listing.copy()..set('Asking price', '$endpoint'),
        );
        expect(within.rangeVerdict, 'Fair Price');
        expect(within.rangeDifferenceText, isNull);
      }
      final fallback = Evaluation(
        high.listing.copy()..set('Battery health', ''),
      );
      expect(fallback.matches, hasLength(17));
      expect(fallback.conditionMatched, isFalse);
      expect(fallback.dealVerdict, DealVerdict.fairPrice);
      expect(fallback.rangeVerdict, 'Fair Price');
      expect(
        fallback.explanation,
        'Ask the seller for a Battery Health screenshot.',
      );
    },
  );

  test('only supported condition and repair filters affect the evidence', () {
    final listing = Listing.uploadDemo()..set('Repairs', 'No repairs');
    const known = Comparable(
      24000,
      'Manila',
      1,
      'Unknown',
      repairs: ' no  repairs ',
      condition: 'Used, good condition',
    );
    const other = Comparable(
      19000,
      'Manila',
      2,
      'Unknown',
      repairs: 'Screen replaced',
    );
    final withRepairs = Evaluation(
      listing,
      listings: [...List.filled(8, known), other],
    );
    expect(withRepairs.matches, everyElement(known));
    expect(withRepairs.matchedDetails.keys, ['Repairs']);
    expect(withRepairs.explanation, contains('repair history'));
    final withCondition = Evaluation(
      listing.copy()..set('Repairs', ''),
      listings: [...List.filled(8, known), other],
    );
    expect(withCondition.matchedDetails.keys, ['Listed condition']);
    final unsupported = Evaluation(
      listing,
      listings: [
        ...List.filled(7, known),
        other,
        const Comparable(24000, 'Manila', 29, '87%', repairs: 'No repairs'),
      ],
    );
    expect(unsupported.matches, hasLength(8));
    expect(unsupported.conditionMatched, isFalse);
    expect(unsupported.explanation, contains('photos'));
  });

  test('offline evaluations lead with price for faults and buying checks for setup risks', () {
    final session = Session(Listing.conditionDemo(94));
    final original = session.evaluation;
    expect(original.rangeVerdict, 'Good Deal');
    session.commit(
      session.listing.copy()
        ..set('Known defects', 'No Face ID, no to reset & update'),
    );
    final restricted = session.evaluation;
    expect(restricted.rangeVerdict, 'Verify before buying');
    expect(restricted.dealVerdict, isNull);
    expect(restricted.priceIsReference, isTrue);
    expect(restricted.sellerCheck, contains('reset and activated'));
    expect((restricted.low, restricted.high), (original.low, original.high));
    expect(session.change, contains('Buying guidance updated.'));

    session.commit(session.listing.copy()..set('Known defects', 'No Face ID'));
    expect(session.evaluation.rangeVerdict, 'Good Deal');
    expect(
      session.evaluation.verdict?.kind,
      EvaluationVerdictKind.reportedDefects,
    );
    expect(session.evaluation.verdict?.summary, 'No Face ID');
    expect(session.evaluation.priceIsReference, isTrue);
    session.commit(session.listing.copy()..set('Activation lock', 'Enabled'));
    expect(session.evaluation.rangeVerdict, 'Activation Lock reported');
    expect(session.evaluation.enough, isFalse);
    expect(session.evaluation.matches, isEmpty);
  });
}
