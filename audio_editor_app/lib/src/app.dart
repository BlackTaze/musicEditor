import 'package:material_ui/material_ui.dart';

import 'editor_controller.dart';
import 'ui/editor_screen.dart';

/// Корневой виджет — `AudioEditorApp` из UML-диаграммы.
class AudioEditorApp extends StatelessWidget {
  const AudioEditorApp({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF5B4FC4), brightness: brightness),
      useMaterial3: true,
    );
    return MaterialApp(
      title: 'Аудиоредактор',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: EditorScreen(controller: controller),
    );
  }
}
