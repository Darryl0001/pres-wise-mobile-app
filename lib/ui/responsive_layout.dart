part of 'app.dart';

const _splitLayoutWidth = 740.0;

class _ContentWidth extends StatelessWidget {
  const _ContentWidth({required this.child, this.maxWidth = 1120});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class _AdaptiveColumns extends StatelessWidget {
  const _AdaptiveColumns({
    required this.primary,
    required this.secondary,
    this.primaryFlex = 5,
    this.secondaryFlex = 5,
    this.stackedGap = 12,
    this.align = CrossAxisAlignment.start,
  });

  final Widget primary, secondary;
  final int primaryFlex, secondaryFlex;
  final double stackedGap;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < _splitLayoutWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            primary,
            SizedBox(height: stackedGap),
            secondary,
          ],
        );
      }
      return Row(
        crossAxisAlignment: align,
        spacing: 28,
        children: [
          Expanded(flex: primaryFlex, child: primary),
          Expanded(flex: secondaryFlex, child: secondary),
        ],
      );
    },
  );
}

class _ResponsiveList extends StatelessWidget {
  const _ResponsiveList({
    required this.primary,
    required this.secondary,
    required this.padding,
    this.controller,
    this.primaryFlex = 5,
    this.secondaryFlex = 5,
    this.stackedGap = 12,
  });

  final List<Widget> primary, secondary;
  final EdgeInsets padding;
  final ScrollController? controller;
  final int primaryFlex, secondaryFlex;
  final double stackedGap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ListView(
      controller: controller,
      padding: padding,
      children: constraints.maxWidth - padding.horizontal < _splitLayoutWidth
          ? [...primary, SizedBox(height: stackedGap), ...secondary]
          : [
              _AdaptiveColumns(
                primaryFlex: primaryFlex,
                secondaryFlex: secondaryFlex,
                primary: _column(primary),
                secondary: _column(secondary),
              ),
            ],
    ),
  );

  Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );
}
