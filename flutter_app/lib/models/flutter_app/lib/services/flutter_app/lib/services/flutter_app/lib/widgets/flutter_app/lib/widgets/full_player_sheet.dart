import 'package:flutter/material.dart';
import '../models/track_model.dart';
import '../services/audio_player_service.dart';

class FullPlayerSheet extends StatelessWidget {
  final CloudAudioHandler audioHandler;

  const FullPlayerSheet({super.key, required this.audioHandler});

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF16222A), Color(0xFF0A0A0F)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      child: ValueListenableBuilder<TrackModel?>(
        valueListenable: audioHandler.currentTrackNotifier,
        builder: (context, track, _) {
          if (track == null) {
            return const Center(
              child: Text('Трек не выбран', style: TextStyle(color: Colors.white70)),
            );
          }

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
            child: Column(
              children: [
                // Полоска свайпа вниз
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32, color: Colors.white),
                    ),
                    const Text(
                      'ОБЛАЧНЫЙ ПОТОК • OPUS 64 KBPS',
                      style: TextStyle(
                        color: Color(0xFF1ED760),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.4,
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),

                const Spacer(),

                // Визуальная обложка плеера
                Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1ED760), Color(0xFF00BFA5), Color(0xFF0D2818)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1ED760).withValues(alpha: 0.28),
                        blurRadius: 40,
                        spreadRadius: 4,
                        offset: const Offset(0, 14),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.music_note_rounded,
                      size: 100,
                      color: Color(0xFF0A0A0F),
                    ),
                  ),
                ),

                const Spacer(),

                // 1. Название песни и Автор песни
                Text(
                  track.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  track.artist,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),

                const SizedBox(height: 32),

                // 2. Таймер прогресса + интерактивный ползунок перемотки
                StreamBuilder<Duration>(
                  stream: audioHandler.rawPlayer.positionStream,
                  builder: (context, snapshot) {
                    final position = snapshot.data ?? Duration.zero;
                    final totalDuration = audioHandler.rawPlayer.duration ??
                        Duration(seconds: track.durationSec > 0 ? track.durationSec : 1);

                    final maxMs = totalDuration.inMilliseconds > 0
                        ? totalDuration.inMilliseconds.toDouble()
                        : 1.0;
                    final currentMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);

                    return Column(
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                            activeTrackColor: const Color(0xFF1ED760),
                            inactiveTrackColor: Colors.white.withValues(alpha: 0.15),
                            thumbColor: Colors.white,
                          ),
                          child: Slider(
                            value: currentMs,
                            min: 0.0,
                            max: maxMs,
                            onChanged: (value) {
                              audioHandler.seek(Duration(milliseconds: value.toInt()));
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _formatDuration(position),
                                style: const TextStyle(
                                  color: Color(0xFF1ED760),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                _formatDuration(totalDuration),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.55),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),

                const SizedBox(height: 28),

                // 3. Ровно 3 основные кнопки управления в ряд: Назад | Пуск/Пауза | Вперёд
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Кнопка «Назад»
                    IconButton(
                      onPressed: audioHandler.skipToPrevious,
                      icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                      iconSize: 44,
                    ),

                    // Комбинированная кнопка «Пуск / Пауза»
                    ValueListenableBuilder<bool>(
                      valueListenable: audioHandler.isBufferingNotifier,
                      builder: (context, isBuffering, _) {
                        return ValueListenableBuilder<bool>(
                          valueListenable: audioHandler.isPlayingNotifier,
                          builder: (context, isPlaying, _) {
                            return GestureDetector(
                              onTap: isPlaying ? audioHandler.pause : audioHandler.play,
                              child: Container(
                                width: 76,
                                height: 76,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1ED760),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF1ED760).withValues(alpha: 0.4),
                                      blurRadius: 24,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: isBuffering
                                    ? const Padding(
                                        padding: EdgeInsets.all(22),
                                        child: CircularProgressIndicator(
                                          color: Color(0xFF0A0A0F),
                                          strokeWidth: 3,
                                        ),
                                      )
                                    : Icon(
                                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                        color: const Color(0xFF0A0A0F),
                                        size: 46,
                                      ),
                              ),
                            );
                          },
                        );
                      },
                    ),

                    // Кнопка «Вперёд»
                    IconButton(
                      onPressed: audioHandler.skipToNext,
                      icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                      iconSize: 44,
                    ),
                  ],
                ),

                const Spacer(),
              ],
            ),
          );
        },
      ),
    );
  }
}
