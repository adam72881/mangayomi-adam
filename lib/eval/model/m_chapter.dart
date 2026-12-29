class MChapter {
  String? name;

  String? url;

  String? dateUpload;

  String? scanlator;

  bool? isFiller;

  String? thumbnailUrl;

  String? description;

  /// video size
  String? downloadSize;

  /// video duration
  String? duration;

  /// profile, album, live, folder, category, video, or image.
  String? kind;

  /// image, photo, video, or folder when the extension knows the type.
  String? mediaType;

  int? videoCount;

  int? imageCount;

  MChapter({
    this.name,
    this.url,
    this.dateUpload,
    this.scanlator,
    this.isFiller = false,
    this.thumbnailUrl,
    this.description,
    this.downloadSize,
    this.duration,
    this.kind,
    this.mediaType,
    this.videoCount,
    this.imageCount,
  });
  factory MChapter.fromJson(Map<String, dynamic> json) {
    return MChapter(
      name: json['name'],
      url: json['url'],
      dateUpload: json['dateUpload'],
      scanlator: json['scanlator'],
      isFiller: json['isFiller'] ?? false,
      thumbnailUrl: json['thumbnailUrl'],
      description: json['description'],
      downloadSize: json['downloadSize'],
      duration: json['duration'],
      kind: json['kind']?.toString(),
      mediaType: json['mediaType']?.toString() ?? json['type']?.toString(),
      videoCount: (json['videoCount'] as num?)?.toInt(),
      imageCount: (json['imageCount'] as num?)?.toInt(),
    );
  }
  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'dateUpload': dateUpload,
    'scanlator': scanlator,
    'isFiller': isFiller,
    'thumbnailUrl': thumbnailUrl,
    'description': description,
    'downloadSize': downloadSize,
    'duration': duration,
    'kind': kind,
    'mediaType': mediaType,
    'videoCount': videoCount,
    'imageCount': imageCount,
  };
}
