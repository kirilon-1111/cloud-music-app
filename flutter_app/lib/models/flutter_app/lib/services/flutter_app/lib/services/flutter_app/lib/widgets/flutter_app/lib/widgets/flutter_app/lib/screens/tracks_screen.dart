import 'package:flutter/material.dart';
import '../models/track_model.dart';
import '../services/audio_player_service.dart';
import '../services/supabase_api_service.dart';

class TracksScreen extends StatelessWidget {
  final SupabaseApiService apiService;
  final CloudAudioHandler audioHandler;

  const TracksScreen({
    super.key,
    required this.apiService,
    required this.audioHandler,
  });

  Future<void> _confirmDelete(BuildContext context, TrackModel track) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161822),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Удалить трек из облака?', style: TextStyle(color: Colors.white)),
        content: Text(
          '«${track.title}» — ${track.artist}\nФайл будет безвозвратно удалён из Supabase Storage.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.75)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF4D6D),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        audioHandler.removeTrackFromQueue(track.id);
        await apiService.deleteTrack(track);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Удалено: ${track.title}'),
              backgroundColor: const Color(0xFF1A1D29),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Ошибка удаления: $e'), backgroundColor: Colors.redAccent),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: apiService,
      builder: (context, _) {
        final tracks = apiService.tracks;

        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Заголовок экрана
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Моя медиатека',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${tracks.length} из ${SupabaseApiService.maxTracksLimit} треков в облаке',
                          style: const TextStyle(
                            color: Color(0xFF1ED760),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (tracks.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () => audioHandler.playPlaylist(tracks, 0),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1ED760),
                          foregroundColor: const Color(0xFF0A0A0F),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Слушать всё', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
              ),

              Expanded(
                child: RefreshIndicator(
                  color: const Color(0xFF1ED760),
                  backgroundColor: const Color(0xFF161822),
                  onRefresh: apiService.fetchTracks,
                  child: apiService.isLoadingTracks && tracks.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(color: Color(0xFF1ED760)),
                        )
                      : tracks.isEmpty
                          ? ListView(
                              children: [
                                SizedBox(height: MediaQuery.of(context).size.height * 0.22),
                                Icon(Icons.cloud_queue_rounded,
                                    size: 72, color: Colors.white.withValues(alpha: 0.2)),
                                const SizedBox(height: 16),
                                const Center(
                                  child: Text(
                                    'Медиатека пока пуста',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Center(
                                  child: Text(
                                    'Перейдите во вкладку «Поиск», чтобы добавить треки',
                                    style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
                                  ),
                                ),
                              ],
                            )
                          : ValueListenableBuilder<TrackModel?>(
                              valueListenable: audioHandler.currentTrackNotifier,
                              builder: (context, currentTrack, _) {
                                return ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                                  itemCount: tracks.length,
                                  itemBuilder: (context, index) {
                                    final track = tracks[index];
                                    final isPlayingThis = currentTrack?.id == track.id;

                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 10),
                                      decoration: BoxDecoration(
                                        color: isPlayingThis
                                            ? const Color(0xFF1ED760).withValues(alpha: 0.14)
                                            : const Color(0xFF13151F),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: isPlayingThis
                                              ? const Color(0xFF1ED760).withValues(alpha: 0.5)
                                              : Colors.white.withValues(alpha: 0.05),
                                        ),
                                      ),
                                      child: ListTile(
                                        contentPadding:
                                            const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                                        onTap: () => audioHandler.playPlaylist(tracks, index),
                                        leading: Container(
                                          width: 46,
                                          height: 46,
                                          decoration: BoxDecoration(
                                            color: isPlayingThis
                                                ? const Color(0xFF1ED760)
                                                : const Color(0xFF1D2030),
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: Icon(
                                            isPlayingThis
                                                ? Icons.equalizer_rounded
                                                : Icons.music_note_rounded,
                                            color: isPlayingThis
                                                ? const Color(0xFF0A0A0F)
                                                : Colors.white70,
                                          ),
                                        ),
                                        title: Text(
                                          track.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isPlayingThis
                                                ? const Color(0xFF1ED760)
                                                : Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15,
                                          ),
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text(
                                            '${track.artist}  •  ${track.formattedDuration}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: Colors.white.withValues(alpha: 0.6),
                                              fontSize: 13,
                                            ),
                                          ),
                                        ),
                                        trailing: IconButton(
                                          onPressed: () => _confirmDelete(context, track),
                                          icon: Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.white.withValues(alpha: 0.45),
                                          ),
                                          tooltip: 'Удалить из облака',
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
