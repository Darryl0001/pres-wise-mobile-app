part of 'app.dart';

const _rangeSurface = Color(0xFFE0EFFB);

String _rangeLabel(Evaluation evaluation) => switch (evaluation) {
  _ when evaluation.partialEstimate => 'Partial estimate',
  _ when evaluation.hasPriceAdjustment => 'Estimated range',
  _ when evaluation.priceIsReference => 'Price reference',
  _ when evaluation.defectComparison != null => 'Range with same defects',
  _ => 'Typical asking prices',
};

String _priceSpan(num low, num high) => '${pesos(low)}–${pesos(high)}';
String _adjustmentBasis(Evaluation evaluation) => [
  if (evaluation.adjustment != null || evaluation.priceIsReference)
    'No reported defects',
  if (evaluation.repairImpact?.amount != null) 'No reported repairs',
].join(' · ');
String _deductionAmount(int amount) =>
    amount == 0 ? pesos(0) : '−${pesos(amount)}';

class _EvaluationVerdict extends StatelessWidget {
  const _EvaluationVerdict({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final deal = evaluation.dealVerdict;
    final theme = Theme.of(context).textTheme;
    final support = deal == null
        ? evaluation.stoppedReason
        : evaluation.rangeDifferenceText ??
              'Within the ${evaluation.rangeDescription}';
    final kind = evaluation.verdict?.kind;
    final title =
        evaluation.stoppedReason != null &&
            kind != EvaluationVerdictKind.activationLocked
        ? 'Comparison unavailable'
        : !evaluation.enough &&
              evaluation.stoppedReason == null &&
              kind != EvaluationVerdictKind.verifyBeforeBuying
        ? 'Not enough listings to compare'
        : evaluation.rangeVerdict;
    final color = switch (deal) {
      DealVerdict.goodDeal => const Color(0xFFEAF2DD),
      DealVerdict.fairPrice => const Color(0xFFE7F1FA),
      DealVerdict.pricedHigh => const Color(0xFFFFF0CA),
      null => const Color(0xFFF0EBE0),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: theme.headlineMedium?.copyWith(
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      height: 1.13,
                    ),
                  ),
                ),
                if (support != null && support != title) ...[
                  const SizedBox(height: 4),
                  Text(support, style: theme.bodySmall),
                ],
              ],
            ),
          ),
          if (deal != null) ...[
            const SizedBox(width: 8),
            _PriceMascot(
              key: const ValueKey('deal-verdict-mascot'),
              verdict: deal,
              size: 62,
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryPair extends StatelessWidget {
  const _SummaryPair(
    this.first,
    this.second, {
    this.firstFlex = 1,
    this.secondFlex = 1,
  });

  final Widget first, second;
  final int firstFlex, secondFlex;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth < 276 * textScale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 8), second],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: firstFlex, child: first),
            const SizedBox(width: 8),
            Expanded(flex: secondFlex, child: second),
          ],
        ),
      );
    },
  );
}

class _SummaryPrice extends StatelessWidget {
  const _SummaryPrice({
    required this.label,
    required this.price,
    this.highlight = false,
    this.large = false,
  });

  final String label, price;
  final bool highlight, large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      padding: large
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 13)
          : const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: highlight ? _rangeSurface : null,
        border: highlight ? null : Border.all(color: line),
        borderRadius: BorderRadius.circular(large ? 14 : 12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.bodySmall?.copyWith(fontSize: large ? 14 : 12),
          ),
          const SizedBox(height: 2),
          Text(
            price,
            style: theme.titleLarge?.copyWith(
              fontSize: large ? 22 : 16,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryAction extends StatelessWidget {
  const _SummaryAction({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.icon,
    this.expanded,
    this.outlined = true,
    this.color,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool? expanded;
  final bool outlined;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      expanded: expanded,
      child: Material(
        color: color ?? Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            outlined || color != null ? 12 : 0,
          ),
          side: outlined ? const BorderSide(color: line) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: outlined || color != null ? 8 : 2,
                vertical: 10,
              ),
              child: Row(
                children: [
                  if (icon case final leading?) ...[
                    Icon(leading, size: 15, color: ink),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.bodyMedium?.copyWith(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (subtitle case final summary?)
                          Text(
                            summary,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodySmall?.copyWith(fontSize: 11),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    expanded == true ? Icons.expand_more : Icons.chevron_right,
                    size: 15,
                    color: muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvaluationSheet extends StatefulWidget {
  const _EvaluationSheet({
    required this.title,
    required this.children,
    this.canExpand = false,
  });

  final String title;
  final List<Widget> children;
  final bool canExpand;

  @override
  State<_EvaluationSheet> createState() => _EvaluationSheetState();
}

class _EvaluationSheetState extends State<_EvaluationSheet> {
  bool fullScreen = false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      constraints: widget.canExpand
          ? BoxConstraints(
              minHeight: fullScreen ? constraints.maxHeight : 0,
              maxHeight: constraints.maxHeight * (fullScreen ? 1 : .82),
            )
          : null,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: widget.canExpand
                  ? const EdgeInsets.fromLTRB(6, 0, 6, 12)
                  : const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: Row(
                children: [
                  if (widget.canExpand)
                    IconButton(
                      tooltip: fullScreen
                          ? 'Collapse price breakdown'
                          : 'Expand price breakdown',
                      icon: Icon(
                        fullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
                      ),
                      onPressed: () => setState(() => fullScreen = !fullScreen),
                    )
                  else
                    const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: widget.canExpand ? 18 : null,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close ${widget.title.toLowerCase()}',
                    icon: const Icon(Icons.close),
                    onPressed: () => _dismissRoute(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: widget.canExpand
                    ? const EdgeInsets.fromLTRB(16, 0, 16, 20)
                    : const EdgeInsets.fromLTRB(20, 0, 20, 18),
                children: widget.children,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PriceBreakdown extends StatelessWidget {
  const _PriceBreakdown({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final e = evaluation;
    return _EvaluationSheet(
      title: 'Price breakdown',
      canExpand: true,
      children: [
        if (e.enough) ...[
          _SummaryPrice(
            label: _rangeLabel(e),
            price: _priceSpan(e.low, e.high),
            highlight: true,
            large: true,
          ),
          if (e.adjustmentBase case (final low, final high)) ...[
            const SizedBox(height: 16),
            _ComparisonPriceRow(
              label: 'Base range',
              price: _priceSpan(low, high),
              verticalPadding: 0,
            ),
            const SizedBox(height: 4),
            Text(
              _adjustmentBasis(e),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            _DeductionDetails(evaluation: e),
          ] else ...[
            const SizedBox(height: 12),
            if (e.priceIsReference)
              const Text(_referenceBasis)
            else if (e.defectComparison case final comparison?)
              Text('Matched listings with ${comparison.defect}.')
            else
              Text(
                e.conditionMatched
                    ? e.explanation!
                    : 'Compared by model and storage.',
              ),
            if (e.priceVerdict case final reference? when e.dealVerdict == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    _PriceMascot(
                      key: const ValueKey('reference-price-mascot'),
                      verdict: reference,
                      size: 40,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(reference.label)),
                  ],
                ),
              ),
          ],
        ] else
          const Text('Not enough phone listings to compare.'),
        if (e.repairImpact
            case RepairImpact(status: RepairImpactStatus.matched, :final label)
            when e.enough)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Repair history matched · $label',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (e.repairImpact
            case RepairImpact(
              status: RepairImpactStatus.verify,
              :final reason,
              :final note,
            )
            when e.enough) ...[
          const SizedBox(height: 12),
          Text(
            'Repair deduction',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            reason?.contains('unavailable') == true
                ? 'The price range excludes a repair deduction.'
                : reason ?? note,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        _DefectImpactNotes(evaluation: e),
        if (e.aiEstimateUnavailable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _dismissRoute(context, true),
              child: const Text('Retry AI estimate'),
            ),
          ),
        if (e.accessoryValues.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          Text(
            'Accessory value',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Separate from the phone estimate.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          for (final accessory in e.accessoryValues)
            DetailRow(
              label: accessory.label,
              value: switch (accessory) {
                AccessoryValue(:final amount?) => pesos(amount),
                AccessoryValue(:final low?, :final high?) => _priceSpan(
                  low.toDouble(),
                  high.toDouble(),
                ),
                AccessoryValue(status: AccessoryValueStatus.unestimated) =>
                  'Value unestimated',
                _ => 'Included',
              },
              note: switch (accessory.status) {
                AccessoryValueStatus.sellerStated => 'Seller-stated value',
                AccessoryValueStatus.optionalAddOn =>
                  'Optional add-on · Extra charge',
                AccessoryValueStatus.aiEstimated =>
                  'AI-estimated used value\n${accessory.note ?? ''}'
                      .trimRight(),
                _ => switch (accessory.observations) {
                  final count? => 'From $count recent used asking prices',
                  null => accessory.note,
                },
              },
              verticalPadding: 10,
            ),
        ],
      ],
    );
  }
}

class _DeductionDetails extends StatelessWidget {
  const _DeductionDetails({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final adjustment = evaluation.adjustment;
    final repair = evaluation.repairImpact;
    final localizations = MaterialLocalizations.of(context);
    final evidenceWindow = switch ((
      adjustment?.sampleStart,
      adjustment?.sampleEnd,
    )) {
      (final start?, final end?) =>
        '${localizations.formatShortDate(start)} – ${localizations.formatShortDate(end)}',
      _ => null,
    };
    final rows = [
      if (adjustment != null)
        if (adjustment.usesAI)
          ...adjustment.aiLines
              .where((line) => line.amount != null)
              .map((line) => (line: line, paired: false))
        else
          (
            line: AIDefectLine(
              [evaluation.defectComparison!.defect],
              adjustment.deduction,
              'Based on ${adjustment.samplePairs} pairs of sample asking prices.',
            ),
            paired: true,
          ),
      if (repair?.amount != null)
        (
          line: AIDefectLine([repair!.label], repair.amount, repair.note),
          paired: false,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Text(
          adjustment == null
              ? 'AI repair estimate'
              : adjustment.usesAI
              ? (repair?.amount == null
                    ? 'AI defect estimates'
                    : 'AI repair and defect estimates')
              : 'Estimated deductions',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        for (final (:line, :paired) in rows) ...[
          ExpansionTile(
            key: PageStorageKey(line.faults.join(' + ')),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(flex: 3, child: Text(line.faults.join(' + '))),
                const SizedBox(width: 10),
                Flexible(
                  flex: 2,
                  child: Text(
                    _deductionAmount(line.amount!),
                    textAlign: TextAlign.end,
                    style: _comparisonAmountStyle,
                  ),
                ),
              ],
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.only(bottom: 10),
            children: [
              SizedBox(
                width: double.infinity,
                child: Text(
                  line.note,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (!paired) ...[
                const SizedBox(height: 4),
                Text(
                  'AI estimate based on the listing and base range.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (paired && evidenceWindow != null)
                Text(
                  evidenceWindow,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          if (rows.length > 1) const Divider(height: 1),
        ],
        if (rows.length > 1) ...[
          const SizedBox(height: 4),
          _ComparisonPriceRow(
            label: 'Total deduction',
            price: _deductionAmount(evaluation.totalDeduction),
          ),
        ],
      ],
    );
  }
}

class _BuyingChecks extends StatelessWidget {
  const _BuyingChecks({required this.evaluation});

  final Evaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final verdict = evaluation.verdict;
    final readings = evaluation.readings
        .where((row) => row.field == 'Repairs' || row.question != null)
        .toList();
    final remarks = <String>{
      evaluation.sellerCheck,
      if (evaluation.repairImpact case RepairImpact(
        status: RepairImpactStatus.verify,
        :final note,
      ))
        note,
      ...evaluation.sellerQuestions,
      ...evaluation.warnings,
    };
    return _EvaluationSheet(
      title: 'Before you buy',
      children: [
        if (verdict?.summary case final summary?
            when verdict?.isBuyingCheck == true) ...[
          if (verdict?.kind == EvaluationVerdictKind.reportedDefects)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'Reported defects',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          Text(summary),
          const SizedBox(height: 14),
        ],
        if (readings.isNotEmpty) _ListingReadings(readings: readings),
        for (final remark in remarks)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(remark),
          ),
      ],
    );
  }
}
