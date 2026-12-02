import 'package:material_ui/material_ui.dart';

/// App-bar title with the organisation logo (assets/branding/logo.png).
///
/// The bundled logo belongs to its owner (see NOTICE): replace the file with
/// your own logo when reusing the app.
class BrandedTitle extends StatelessWidget {
  const BrandedTitle(this.text, {super.key});

  static const logoAsset = 'assets/branding/logo.png';

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          logoAsset,
          height: 36,
          semanticLabel: 'Logo',
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        const SizedBox(width: 12),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}
