import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kSupabaseUrl = 'https://sfykecfaynskpjaxcood.supabase.co';
const String kSupabaseKey = 'sb_publishable_9mjKtk7or1jU_iLiW7Nj-g_bibg33pB';
const String kDefaultBackendUrl = 'https://cloud-music-app.onrender.com';
const int kMaxCacheBytes = 200 * 1024 * 1024; // 200 МБ потолок кэша

void main() {
  runApp(const CloudMusicApp());
}

class CloudMusicApp extends StatelessWidget {
  const CloudMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cloud Music',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0E1117),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF1ED760),
          secondary: Color(0xFF1ED760),
          surface: Color(0xFF161B22),
        ),
      ),
      home: const MainScreen(),
    );
  }
}

class PlayingEqualizer extends StatefulWidget {
  final bool isPlaying;
  final Color color;

  const PlayingEqualizer({
    super.key,
    required this.isPlaying,
    this.color = const Color(0xFF1ED760),
  });

  @override
  State<PlayingEqualizer> createState() => _PlayingEqualizerState();
}

class _PlayingEqualizerState extends State<PlayingEqualizer> {
  final Random _rng = Random();
  Timer? _timer;
  List<double> _bars = [0.35, 0.75, 1.0, 0.6, 0.4];

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant PlayingEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    if (widget.isPlaying) {
      _timer = Timer.periodic(const Duration(milliseconds: 170), (_) {
        if (!mounted) return;
        setState(() {
          _bars = List.generate(5, (_) => 0.25 + _rng.nextDouble() * 0.75);
        });
      });
    } else {
      setState(() {
        _bars = [0.25, 0.45, 0.65, 0.45, 0.25];
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 20,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: _bars.map((factor) {
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeInOut,
            width: 2.6,
            height: 20 * factor,
            decoration: BoxDecoration(
              color: widget.color,
              borderRadius: BorderRadius.circular(2),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class CloudTrack {
  final String id;
  final String title;
  final String artist;
  final int durationSec;
  final String storagePath;
  final String audioUrl;

  CloudTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationSec,
    required this.storagePath,
    required this.audioUrl,
  });

  factory CloudTrack.fromJson(Map<String, dynamic> json) {
    return CloudTrack(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Без названия').toString(),
      artist: (json['artist'] ?? 'Неизвестный исполнитель').toString(),
      durationSec: (json['duration_sec'] ?? 0) as int,
      storagePath: (json['storage_path'] ?? '').toString(),
      audioUrl: (json['audio_url'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'duration_sec': durationSec,
        'storage_path': storagePath,
        'audio_url': audioUrl,
      };
}

class SearchItem {
  final String videoId;
  final String title;
  final String artist;
  final int durationSec;
  final String webpageUrl;

  SearchItem({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.durationSec,
    required this.webpageUrl,
  });

  factory SearchItem.fromJson(Map<String, dynamic> json) {
    return SearchItem(
      videoId: (json['video_id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      artist: (json['artist'] ?? '').toString(),
      durationSec: (json['duration_sec'] ?? 0) as int,
      webpageUrl: (json['webpage_url'] ?? '').toString(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _tabIndex = 0;
  final AudioPlayer _player = AudioPlayer();

  List<CloudTrack> _tracks = [];
  final Set<String> _cachedTrackIds = {};
  final Set<String> _cachingInProgress = {};
  int _cacheSizeBytes = 0;

  bool _loadingTracks = false;
  int _currentTrackIndex = -1;
  SearchItem? _previewItem;
  String? _loadingPreviewId;

  bool _isPlaying = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final TextEditingController _searchController = TextEditingController();
  List<SearchItem> _searchResults = [];
  bool _searching = false;
  final Set<String> _addingIds = {};

  final TextEditingController _backendUrlController = TextEditingController();
  String _backendUrl = kDefaultBackendUrl;

  Map<String, String> get _sbHeaders => {
        'apikey': kSupabaseKey,
        'Authorization': 'Bearer $kSupabaseKey',
        'Content-Type': 'application/json',
      };

  @override
  void initState() {
    super.initState();
    _initApp();
    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing;
      });
      if (state.processingState == ProcessingState.completed) {
        if (_previewItem != null) {
          setState(() => _isPlaying = false);
        } else {
          _playNext();
        }
      }
    });
    _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _position = pos);
    });
    _player.durationStream.listen((dur) {
      if (!mounted) return;
      setState(() => _duration = dur ?? Duration.zero);
    });
  }

  Future<Directory> _cacheDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/cloud_audio_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _cacheFileFor(String trackId) async {
    final dir = await _cacheDir();
    return File('${dir.path}/$trackId.ogg');
  }

  Future<void> _enforceCacheLimit() async {
    final dir = await _cacheDir();
    final entities = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.ogg')).toList();

    int total = 0;
    final List<MapEntry<File, FileStat>> stats = [];
    for (final f in entities) {
      final st = await f.stat();
      total += st.size;
      stats.add(MapEntry(f, st));
    }

    if (total > kMaxCacheBytes) {
      stats.sort((a, b) => a.value.modified.compareTo(b.value.modified));
      for (final entry in stats) {
        if (total <= kMaxCacheBytes) break;
        total -= entry.value.size;
        try {
          await entry.key.delete();
        } catch (_) {}
      }
    }

    await _scanCacheState();
  }

  Future<void> _scanCacheState() async {
    final dir = await _cacheDir();
    final entities = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.ogg')).toList();

    int total = 0;
    final Set<String> ids = {};
    for (final f in entities) {
      final len = await f.length();
      if (len > 0) {
        total += len;
        final name = f.uri.pathSegments.last;
        ids.add(name.replaceAll('.ogg', ''));
      }
    }

    if (mounted) {
      setState(() {
        _cacheSizeBytes = total;
        _cachedTrackIds
          ..clear()
          ..addAll(ids);
      });
    }
  }

  Future<void> _clearAudioCache() async {
    final dir = await _cacheDir();
    if (await dir.exists()) {
      for (final entity in dir.listSync()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
    await _scanCacheState();
    _showSnack('Кэш приложения очищен (0 МБ)');
  }

  Future<void> _cacheTrackSilently(CloudTrack track) async {
    if (track.audioUrl.isEmpty || _cachingInProgress.contains(track.id)) return;
    final target = await _cacheFileFor(track.id);
    if (await target.exists() && await target.length() > 0) {
      return;
    }

    _cachingInProgress.add(track.id);
    try {
      final res = await http
          .get(
            Uri.parse(track.audioUrl),
            headers: const {'User-Agent': 'CloudMusicPlayer/1.0'},
          )
          .timeout(const Duration(seconds: 45));

      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final part = File('${target.path}.part');
        await part.writeAsBytes(res.bodyBytes, flush: true);
        if (await target.exists()) {
          await target.delete();
        }
        await part.rename(target.path);
        await _enforceCacheLimit();
      }
    } catch (_) {
    } finally {
      _cachingInProgress.remove(track.id);
    }
  }

  Future<void> _syncAllTracksToCache() async {
    for (final t in List<CloudTrack>.from(_tracks)) {
      if (!_cachedTrackIds.contains(t.id)) {
        await _cacheTrackSilently(t);
      }
    }
  }

  Future<void> _saveTrackListOnly(List<CloudTrack> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'cloud_track_list_json',
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _initApp() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString('backend_url');
    if (savedUrl != null && savedUrl.trim().isNotEmpty && !savedUrl.contains('[')) {
      _backendUrl = savedUrl.trim().replaceAll(RegExp(r'/$'), '');
    }
    _backendUrlController.text = _backendUrl;

    final savedList = prefs.getString('cloud_track_list_json');
    if (savedList != null && savedList.isNotEmpty) {
      try {
        final List decoded = jsonDecode(savedList);
        setState(() {
          _tracks = decoded.map((e) => CloudTrack.fromJson(e)).toList();
        });
      } catch (_) {}
    }

    await _scanCacheState();
    await _fetchTracks(silentOnError: _tracks.isNotEmpty);
  }

  @override
  void dispose() {
    _player.dispose();
    _searchController.dispose();
    _backendUrlController.dispose();
    super.dispose();
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white)),
        backgroundColor: isError ? const Color(0xFFE5534B) : const Color(0xFF1ED760),
        duration: Duration(seconds: isError ? 5 : 3),
      ),
    );
  }

  String _formatSec(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatDur(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool _isTrackInCloud(SearchItem item) {
    final targetTitle = item.title.trim().toLowerCase();
    final targetArtist = item.artist.trim().toLowerCase();
    return _tracks.any((t) =>
        t.title.trim().toLowerCase() == targetTitle &&
        t.artist.trim().toLowerCase() == targetArtist);
  }

  Future<void> _fetchTracks({bool silentOnError = false}) async {
    setState(() => _loadingTracks = true);
    try {
      final uri = Uri.parse('$kSupabaseUrl/rest/v1/tracks?select=*&order=created_at.desc');
      final res = await http.get(uri, headers: _sbHeaders).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body);
        final parsed = data.map((e) => CloudTrack.fromJson(e)).toList();
        await _saveTrackListOnly(parsed);
        setState(() {
          _tracks = parsed;
        });
        await _scanCacheState();
        unawaited(_syncAllTracksToCache());
      } else if (!silentOnError) {
        _showSnack('Ошибка загрузки медиатеки: ${res.statusCode}', isError: true);
      }
    } catch (e) {
      if (!silentOnError) {
        _showSnack('Офлайн-режим: загружен кэш медиатеки', isError: false);
      }
    } finally {
      if (mounted) setState(() => _loadingTracks = false);
    }
  }

  Future<void> _playIndex(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    setState(() {
      _previewItem = null;
      _currentTrackIndex = index;
    });
    try {
      final track = _tracks[index];
      final cachedFile = await _cacheFileFor(track.id);

      if (await cachedFile.exists() && await cachedFile.length() > 0) {
        await cachedFile.setLastModified(DateTime.now());
        await _player.setFilePath(cachedFile.path);
      } else {
        await _player.setAudioSource(
          AudioSource.uri(
            Uri.parse(track.audioUrl),
            headers: const {'User-Agent': 'CloudMusicPlayer/1.0'},
          ),
        );
        unawaited(_cacheTrackSilently(track));
      }
      await _player.play();
    } catch (e) {
      _showSnack('Трек ещё не закэширован — включите интернет один раз', isError: true);
    }
  }

  Future<void> _previewSearchItem(SearchItem item) async {
    if (_previewItem?.videoId == item.videoId) {
      if (_isPlaying) {
        await _player.pause();
      } else {
        await _player.play();
      }
      return;
    }

    setState(() {
      _loadingPreviewId = item.videoId;
      _currentTrackIndex = -1;
      _previewItem = item;
    });

    try {
      final previewUrl =
          '$_backendUrl/preview?webpage_url=${Uri.encodeQueryComponent(item.webpageUrl)}';
      await _player.setUrl(previewUrl);
      await _player.play();
    } catch (e) {
      _showSnack('Не удалось включить предпросмотр: $e', isError: true);
      if (mounted) {
        setState(() => _previewItem = null);
      }
    } finally {
      if (mounted) {
        setState(() => _loadingPreviewId = null);
      }
    }
  }

  Future<void> _togglePlay() async {
    if (_previewItem != null) {
      if (_isPlaying) {
        await _player.pause();
      } else {
        await _player.play();
      }
      return;
    }
    if (_tracks.isEmpty) return;
    if (_currentTrackIndex == -1) {
      await _playIndex(0);
      return;
    }
    if (_isPlaying) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  Future<void> _playNext() async {
    if (_previewItem != null || _tracks.isEmpty) return;
    final next = (_currentTrackIndex + 1) % _tracks.length;
    await _playIndex(next);
  }

  Future<void> _playPrev() async {
    if (_previewItem != null || _tracks.isEmpty) return;
    final prev = (_currentTrackIndex - 1 + _tracks.length) % _tracks.length;
    await _playIndex(prev);
  }

  Future<void> _deleteTrack(CloudTrack track) async {
    try {
      final cachedFile = await _cacheFileFor(track.id);
      if (await cachedFile.exists()) {
        await cachedFile.delete();
      }
      await _scanCacheState();

      if (track.storagePath.isNotEmpty) {
        await http.delete(
          Uri.parse('$kSupabaseUrl/storage/v1/object/music/${track.storagePath}'),
          headers: _sbHeaders,
        );
      }
      final res = await http.delete(
        Uri.parse('$kSupabaseUrl/rest/v1/tracks?id=eq.${track.id}'),
        headers: _sbHeaders,
      );
      if (res.statusCode == 200 || res.statusCode == 204) {
        if (_currentTrackIndex >= 0 &&
            _currentTrackIndex < _tracks.length &&
            _tracks[_currentTrackIndex].id == track.id) {
          await _player.stop();
          _currentTrackIndex = -1;
        }
        await _fetchTracks();
        _showSnack('Удалено из облака и кэша: ${track.title}');
      }
    } catch (e) {
      _showSnack('Ошибка удаления: $e', isError: true);
    }
  }

  Future<void> _searchCloud() async {
    final q = _searchController.text.trim();
    if (q.length < 2) return;
    FocusScope.of(context).unfocus();
    setState(() => _searching = true);
    try {
      final uri = Uri.parse('$_backendUrl/search?q=${Uri.encodeQueryComponent(q)}');
      final res = await http.get(uri).timeout(const Duration(seconds: 45));
      if (res.statusCode == 200) {
        final List data = jsonDecode(res.body);
        setState(() {
          _searchResults = data.map((e) => SearchItem.fromJson(e)).toList();
        });
      } else {
        final err = jsonDecode(res.body);
        _showSnack(err['detail']?.toString() ?? 'Ошибка поиска', isError: true);
      }
    } catch (e) {
      _showSnack('$e', isError: true);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _addTrack(SearchItem item) async {
    if (_addingIds.contains(item.videoId)) return;
    setState(() => _addingIds.add(item.videoId));
    try {
      final uri = Uri.parse('$_backendUrl/add-track');
      final res = await http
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

      if (res.statusCode == 200) {
        await _fetchTracks(silentOnError: true);
        _showSnack('Добавлено в облако и закэшировано: ${item.title}');
      } else {
        String detail = res.body;
        try {
          final parsed = jsonDecode(res.body);
          detail = parsed['detail']?.toString() ?? res.body;
        } catch (_) {}
        _showSnack(detail, isError: true);
      }
    } catch (e) {
      _showSnack('$e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _addingIds.remove(item.videoId));
      }
    }
  }

  Widget _buildTracksTab() {
    return RefreshIndicator(
      onRefresh: () => _fetchTracks(),
      color: const Color(0xFF1ED760),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Моя медиатека',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_tracks.length} из 150 треков • ${_cachedTrackIds.length} в кэше',
                    style: const TextStyle(color: Color(0xFF1ED760), fontSize: 13),
                  ),
                ],
              ),
              if (_tracks.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: () => _playIndex(0),
                  icon: const Icon(Icons.play_arrow, color: Colors.black),
                  label: const Text(
                    'Слушать всё',
                    style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1ED760),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (_loadingTracks && _tracks.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(color: Color(0xFF1ED760)),
              ),
            )
          else if (_tracks.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 100),
              child: Column(
                children: [
                  Icon(Icons.cloud_outlined, size: 64, color: Colors.white38),
                  SizedBox(height: 16),
                  Text(
                    'Медиатека пока пуста',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Перейдите во вкладку «Поиск», чтобы добавить треки в облако',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                ],
              ),
            )
          else
            ...List.generate(_tracks.length, (i) {
              final t = _tracks[i];
              final isCurrent = _previewItem == null && i == _currentTrackIndex;
              final isCached = _cachedTrackIds.contains(t.id);

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: isCurrent ? const Color(0xFF1B2B22) : const Color(0xFF161B22),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCurrent ? const Color(0xFF1ED760) : Colors.transparent,
                  ),
                ),
                child: ListTile(
                  onTap: () => _playIndex(i),
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFF21262D),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Center(
                      child: isCurrent
                          ? PlayingEqualizer(isPlaying: _isPlaying)
                          : const Icon(Icons.music_note, color: Colors.white70),
                    ),
                  ),
                  title: Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? const Color(0xFF1ED760) : Colors.white,
                    ),
                  ),
                  subtitle: Row(
                    children: [
                      if (isCached) ...[
                        const Icon(Icons.check_circle, size: 13, color: Color(0xFF1ED760)),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          '${t.artist}  •  ${_formatSec(t.durationSec)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.white54),
                    onPressed: () => _deleteTrack(t),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildSearchTab() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Поиск в облако',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onSubmitted: (_) => _searchCloud(),
                  decoration: InputDecoration(
                    hintText: 'Название трека или автор...',
                    prefixIcon: const Icon(Icons.search, color: Colors.white54),
                    filled: true,
                    fillColor: const Color(0xFF161B22),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _searching ? null : _searchCloud,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1ED760),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Найти', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _searching
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF1ED760)))
                : _searchResults.isEmpty
                    ? const Center(
                        child: Text(
                          'Найдите песню, послушайте её предпросмотр\nи сохраните в облако в формате Opus 64 кбит/с',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 120),
                        itemCount: _searchResults.length,
                        itemBuilder: (context, i) {
                          final item = _searchResults[i];
                          final isAdding = _addingIds.contains(item.videoId);
                          final inCloud = _isTrackInCloud(item);
                          final isPreviewing = _previewItem?.videoId == item.videoId;
                          final isLoadingPreview = _loadingPreviewId == item.videoId;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: isPreviewing ? const Color(0xFF1B2B22) : const Color(0xFF161B22),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isPreviewing ? const Color(0xFF1ED760) : Colors.transparent,
                              ),
                            ),
                            child: Row(
                              children: [
                                InkWell(
                                  onTap: isLoadingPreview ? null : () => _previewSearchItem(item),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF21262D),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Center(
                                      child: isLoadingPreview
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Color(0xFF1ED760),
                                              ),
                                            )
                                          : isPreviewing
                                              ? PlayingEqualizer(isPlaying: _isPlaying)
                                              : const Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: Color(0xFF1ED760),
                                                  size: 26,
                                                ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 15,
                                          color: isPreviewing ? const Color(0xFF1ED760) : Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${item.artist}  •  ${_formatSec(item.durationSec)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (inCloud)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1B2B22),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: const Row(
                                      children: [
                                        Icon(Icons.check, size: 15, color: Color(0xFF1ED760)),
                                        SizedBox(width: 4),
                                        Text(
                                          'В облаке',
                                          style: TextStyle(
                                            color: Color(0xFF1ED760),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  ElevatedButton(
                                    onPressed: isAdding ? null : () => _addTrack(item),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF21262D),
                                      foregroundColor: const Color(0xFF1ED760),
                                      padding: const EdgeInsets.symmetric(horizontal: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                    ),
                                    child: isAdding
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Color(0xFF1ED760),
                                            ),
                                          )
                                        : const Text('Добавить'),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildArtistsTab() {
    final Map<String, List<CloudTrack>> grouped = {};
    for (final t in _tracks) {
      grouped.putIfAbsent(t.artist, () => []).add(t);
    }
    final artists = grouped.keys.toList()..sort();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
      children: [
        const Text(
          'Авторы',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        if (artists.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 100),
            child: Center(
              child: Text('Нет сохранённых исполнителей', style: TextStyle(color: Colors.white54)),
            ),
          )
        else
          ...artists.map((artist) {
            final list = grouped[artist]!;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF161B22),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ExpansionTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFF21262D),
                  child: Text(
                    artist.isNotEmpty ? artist[0].toUpperCase() : '?',
                    style: const TextStyle(color: Color(0xFF1ED760), fontWeight: FontWeight.bold),
                  ),
                ),
                title: Text(artist, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('Треков: ${list.length}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                children: list.map((t) {
                  final idx = _tracks.indexOf(t);
                  final isCurrent = _previewItem == null && idx == _currentTrackIndex;
                  return ListTile(
                    onTap: () => _playIndex(idx),
                    leading: isCurrent
                        ? PlayingEqualizer(isPlaying: _isPlaying)
                        : const Icon(Icons.play_circle_outline, color: Color(0xFF1ED760)),
                    title: Text(
                      t.title,
                      style: TextStyle(color: isCurrent ? const Color(0xFF1ED760) : Colors.white),
                    ),
                    trailing: Text(_formatSec(t.durationSec), style: const TextStyle(color: Colors.white54)),
                  );
                }).toList(),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildProfileTab() {
    final totalSec = _tracks.fold<int>(0, (sum, t) => sum + t.durationSec);
    final totalMin = (totalSec / 60).round();
    final cacheMb = (_cacheSizeBytes / (1024 * 1024)).toStringAsFixed(1);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
      children: [
        const Text(
          'Профиль',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Облачная медиатека', style: TextStyle(color: Colors.white54)),
              const SizedBox(height: 8),
              Text(
                '${_tracks.length} / 150 песен',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1ED760),
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: (_tracks.length / 150).clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: const Color(0xFF21262D),
                  color: const Color(0xFF1ED760),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Длительность: ~$totalMin мин  •  Системный кэш: $cacheMb / 200 МБ',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _cacheSizeBytes > 0 ? _clearAudioCache : null,
                  icon: const Icon(Icons.cleaning_services_outlined, color: Color(0xFF1ED760)),
                  label: Text(
                    'Очистить кэш ($cacheMb МБ)',
                    style: const TextStyle(color: Color(0xFF1ED760), fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFF1ED760)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Адрес Python-сервера (FastAPI)',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _backendUrlController,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF0E1117),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    final raw = _backendUrlController.text.trim();
                    final clean = raw.replaceAll(RegExp(r'/$'), '');
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setString('backend_url', clean);
                    setState(() => _backendUrl = clean);
                    _showSnack('URL сервера сохранён');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1ED760),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Сохранить URL сервера', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMiniPlayer() {
    final isPreview = _previewItem != null;
    if (!isPreview && (_currentTrackIndex < 0 || _currentTrackIndex >= _tracks.length)) {
      return const SizedBox.shrink();
    }

    final title = isPreview ? _previewItem!.title : _tracks[_currentTrackIndex].title;
    final artist = isPreview
        ? 'Предпросмотр • ${_previewItem!.artist}'
        : _tracks[_currentTrackIndex].artist;

    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final curMs = _position.inMilliseconds.clamp(0, _duration.inMilliseconds).toDouble();

    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1C232D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isPreview ? const Color(0xFF1ED760).withOpacity(0.5) : Colors.white12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    Text(
                      '$artist  •  ${_formatDur(_position)} / ${_formatDur(_duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (!isPreview)
                IconButton(
                  icon: const Icon(Icons.skip_previous_rounded),
                  onPressed: _playPrev,
                ),
              IconButton(
                icon: Icon(
                  _isPlaying ? Icons.pause_circle_filled : Icons.play_circle_filled,
                  size: 36,
                  color: const Color(0xFF1ED760),
                ),
                onPressed: _togglePlay,
              ),
              if (!isPreview)
                IconButton(
                  icon: const Icon(Icons.skip_next_rounded),
                  onPressed: _playNext,
                ),
            ],
          ),
          SizedBox(
            height: 16,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: curMs,
                max: maxMs,
                activeColor: const Color(0xFF1ED760),
                inactiveColor: Colors.white24,
                onChanged: (v) => _player.seek(Duration(milliseconds: v.toInt())),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildTracksTab(),
      _buildSearchTab(),
      _buildArtistsTab(),
      _buildProfileTab(),
    ];

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            pages[_tabIndex],
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildMiniPlayer(),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0E1117),
        indicatorColor: const Color(0xFF1B2B22),
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music, color: Color(0xFF1ED760)),
            label: 'Песни',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_outlined),
            selectedIcon: Icon(Icons.search, color: Color(0xFF1ED760)),
            label: 'Поиск',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people, color: Color(0xFF1ED760)),
            label: 'Авторы',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: Color(0xFF1ED760)),
            label: 'Профиль',
          ),
        ],
      ),
    );
  }
}
