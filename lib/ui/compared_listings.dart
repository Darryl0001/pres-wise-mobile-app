part of 'app.dart';

String comparisonDifference(Evaluation e) {
  final delta = e.listing.price - e.median;
  if (delta == 0) return 'Matches the ${pesos(e.median)} median.';
  return '${pesos(delta.abs())} ${delta > 0 ? 'above' : 'below'} the ${pesos(e.median)} median.';
}

class PriceRange extends StatelessWidget {
  const PriceRange({super.key, required this.evaluation});
  final Evaluation evaluation;
  @override
  Widget build(BuildContext context) {
    final e = evaluation;
    const medianLabel = 'Median';
    final rangeLabel = _rangeLabel(e);
    double fraction(double price) => e.high == e.low
        ? .5
        : ((price - e.low) / (e.high - e.low)).clamp(0.0, 1.0);
    final labelStyle = Theme.of(context).textTheme.bodySmall!
        .copyWith(fontSize: 12, height: 1.3, color: muted);
    return Semantics(
      label:
          '$rangeLabel ${pesos(e.low)} to ${pesos(e.high)}. This listing ${pesos(e.listing.price)}. $medianLabel ${pesos(e.median)}.',
      child: LayoutBuilder(
        builder: (context, box) {
          final thisLabel = TextPainter(
            text: TextSpan(text: 'This listing', style: labelStyle),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
          )..layout(maxWidth: box.maxWidth);
          final medianText = TextPainter(
            text: TextSpan(text: medianLabel, style: labelStyle),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
          )..layout(maxWidth: box.maxWidth);
          final labelHeight = thisLabel.height > medianText.height
              ? thisLabel.height
              : medianText.height;
          final thisWidth = thisLabel.width;
          final medianWidth = medianText.width;
          thisLabel.dispose();
          medianText.dispose();
          final listingX = 8 + fraction(e.listing.price) * (box.maxWidth - 16);
          final medianX = 8 + fraction(e.median) * (box.maxWidth - 16);
          final lineY = labelHeight + 18;
          double labelLeft(double x, double width) =>
              (x - width / 2).clamp(0.0, box.maxWidth - width);
          return Column(
            children: [
              SizedBox(
                height: labelHeight * 2 + 38,
                child: Stack(
                  children: [
                    Positioned(
                      left: labelLeft(listingX, thisWidth),
                      top: 0,
                      width: thisWidth,
                      child: Text('This listing', style: labelStyle),
                    ),
                    Positioned(
                      left: listingX - .5,
                      top: labelHeight + 2,
                      child: Container(width: 1, height: 10, color: muted),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      top: lineY - 1.5,
                      child: Container(height: 3, color: line),
                    ),
                    Positioned(
                      left: medianX - 1,
                      top: lineY,
                      child: Container(width: 2, height: 14, color: muted),
                    ),
                    Positioned(
                      left: listingX - 8,
                      top: lineY - 8,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: lime,
                          shape: BoxShape.circle,
                          border: Border.all(color: ink, width: 1.5),
                        ),
                      ),
                    ),
                    Positioned(
                      left: labelLeft(medianX, medianWidth),
                      top: lineY + 18,
                      width: medianWidth,
                      child: Text(medianLabel, style: labelStyle),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    pesos(e.low),
                    style: const TextStyle(fontSize: 14, color: muted),
                  ),
                  Text(
                    pesos(e.high),
                    style: const TextStyle(fontSize: 14, color: muted),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class EvidenceScreen extends StatelessWidget {
  const EvidenceScreen({super.key, required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final e = evaluation;
    final count = e.matches.length;
    final textTheme = Theme.of(context).textTheme;
    final countCard = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        border: Border.all(color: line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          Text(
            e.usesCollectedDataset
                ? '$count ${count == 1 ? 'match' : 'matches'}'
                : '$count sample ${count == 1 ? 'listing' : 'listings'}',
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            e.usesCollectedDataset
                ? '${e.recencyDays}-day window'
                : 'Last ${e.recencyDays} days',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: _ContentWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ListingPageHeader(
                title: 'Compared listings',
                listing: e.listing,
              ),
              Expanded(
                child: _ResponsiveList(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  primaryFlex: 4,
                  secondaryFlex: 6,
                  stackedGap: count > 0 ? 18 : 0,
                  primary: [
                    if (e.enough)
                      _SummaryPair(
                        _SummaryPrice(
                          label: 'Median asking price',
                          price: pesos(e.medianAskingPrice),
                          highlight: true,
                          large: true,
                        ),
                        countCard,
                        firstFlex: 6,
                        secondFlex: 5,
                      )
                    else
                      countCard,
                    const SizedBox(height: 12),
                    if (e.enough)
                      _EvidenceDetails(evaluation: e)
                    else ...[
                      Text(
                        e.stoppedReason ?? 'Not enough listings to compare',
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (e.stoppedReason == null)
                        Text(
                          'At least ${e.requiredMatches} matches are needed for a price range.',
                          style: textTheme.bodySmall,
                        ),
                    ],
                  ],
                  secondary: [
                    if (count > 0) ...[
                      Semantics(
                        header: true,
                        child: Text(
                          e.usesCollectedDataset
                              ? 'Listings used'
                              : 'Sample listings',
                          style: textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final (index, listing) in e.matches.indexed)
                        _ComparedListingRow(listing: listing, index: index),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EvidenceDetails extends StatelessWidget {
  const _EvidenceDetails({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final e = evaluation;
    final textTheme = Theme.of(context).textTheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: line),
    );
    return ExpansionTile(
      key: const PageStorageKey('listing-match-details'),
      title: const Text('How we matched'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      minTileHeight: 48,
      shape: shape,
      collapsedShape: shape,
      children: [
        Text('Matched by model and storage.', style: textTheme.bodySmall),
        if (e.conditionMatched)
          Text(e.explanation!, style: textTheme.bodySmall),
        for (final skippedFilter in e.skippedFilters)
          Text(skippedFilter, style: textTheme.bodySmall),
        const SizedBox(height: 12),
        _ComparisonPriceRow(
          label: 'Seller asks',
          price: pesos(e.listing.price),
        ),
        if (e.adjustmentBase case (final low, final high)) ...[
          DetailRow(
            label: 'Base range',
            value: _priceSpan(low, high),
            note: _adjustmentBasis(e),
          ),
          _DeductionDetails(evaluation: e),
        ],
        _DefectImpactNotes(evaluation: e),
        if (e.hasPriceAdjustment)
          _ComparisonPriceRow(
            label: 'Estimated median',
            price: pesos(e.median),
          ),
        Text(comparisonDifference(e), style: textTheme.bodySmall),
        section(context, _rangeLabel(e)),
        PriceRange(evaluation: e),
        const SizedBox(height: 8),
        Text(switch (e.defectComparison) {
          final defect? when !e.hasPriceAdjustment =>
            'Middle half of matched asking prices reporting ${defect.defect}.',
          _ when e.hasPriceAdjustment =>
            'These listings provide the starting range for the estimate.',
          _ when e.priceIsReference => _referenceBasis,
          _ => 'Middle half of matched asking prices.',
        }, style: textTheme.bodySmall),
        if (e.rangeDifferenceText case final difference?)
          Text(difference, style: textTheme.bodySmall),
      ],
    );
  }
}

class _ComparedListingRow extends StatefulWidget {
  const _ComparedListingRow({required this.listing, required this.index});

  final Comparable listing;
  final int index;

  @override
  State<_ComparedListingRow> createState() => _ComparedListingRowState();
}

class _ComparedListingRowState extends State<_ComparedListingRow> {
  final expansion = ExpansibleController();

  @override
  void dispose() {
    expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.listing;
    final textTheme = Theme.of(context).textTheme;
    final metadata = [
      if (c.source == 'generated') 'Generated example',
      if (c.source == 'collected') 'Collected listing',
      if (c.age case final age?)
        '$age ${age == 1 ? 'day' : 'days'} ago'
      else
        'Age unknown',
      if (c.battery != 'Unknown') '${c.battery} battery',
      if (c.condition case final condition? when condition.isNotEmpty)
        condition,
    ].join(' · ');
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Expansible(
        key: PageStorageKey('sample-listing-${widget.index}'),
        controller: expansion,
        maintainState: false,
        headerBuilder: (context, animation) => Semantics(
          button: true,
          expanded: expansion.isExpanded,
          child: InkWell(
            onTap: expansion.toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                spacing: 3,
                children: [
                  Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Text(
                          c.location,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            pesos(c.price),
                            semanticsLabel: 'Asking price ${pesos(c.price)}',
                            textAlign: TextAlign.end,
                            style: _comparisonAmountStyle.copyWith(
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Text(metadata, style: textTheme.bodySmall),
                      ),
                      Transform.rotate(
                        angle: animation.value * math.pi,
                        child: const Icon(
                          Icons.expand_more,
                          size: 20,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        bodyBuilder: (context, _) => Column(
          children: [
            DetailRow(
              label: 'Model',
              value: '${c.model} · ${c.storage}',
              verticalPadding: 8,
            ),
            DetailRow(
              label: 'Battery health',
              value: c.battery,
              verticalPadding: 8,
            ),
            DetailRow(
              label: 'Condition',
              value: c.condition ?? 'Unknown',
              verticalPadding: 8,
            ),
            DetailRow(
              label: 'Repairs',
              value: c.repairs ?? 'Unknown',
              verticalPadding: 8,
              divider: false,
            ),
          ],
        ),
      ),
    );
  }
}
