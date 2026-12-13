import 'package:flutter_test/flutter_test.dart';
import 'package:simtack/core/network/api_client.dart';
import 'package:simtack/core/storage/browser_session_store.dart';

void main() {
  // A browser tab: its sessionStorage dies with it, while anything kept
  // anywhere else (the old localStorage fallback) would still be there.
  test('web sign-in lives in the tab session and ends when the tab closes', () async {
    final tab = MemorySessionStore();
    final storage = SecureTokenStorage(sessionStore: tab, useSession: true);

    await storage.write('access.jwt');
    await storage.writeRefreshToken('refresh.jwt');
    expect(await storage.read(), 'access.jwt');
    expect(await storage.readRefreshToken(), 'refresh.jwt');

    // A reload in the same tab keeps the session.
    final reloaded = SecureTokenStorage(sessionStore: tab, useSession: true);
    expect(await reloaded.read(), 'access.jwt');

    // Closing the tab discards the store; a new tab starts signed out.
    final newTab = SecureTokenStorage(sessionStore: MemorySessionStore(), useSession: true);
    expect(await newTab.read(), isNull);
    expect(await newTab.readRefreshToken(), isNull);
  });

  test('signing out clears both tokens from the tab session', () async {
    final tab = MemorySessionStore();
    final storage = SecureTokenStorage(sessionStore: tab, useSession: true);
    await storage.write('a');
    await storage.writeRefreshToken('r');

    await storage.delete();

    expect(tab.read('auth_token'), isNull);
    expect(tab.read('refresh_token'), isNull);
  });
}
