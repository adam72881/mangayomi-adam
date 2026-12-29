import 'package:flutter/foundation.dart';

/// Actions the detail overflow menu calls on the discussion tab.
class ForumDiscussionController extends ChangeNotifier {
  Future<void> Function()? refresh;
  Future<void> Function()? jumpToPage;
  Future<void> Function()? translatePage;
  VoidCallback? toggleVideoOnly;
  bool videoOnly = false;
  bool hasNewPosts = false;

  void markNewPosts(bool value) {
    if (hasNewPosts == value) return;
    hasNewPosts = value;
    notifyListeners();
  }

  void markVideoOnly(bool value) {
    if (videoOnly == value) return;
    videoOnly = value;
    notifyListeners();
  }
}
