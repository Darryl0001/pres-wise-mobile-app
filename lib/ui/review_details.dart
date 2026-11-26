part of 'app.dart';

class _ListingReadings extends StatelessWidget {
  const _ListingReadings({required this.readings});

  final List<ListingReading> readings;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('How we read the listing'),
    tilePadding: const EdgeInsets.symmetric(horizontal: 8),
    childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final row in readings)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('${row.field} · ${row.meaning}'),
        ),
    ],
  );
}

class _ReviewScreenshotRow extends StatelessWidget {
  const _ReviewScreenshotRow({
    required this.listing,
    this.onView,
    this.onReplace,
    this.onAdd,
  });

  final Listing listing;
  final VoidCallback? onView, onReplace, onAdd;

  @override
  Widget build(BuildContext context) => Material(
    color: canvas,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: onView,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    spacing: 10,
                    children: [
                      SizedBox.square(
                        dimension: 50,
                        child: ExcludeSemantics(
                          child: Screenshot(listing: listing, cornerRadius: 8),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          listing.screenshots.length > 1
                              ? 'View ${listing.screenshots.length} screenshots'
                              : 'View screenshot',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: onView == null ? muted : ink,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: muted,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: onReplace,
              child: const Text(
                'Replace',
                semanticsLabel: 'Replace screenshots',
              ),
            ),
          ],
        ),
        if (listing.screenshots.length < maxListingScreenshots) ...[
          const Divider(height: 1),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
              label: const Text('Add screenshots'),
            ),
          ),
        ],
      ],
    ),
  );
}

Future<({String value, bool manual})?> _chooseScreenshotValue(
  BuildContext context,
  String field,
  List<ScreenshotValue> choices,
) => showModalBottomSheet<({String value, bool manual})>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => _EvaluationSheet(
    title: 'Choose ${field.toLowerCase()}',
    children: [
      for (final choice in choices)
        ListTile(
          title: Text(switch (field) {
            'Asking price' => pesos(double.parse(choice.value)),
            'Battery health' => '${choice.value}%',
            _ => choice.value,
          }),
          subtitle: Text('Screenshot ${choice.screenshot}'),
          onTap: () =>
              _dismissRoute(context, (value: choice.value, manual: false)),
        ),
      TextButton(
        onPressed: () => _dismissRoute(context, (value: '', manual: true)),
        child: const Text('Enter a different value'),
      ),
      if (!const {'Model', 'Storage', 'Asking price'}.contains(field))
        TextButton(
          onPressed: () => _dismissRoute(context, (value: '', manual: false)),
          child: const Text('Leave unknown'),
        ),
    ],
  ),
);

class _ReviewFieldCard extends StatelessWidget {
  const _ReviewFieldCard({
    required this.listing,
    required this.field,
    this.error,
    this.onTap,
  });

  final Listing listing;
  final String field;
  final String? error;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asking = field == 'Asking price';
    final value = displayValue(listing, field);
    return Material(
      color: asking ? _rangeSurface : canvas,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: error == null ? line : theme.colorScheme.error),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(asking ? 14 : 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(
                      field,
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                    ),
                    Text(
                      value,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: asking ? 26 : 17,
                        fontWeight: FontWeight.w700,
                        color: value == 'Unknown' ? muted : ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (listing.source(field) == 'Demo data')
                      Text(
                        'Demo data',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                        ),
                      ),
                    if (error case final message?)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
