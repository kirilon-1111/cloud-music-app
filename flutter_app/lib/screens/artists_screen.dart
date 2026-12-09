import 'package:flutter/material.dart';
import '../models/track_model.dart';
import '../services/audio_player_service.dart';
import '../services/supabase_api_service.dart';

class ArtistsScreen extends StatelessWidget {
  final SupabaseApiService apiService;
  final CloudAudioHandler audioHandler;

  const ArtistsScreen({
    super.key,
    required this.apiService,
    required this.audioHandler,
  });

  void _openArtistDetails(BuildContext context, String artistName, List<TrackModel> artistTracks) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF12141E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.5,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              artistName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${artistTracks.length} треков',
                              style: const TextStyle(
                                color: Color(0xFF1ED760),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          audioHandler.playPlaylist(artistTracks, 0);
                          Navigator.pop(ctx);
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1ED760),
                          foregroundColor: const Color(0xFF0A0A0F),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Играть все', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView.builder(
                      controller: scrollController,
                      itemCount: artistTracks.length,
                      itemBuilder: (context, index) {
                        final track = artistTracks[index];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFF191C2B),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ListTile(
                            onTap: () {
                              audioHandler.playPlaylist(artistTracks, index);
                              Navigator.pop(ctx);
                            },
                            leading: const CircleAvatar(
                              backgroundColor: Color(0xFF24283B),
                              child: Icon(Icons.music_note_rounded, color: Color(0xFF1ED760)),
                            ),
                            title: Text(
                              track.title,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              track.formattedDuration,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.55)),
                            ),
                            trailing: const Icon(Icons.play_circle_fill_rounded,
                                color: Color(0xFF1ED760), size: 30),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: apiService,
      builder: (context, _) {
        final grouped = apiService.tracksGroupedByArtist;
        final artistNames = grouped.keys.toList();

        return SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Авторы',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Исполнителей в коллекции: ${artistNames.length}',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: artistNames.isEmpty
                    ? Center(
                        child: Text(
                          'Нет добавленных авторов',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.5)),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                        itemCount: artistNames.length,
                        itemBuilder: (context, index) {
                          final artist = artistNames[index];
                          final tracks = grouped[artist]!;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFF13151F),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                            ),
                            child: ListTile(
                              contentPadding:
                                  const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                              onTap: () => _openArtistDetails(context, artist, tracks),
                              leading: CircleAvatar(
                                radius: 24,
                                backgroundColor: const Color(0xFF1ED760).withValues(alpha: 0.16),
                                child: Text(
                                  artist.isNotEmpty ? artist[0].toUpperCase() : '?',
                                  style: const TextStyle(
                                    color: Color(0xFF1ED760),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 18,
                                  ),
                                ),
                              ),
                              title: Text(
                                artist,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              subtitle: Text(
                                'Песен в медиатеке: ${tracks.length}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 13,
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white54),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
