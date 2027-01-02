import 'package:flutter/material.dart';

import 'screens/root_shell.dart';
import 'screens/sign_in_screen.dart';
import 'services/app_preferences.dart';
import 'services/auth_scope.dart';
import 'services/auth_service.dart';
import 'services/dtr_service.dart';
import 'theme/app_colors.dart';
import 'theme/theme_scope.dart';
import 'theme/theme_service.dart';

import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import './stores/report_stores.dart';
import './services/meet_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint(details.toString());
  };

  try {
    await dotenv.load(fileName: '.env');
    debugPrint('[main] dotenv loaded OK');
  } catch (e) {
    debugPrint('[main] dotenv.load failed: $e — initializing empty fallback');
    try {
      dotenv.loadFromString(envString: '', isOptional: true);
    } catch (_) {}
  }

  final authService = AuthService();
  ReportsStore().auth = authService;
  DtrService().auth = authService;   // ← wire DtrService to auth
  MeetService().auth = authService;
  try {
    await authService.restoreSession();
  } catch (e) {
    debugPrint('[main] authService.restoreSession failed: $e');
  }

  final themeService = ThemeService();
  try {
    await themeService.load();
  } catch (e) {
    debugPrint('[main] themeService.load failed: $e');
  }

  final appPreferences = AppPreferencesService();
  try {
    await appPreferences.load();
  } catch (e) {
    debugPrint('[main] appPreferences.load failed: $e');
  }

  runApp(
    ArisApp(
      auth: authService,
      themeService: themeService,
      appPreferences: appPreferences,
    ),
  );
}

class ArisApp extends StatefulWidget {
  const ArisApp({
    super.key,
    required this.auth,
    required this.themeService,
    this.appPreferences,
  });

  final AuthService auth;
  final ThemeService themeService;
  final AppPreferencesService? appPreferences;

  @override
  State<ArisApp> createState() => _ArisAppState();
}

class _ArisAppState extends State<ArisApp> {
  ThemeService get _themeService => widget.themeService;
  AuthService get _authService => widget.auth;
  late final AppPreferencesService _appPreferences =
      widget.appPreferences ?? AppPreferencesService();

  @override
  Widget build(BuildContext context) {
    return AppPreferencesScope(
      preferences: _appPreferences,
      child: ThemeScope(
        themeService: _themeService,
        child: AuthScope(
          authService: _authService,
          child: AnimatedBuilder(
          animation: Listenable.merge([_themeService, _authService]),
          builder: (context, _) {
            final colors = _themeService.colors;
            final brightness = colors.mode == PaletteMode.dark
                ? Brightness.dark
                : Brightness.light;
            return MaterialApp(
              title: 'ARIS',
              debugShowCheckedModeBanner: false,
              theme: ThemeData(
                useMaterial3: true,
                scaffoldBackgroundColor: colors.bgPrimary,
                textTheme: GoogleFonts.dmSansTextTheme(
                  ThemeData(brightness: brightness).textTheme,
                ),
                colorScheme: ColorScheme.fromSeed(
                  seedColor: colors.accent,
                  brightness: brightness,
                ),
              ),
              home: _authService.status == AuthStatus.authenticated
                  ? const RootShell()
                  : const SignInScreen(),
            );
          },
        ),
      ),
    ),
    );
  }
}
