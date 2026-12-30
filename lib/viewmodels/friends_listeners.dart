part of 'friends_viewmodel.dart';

extension _FriendsListeners on FriendsViewModel {
  // Private helper to load profiles
  Future<void> _loadUserProfilesForRequests() async {
    if (_isDisposed) return;

    await _profileCacheManager.loadUserProfilesForRequests(
      incomingRequests: incomingRequests,
      sentRequests: sentRequests,
    );
  }

  void _onSearchChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _onProfileCacheChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _onSelectionChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  void _onFriendsServiceChanged() {
    if (!_isDisposed) {
      loadUserProfilesForRequests();
    }
  }

  void _onUserServiceChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }
}
