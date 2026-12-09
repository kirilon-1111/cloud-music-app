class TrackModel {
  final String id;
  final String title;
  final String artist;
  final int durationSec;
  final String audioUrl;
  final String storagePath;
  final DateTime createdAt;

  TrackModel({
    required this.id,
    required this.title,
    required this.artist,
    required this.durationSec,
    required this.audioUrl,
    required this.storagePath,
    required this.createdAt,
  });

  factory TrackModel.fromJson(Map<String, dynamic> json) {
    return TrackModel(
      id: json['id'].toString(),
      title: json['title'] ?? 'Без названия',
      artist: json['artist'] ?? 'Неизвестный автор',
      durationSec: (json['duration_sec'] as num?)?.toInt() ?? 0,
      audioUrl: json['audio_url'] ?? '',
      storagePath: json['storage_path'] ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'].toString())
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
      videoId: json['video_id'] ?? '',
      title: json['title'] ?? 'Без названия',
      artist: json['artist'] ?? 'Неизвестный автор',
      durationSec: (json['duration_sec'] as num?)?.toInt() ?? 0,
      webpageUrl: json['webpage_url'] ?? '',
    );
  }

  String get formattedDuration {
    final minutes = durationSec ~/ 60;
    final seconds = durationSec % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}
