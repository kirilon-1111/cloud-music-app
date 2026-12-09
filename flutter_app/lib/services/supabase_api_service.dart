import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/track_model.dart';

class SupabaseApiService extends ChangeNotifier {
  static const String supabaseUrl = 'https://sfykecfaynskpjaxcood.supabase.co';
  static const String supabaseAnonKey = 'sb_publishable_9mjKtk7or1jU_iLiW7Nj-g_bibg33pB';
  static const String storageBucket = 'music';
  static const int maxTracksLimit = 150;
  static const String _backendUrlPrefKey = 'custom_backend_url';

  final SupabaseClient _supabase = Supabase.instance.client;

  List<TrackModel> _tracks = [];
  bool _isLoadingTracks = false;
  String _backendUrl = 'https://your-backend-service.onrender.com';

  List<TrackModel> get tracks => _tracks;
  bool get isLoadingTracks => _isLoadingTracks;
  String get backendUrl => _backendUrl;

  int get totalTracksCount => _tracks.length;

  int get uniqueArtistsCount {
    final normalized = _tracks
        .map((t) => t.artist.trim().toLowerCase())
        .where((a) => a.isNotEmpty)
        .toSet();
    return normalized.length;
  }

  Map<String, List<TrackModel>> get tracksGroupedByArtist {
    final Map<String, List<TrackModel>> grouped = {};
    for (final track in _tracks) {
      final artistName = track.artist.trim().isEmpty ? 'Неизвестный автор' : track.artist.trim();
      grouped.putIfAbsent(artistName, () => []).add(track);
    }
    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final k in sortedKeys) k: grouped[k]!};
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_backendUrlPrefKey);
    if (savedUrl != null && savedUrl.isNotEmpty) {
      _backendUrl = savedUrl;
    }
    await fetchTracks();
  }

  Future<void> updateBackendUrl(String newUrl) async {
    final cleaned = newUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleaned.isEmpty) return;
    _backendUrl = cleaned;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_backendUrlPrefKey, cleaned);
    notifyListeners();
  }

  Future<void> fetchTracks() async {
    _isLoadingTracks = true;
    notifyListeners();
    try {
      final response = await _supabase
          .from('tracks')
          .select()
          .order('created_at', ascending: false);

      _tracks = (response as List<dynamic>)
          .map((item) => TrackModel.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('Ошибка загрузки медиатеки: $e');
    } finally {
      _isLoadingTracks = false;
      notifyListeners();
    }
  }

  Future<void> deleteTrack(TrackModel track) async {
    if (track.storagePath.isNotEmpty) {
      await _supabase.storage.from(storageBucket).remove([track.storagePath]);
    }
    await _supabase.from('tracks').delete().eq('id', track.id);
    _tracks.removeWhere((t) => t.id == track.id);
    notifyListeners();
  }

  Future<List<SearchTrackResult>> searchNetworkTracks(String query) async {
    final uri = Uri.parse('$_backendUrl/search?q=${Uri.encodeComponent(query)}&limit=12');
    final response = await http.get(uri).timeout(const Duration(seconds: 25));

    if (response.statusCode != 200) {
      throw Exception('Ошибка сервера поиска: ${response.statusCode}');
    }

    final List<dynamic> data = jsonDecode(utf8.decode(response.bodyBytes));
    return data
        .map((item) => SearchTrackResult.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> addTrackToCloud(SearchTrackResult item) async {
    if (_tracks.length >= maxTracksLimit) {
      throw Exception('Достигнут лимит $maxTracksLimit треков в облаке!');
    }

    final uri = Uri.parse('$_backendUrl/add-track');
    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'video_id': item.videoId,
            'title': item.title,
            'artist': item.artist,
            'duration_sec': item.durationSec,
            'webpage_url': item.webpageUrl,
          }),
        )
        .timeout(const Duration(seconds: 90));

    if (response.statusCode != 200) {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      throw Exception(body['detail'] ?? 'Ошибка загрузки трека в облако');
    }

    await fetchTracks();
  }
}
