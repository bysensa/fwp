import 'package:flutter/widget_previews.dart';
import 'package:material_ui/material_ui.dart';

final class TicketModes extends MultiPreview {
  const TicketModes();

  @override
  List<Preview> get previews => [
    for (final mode in Brightness.values.reversed)
      Preview(
        group: 'Cards',
        name: mode == Brightness.light ? 'Boarding pass' : 'Night flight',
        brightness: mode,
        size: const Size(416, 280),
      ),
  ];
}

@TicketModes()
WidgetBuilder ticket() => (context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return ColoredBox(
    color: Color(dark ? 0xff161827 : 0xffe9eaff),
    child: Center(
      child: Container(
        width: 360,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Color(dark ? 0xff2b2c40 : 0xffffffff),
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [
            BoxShadow(
              color: Color(0x220c0b42),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xff4436ae), Color(0xff7160ed)],
                ),
              ),
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 18),
              child: DefaultTextStyle(
                style: const TextStyle(color: Colors.white, fontSize: 13),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.airplanemode_active_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'AERO',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                        const Spacer(),
                        const Text('Flight  AC 841'),
                        const _Bookmark(),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Row(
                        children: [
                          _airport('SFO00', 'San Francisco'),
                          const Expanded(
                            child: Divider(
                              indent: 14,
                              endIndent: 8,
                              color: Colors.white54,
                            ),
                          ),
                          const Icon(
                            Icons.flight_takeoff,
                            color: Colors.white,
                            size: 22,
                          ),
                          const Expanded(
                            child: Divider(
                              indent: 8,
                              endIndent: 14,
                              color: Colors.white54,
                            ),
                          ),
                          _airport('JFK', 'New York', end: true),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final (label, text) in [
                    ('Boarding', '08:45 AM'),
                    ('Gate', 'B12'),
                    ('Seat', '14A'),
                  ])
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            color: dark ? Colors.white60 : Colors.black54,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          text,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  const Icon(Icons.qr_code_2, size: 42),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
};

Widget _airport(String code, String city, {bool end = false}) => Column(
  crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
  children: [
    Text(
      code,
      style: const TextStyle(fontSize: 31, fontWeight: FontWeight.w700),
    ),
    Text(city, style: const TextStyle(color: Colors.white70)),
  ],
);

class _Bookmark extends StatefulWidget {
  const _Bookmark();
  @override
  State<_Bookmark> createState() => _BookmarkState();
}

class _BookmarkState extends State<_Bookmark> {
  bool saved = false;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: saved ? 'Remove bookmark' : 'Save flight',
    onPressed: () => setState(() => saved = !saved),
    icon: Icon(
      saved ? Icons.bookmark : Icons.bookmark_border,
      color: Colors.white,
      size: 20,
    ),
  );
}

Widget frame(Widget child) =>
    Padding(padding: const EdgeInsets.all(16), child: child);

@Preview(group: 'Buttons', name: 'Primary', wrapper: frame, size: Size(240, 96))
Widget primaryButton() =>
    FilledButton(onPressed: () {}, child: const Text('Continue'));

@Preview(group: 'Buttons', name: 'Disabled', size: Size(240, 96))
Widget disabledButton() =>
    const FilledButton(onPressed: null, child: Text('Continue'));

class Quantity extends StatefulWidget {
  @Preview(group: 'Inputs', name: 'Quantity', size: Size(260, 100))
  const Quantity({super.key});

  @Preview(group: 'Inputs', name: 'Large text', textScaleFactor: 1.5)
  static Widget large() => const Quantity();

  @override
  State<Quantity> createState() => _QuantityState();
}

class _QuantityState extends State<Quantity> {
  int value = 2;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.outlined(
        onPressed: value == 0 ? null : () => setState(() => value--),
        icon: const Icon(Icons.remove),
      ),
      SizedBox(width: 64, child: Text('$value', textAlign: TextAlign.center)),
      IconButton.filled(
        onPressed: () => setState(() => value++),
        icon: const Icon(Icons.add),
      ),
    ],
  );
}

@Preview(group: 'Inputs', name: 'Search', wrapper: frame, size: Size(340, 110))
Widget search() => const TextField(
  decoration: InputDecoration(
    hintText: 'Search destinations',
    prefixIcon: Icon(Icons.search),
    border: OutlineInputBorder(),
  ),
);

@Preview(group: 'Feedback', name: 'Confirmed', size: Size(200, 80))
@Preview(
  group: 'Feedback',
  name: 'Confirmed · Dark',
  brightness: Brightness.dark,
  size: Size(200, 80),
)
Widget confirmed() => const Chip(
  avatar: Icon(Icons.check_circle, color: Color(0xff12a585)),
  label: Text('Confirmed'),
);
