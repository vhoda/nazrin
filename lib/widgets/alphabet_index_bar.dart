import 'package:material_ui/material_ui.dart';

/// Vertical A–Z scrubber for long folder lists (Contacts-style).
class AlphabetIndexBar extends StatelessWidget {
  const AlphabetIndexBar({
    super.key,
    required this.letters,
    required this.onSelect,
  });

  final List<String> letters;
  final ValueChanged<String> onSelect;

  static const defaults = [
    '#',
    'A',
    'B',
    'C',
    'D',
    'E',
    'F',
    'G',
    'H',
    'I',
    'J',
    'K',
    'L',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'U',
    'V',
    'W',
    'X',
    'Y',
    'Z',
  ];

  static String letterFor(String name) {
    final t = name.trim();
    if (t.isEmpty) return '#';
    final ch = t[0].toUpperCase();
    if (ch.compareTo('A') >= 0 && ch.compareTo('Z') <= 0) return ch;
    return '#';
  }

  @override
  Widget build(BuildContext context) {
    if (letters.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: (d) => _pick(context, d.localPosition.dy),
      onVerticalDragUpdate: (d) => _pick(context, d.localPosition.dy),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final letter in letters)
              Expanded(
                child: Center(
                  child: Text(
                    letter,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary.withValues(alpha: 0.85),
                      height: 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _pick(BuildContext context, double dy) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || letters.isEmpty) return;
    final h = box.size.height;
    if (h <= 0) return;
    final i = (dy / h * letters.length).floor().clamp(0, letters.length - 1);
    onSelect(letters[i]);
  }
}
