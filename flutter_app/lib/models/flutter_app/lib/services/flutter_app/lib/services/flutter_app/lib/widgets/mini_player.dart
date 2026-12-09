import 'package:flutter/material.dart';
import '../models/track_model.dart';
import '../services/audio_player_service.dart';
import 'full_player_sheet.dart';

class MiniPlayer extends StatelessWidget {
  final CloudAudioHandler audioHandler;

  const MiniPlayer({super.key, required this.audioHandler});

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TrackModel?>(
      valueListenable: audioHandler.currentTrackNotifier,
      builder: (context, track, _) {
        if (track == null) return const SizedBox.shrink();

        return GestureDetector(
          onTap: () {
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => FullPlayerSheet(audioHandler: audioHandler),
            );
          },
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1A1D29), Color(0xFF13151F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFF1ED760).withValues(alpha: 0.35),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
                  child: Row(
                    children: [
                      // Иконка пластинки с неоновым свечением
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF1ED760), Color(0xFF00BFA5)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.graphic_eq_rounded,
                          color: Color(0xFF0A0A0F),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),

                      // Название, автор и таймер прогресса
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.65),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StreamBuilder<Duration>(
                                  stream: audioHandler.rawPlayer.positionStream,
                                  builder: (context, snapshot) {
                                    final pos = snapshot.data ?? Duration.zero;
                                    return Text(
                                      '• ${_formatDuration(pos)} / ${track.formattedDuration}',
                                      style: const TextStyle(
                                        color: Color(0xFF1ED760),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // 3 основные кнопки управления в ряд: Назад | Пуск/Пауза | Вперёд
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            onPressed: audioHandler.skipToPrevious,
                            icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                            iconSize: 26,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: audioHandler.isPlayingNotifier,
                            builder: (context, isPlaying, _) {
                              return Container(
                                width: 40,
                                height: 40,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF1ED760),
                                  shape: BoxShape.circle,
                                ),
                                child: IconButton(
                                  onPressed: isPlaying ? audioHandler.pause : audioHandler.play,
                                  icon: Icon(
                                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    color: const Color(0xFF0A0A0F),
                                  ),
                                  iconSize: 26,
                                  padding: EdgeInsets.zero,
                                ),
                              );
                            },
                          ),
                          IconButton(
                            onPressed: audioHandler.skipToNext,
                            icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                            iconSize: 26,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Тонкая полоска прогресса внизу мини-плеера
                StreamBuilder<Duration>(
                  stream: audioHandler.rawPlayer.positionStream,
                  builder: (context, snapshot) {
                    final pos = snapshot.data ?? Duration.zero;
                    final total = audioHandler.rawPlayer.duration ??
                        Duration(seconds: track.durationSec > 0 ? track.durationSec : 1);
                    final progress = (pos.inMilliseconds /
                            (total.inMilliseconds > 0 ? total.inMilliseconds : 1))
                        .clamp(0.0, 1.0);

                    return ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF1ED760)),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
