import 'package:material_ui/material_ui.dart';

import 'features/home/home_screen.dart';
import 'l10n/app_localizations.dart';

const _accentColor = Color(0xFF00696E);

class WhereIsThatApp extends StatelessWidget {
  const WhereIsThatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      theme: ThemeData(colorSchemeSeed: _accentColor),
      darkTheme: ThemeData(
        colorSchemeSeed: _accentColor,
        brightness: Brightness.dark,
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      home: const HomeScreen(),
    );
  }
}
