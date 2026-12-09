import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import '../models/track_model.dart';

class CloudAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();

  List<TrackModel> _playlist = [];
  int _currentIndex = -1;

  final ValueNotifier<TrackModel?> currentTrackNotifier = ValueNotifier(null);
  final ValueNotifier<bool> isPlayingNotifier = ValueNotifier(false);
  final ValueNotifier<bool> isBufferingNotifier = ValueNotifier(false);

  AudioPlayer get rawPlayer => _player;

  CloudAudioHandler() {
    _init();
  }

  Future<void> _init() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // Синхронизация состояния плеера с системной шторкой уведомлений Android
    _player.playbackEventStream.listen(_broadcastState);

    _player.playingStream.listen((playing) {
      isPlayingNotifier.value = playing;
    });

    _player.processingStateStream.listen((state) {
      isBufferingNotifier.value =
          state == ProcessingState.loading || state == ProcessingState.buffering;

      // Автопереключение на следующую песню после окончания текущей
      if (state == ProcessingState.completed) {
        skipToNext();
      }
    });
  }

  void _broadcastState(PlaybackEvent event) {
    final playing = _player.playing;
    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
        MediaAction.playPause,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _currentIndex >= 0 ? _currentIndex : null,
    ));
  }

  Future<void> playPlaylist(List<TrackModel> tracks, int startIndex) async {
    if (tracks.isEmpty || startIndex < 0 || startIndex >= tracks.length) return;
    _playlist = List.from(tracks);
    await _playTrackAtIndex(startIndex);
  }

  Future<void> _playTrackAtIndex(int index) async {
    if (index < 0 || index >= _playlist.length) return;
    _currentIndex = index;
    final track = _playlist[index];
    currentTrackNotifier.value = track;

    // Обновляем метаданные для шторки уведомлений и экрана блокировки
    mediaItem.add(MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      duration: Duration(seconds: track.durationSec),
    ));

    try {
      // Чистый потоковый AudioSource.uri — ничего не сохраняет в память устройства
      await _player.setAudioSource(
        AudioSource.uri(Uri.parse(track.audioUrl)),
      );
      await _player.play();
    } catch (e) {
      debugPrint('Ошибка воспроизведения потока: $e');
    }
  }

  void removeTrackFromQueue(String trackId) {
    final removedIdx = _playlist.indexWhere((t) => t.id == trackId);
    if (removedIdx == -1) return;

    final wasCurrent = removedIdx == _currentIndex;
    _playlist.removeAt(removedIdx);

    if (_playlist.isEmpty) {
      _currentIndex = -1;
      currentTrackNotifier.value = null;
      _player.stop();
      return;
    }

    if (wasCurrent) {
      final nextIndex = removedIdx >= _playlist.length ? 0 : removedIdx;
      _playTrackAtIndex(nextIndex);
    } else if (removedIdx < _currentIndex) {
      _currentIndex--;
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_playlist.isEmpty) return;
    final nextIndex = (_currentIndex + 1) % _playlist.length;
    await _playTrackAtIndex(nextIndex);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_playlist.isEmpty) return;
    // Если прошло больше 3 секунд трека — начинаем его сначала, иначе предыдущий трек
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    final prevIndex = (_currentIndex - 1 + _playlist.length) % _playlist.length;
    await _playTrackAtIndex(prevIndex);
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }
}
