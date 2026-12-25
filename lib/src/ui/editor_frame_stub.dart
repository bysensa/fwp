import 'package:flutter/widgets.dart';

import '../editor_connection.dart';

class EditorFrame extends StatelessWidget {
  const EditorFrame({
    super.key,
    required EditorConnection connection,
    required Map<String, Object?> state,
  });
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
