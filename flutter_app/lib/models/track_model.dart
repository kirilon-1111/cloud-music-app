class TrackModel {
  final String id;
  final String title;
  final String artist;
  final int durationSec;
  final String storagePath;
  final String audioUrl;
  final DateTime createdAt;

  TrackModel({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationSec,
    required this.storagePath,
    required this.audioUrl,
    required this.createdAt,
  });

  factory TrackModel.fromJson(Map<String, dynamic> json) {
    return TrackModel(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? 'Без названия',
      artist: (json['artist'] as String?) ?? 'Неизвестный автор',
      durationSec: (json['duration_sec'] as num?)?.toInt() ?? 0,
      storagePath: (json['storage_path'] as String?) ?? '',
      audioUrl: (json['audio_url'] as String?) ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
    );
  }

  String get formattedDuration {
    final minutes = durationSec ~/ 60;
    final seconds = durationSec % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

class SearchTrackResult {
  final String videoId;
  final String title;
  final String artist;
  final int durationSec;
  final String webpageUrl;

  SearchTrackResult({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.durationSec,
    required this.webpageUrl,
  });

  factory SearchTrackResult.fromJson(Map<String, dynamic> json) {
    return SearchTrackResult(
      videoId: json['video_id'] as String,
      title: json['title'] as String,
      artist: json['artist'] as String,
      durationSec: (json['duration_sec'] as num).toInt(),
      webpageUrl: json['webpage_url'] as String,
    );
  }

  String get formattedDuration {
    final minutes = durationSec ~/ 60;
    final seconds = durationSec % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
