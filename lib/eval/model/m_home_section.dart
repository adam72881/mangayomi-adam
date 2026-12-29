import 'package:mangayomi/eval/model/m_manga.dart';

/// One optional home row from getHomeSections / getSection.
class MHomeSection {
  MHomeSection({
    required this.id,
    required this.title,
    this.layout = 'grid',
    this.items = const [],
    this.icon,
    this.hasNextPage = false,
  });

  final String id;
  final String title;
  final String layout;
  final List<MManga> items;
  final String? icon;
  final bool hasNextPage;

  factory MHomeSection.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] ?? json['list'];
    return MHomeSection(
      id: '${json['id'] ?? json['title'] ?? ''}',
      title: '${json['title'] ?? json['name'] ?? ''}',
      layout: '${json['layout'] ?? 'grid'}',
      icon: json['icon']?.toString(),
      hasNextPage: json['hasNextPage'] == true,
      items: raw is List
          ? raw
                .whereType<Map>()
                .map((e) => MManga.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : const [],
    );
  }
}
