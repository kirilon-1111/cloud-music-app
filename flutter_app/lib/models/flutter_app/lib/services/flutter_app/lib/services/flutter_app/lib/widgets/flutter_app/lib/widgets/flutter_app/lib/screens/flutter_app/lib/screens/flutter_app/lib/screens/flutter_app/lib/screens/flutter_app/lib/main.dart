import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'screens/artists_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/search_screen.dart';
import 'screens/tracks_screen.dart';
import 'services/audio_player_service.dart';
import 'services/supabase_api_service.dart';
import 'widgets/mini_player.dart';

late CloudAudioHandler globalAudioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: SupabaseApiService.supabaseUrl,
    anonKey: SupabaseApiService.supabaseAnonKey,
  );

  globalAudioHandler = await AudioService.init(
    builder: () => CloudAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.cloudmusic.player.channel.audio',
      androidNotificationChannelName: 'Облачный плеер',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );

  final apiService = SupabaseApiService();
  await apiService.init();

  runApp(CloudMusicApp(apiService: apiService));
}

class CloudMusicApp extends StatelessWidget {
  final SupabaseApiService apiService;

  const CloudMusicApp({super.key, required this.apiService});

  @override
  Widget build(BuildContext context) {
    final baseDark = ThemeData.dark(useMaterial3: true);

    return MaterialApp(
      title: 'Cloud Music',
      debugShowCheckedModeBanner: false,
      theme: baseDark.copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A0F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1ED760),
          secondary: Color(0xFF00BFA5),
          surface: Color(0xFF13151F),
        ),
        textTheme: GoogleFonts.interTextTheme(baseDark.textTheme),
      ),
      home: MainNavigationShell(apiService: apiService),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  final SupabaseApiService apiService;

  const MainNavigationShell({super.key, required this.apiService});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final screens = [
      TracksScreen(apiService: widget.apiService, audioHandler: globalAudioHandler),
      SearchScreen(apiService: widget.apiService),
      ArtistsScreen(apiService: widget.apiService, audioHandler: globalAudioHandler),
      ProfileScreen(apiService: widget.apiService),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: screens,
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Закреплённый мини-плеер прямо над нижней панелью навигации
          MiniPlayer(audioHandler: globalAudioHandler),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF0E1017),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
              ),
            ),
            child: NavigationBar(
              height: 68,
              backgroundColor: Colors.transparent,
              indicatorColor: const Color(0xFF1ED760).withValues(alpha: 0.18),
              selectedIndex: _currentIndex,
              onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.library_music_outlined, color: Colors.white60),
                  selectedIcon: Icon(Icons.library_music_rounded, color: Color(0xFF1ED760)),
                  label: 'Песни',
                ),
                NavigationDestination(
                  icon: Icon(Icons.search_rounded, color: Colors.white60),
                  selectedIcon: Icon(Icons.search_rounded, color: Color(0xFF1ED760)),
                  label: 'Поиск',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded, color: Colors.white60),
                  selectedIcon: Icon(Icons.people_rounded, color: Color(0xFF1ED760)),
                  label: 'Авторы',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline_rounded, color: Colors.white60),
                  selectedIcon: Icon(Icons.person_rounded, color: Color(0xFF1ED760)),
                  label: 'Профиль',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
