import 'dart:async';

import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

/// Значок операции по её идентификатору (для сторонних операций — общий).
IconData operationIcon(String operationId) => switch (operationId) {
  'speed' => Icons.speed,
  'cut' => Icons.content_cut,
  'duplicate' => Icons.copy_all,
  'reverb' => Icons.surround_sound,
  'distortion' => Icons.bolt,
  'equalizer' => Icons.equalizer,
  _ => Icons.tune,
};

/// Короткая запись времени для осей: `1:05` или `1:05.3`.
String formatShort(Duration duration, {bool tenths = false}) {
  final totalMs = duration.inMilliseconds;
  final minutes = totalMs ~/ 60000;
  final seconds = (totalMs ~/ 1000) % 60;
  final base = '$minutes:${seconds.toString().padLeft(2, '0')}';
  return tenths ? '$base.${(totalMs % 1000) ~/ 100}' : base;
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? Theme.of(context).colorScheme.error : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// Выполняет действие и показывает ошибку ядра понятным сообщением.
Future<T?> guard<T>(BuildContext context, FutureOr<T> Function() action) async {
  try {
    return await action();
  } on Object catch (e) {
    if (context.mounted) showMessage(context, describeError(e), error: true);
    return null;
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Да',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ),
  );
  return result ?? false;
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        ),
        ?trailing,
      ],
    ),
  );
}
