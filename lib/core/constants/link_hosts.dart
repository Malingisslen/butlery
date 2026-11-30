/// The host the app's own share links are minted on.
const String appLinkHost = 'app.butlery.se';

/// Hosts whose https links the app routes. butlery.se and www.butlery.se stay
/// because links minted before the move to [appLinkHost] are still in
/// people's chats, and a stored short link's long link may still name them.
const Set<String> ownLinkHosts = {appLinkHost, 'butlery.se', 'www.butlery.se'};
