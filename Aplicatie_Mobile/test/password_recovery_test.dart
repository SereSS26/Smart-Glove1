import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:manusa_app/auth/auth.dart';
import 'package:manusa_app/auth/password_recovery.dart';
import 'package:manusa_app/data/db/app_database.dart';
import 'package:manusa_app/state/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase/supabase.dart' as sb;

import 'helpers.dart';

class _RestoreProbeAuth extends AuthRepository {
  int restores = 0;

  @override
  AppUser? restore() {
    restores++;
    return FakeAuth.patient;
  }

  @override
  Future<AppUser> signIn(String email, String password, {bool remember = true}) => throw UnimplementedError();

  @override
  Future<void> signOut() async {}
}

void main() {
  const user = sb.User(id: 'test-user', appMetadata: {}, userMetadata: {}, aud: 'authenticated', createdAt: '2026-01-01T00:00:00Z');
  final session = sb.Session(accessToken: 'test-token', tokenType: 'bearer', user: user);

  test('recuperarea la pornire evită restaurarea contului vechi, inclusiv fără Ține-mă minte', () async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(inMemoryDatabasePath, factory: databaseFactoryFfi);
    addTearDown(db.close);
    SharedPreferences.setMockInitialValues({'auth.remember': false});
    final prefs = await SharedPreferences.getInstance();
    final events = StreamController<sb.AuthState>.broadcast(sync: true);
    final tracker = PasswordRecoveryTracker()..bind(events.stream);
    addTearDown(events.close);
    addTearDown(tracker.dispose);
    events.add(sb.AuthState(sb.AuthChangeEvent.passwordRecovery, session));
    final repo = _RestoreProbeAuth();
    final container = ProviderContainer(
      overrides: [
        passwordRecoveryBootstrapProvider.overrideWithValue(tracker),
        authRepositoryProvider.overrideWithValue(repo),
        databaseProvider.overrideWithValue(db),
        prefsProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(authProvider), isNull);
    expect(repo.restores, 0);
    expect(container.read(passwordRecoveryProvider), isTrue);
  });

  test('recuperarea confirmată înainte de montare persistă și după un refresh', () async {
    final events = StreamController<sb.AuthState>.broadcast(sync: true);
    final tracker = PasswordRecoveryTracker()..bind(events.stream);
    addTearDown(events.close);
    addTearDown(tracker.dispose);

    // În viața aplicației acestea pot veni în Supabase.initialize, înainte runApp.
    events.add(sb.AuthState(sb.AuthChangeEvent.passwordRecovery, session));
    events.add(sb.AuthState(sb.AuthChangeEvent.tokenRefreshed, session));
    final container = ProviderContainer(overrides: [passwordRecoveryBootstrapProvider.overrideWithValue(tracker)]);
    addTearDown(container.dispose);
    expect(container.read(passwordRecoveryProvider), isTrue);

    container.read(passwordRecoveryProvider.notifier).done();
    expect(container.read(passwordRecoveryProvider), isFalse);
    expect(tracker.pending, isFalse);

    events.add(sb.AuthState(sb.AuthChangeEvent.passwordRecovery, session));
    expect(container.read(passwordRecoveryProvider), isTrue);
    events.add(const sb.AuthState(sb.AuthChangeEvent.signedOut, null));
    expect(container.read(passwordRecoveryProvider), isFalse);
  });

  test('sesiunile normale, erorile și evenimentul fără sesiune nu activează recuperarea', () async {
    final events = StreamController<sb.AuthState>.broadcast(sync: true);
    final tracker = PasswordRecoveryTracker()..bind(events.stream);
    addTearDown(events.close);
    addTearDown(tracker.dispose);
    for (final event in [sb.AuthChangeEvent.initialSession, sb.AuthChangeEvent.signedIn, sb.AuthChangeEvent.tokenRefreshed]) {
      events.add(sb.AuthState(event, session));
      expect(tracker.pending, isFalse, reason: event.name);
    }
    events.add(const sb.AuthState(sb.AuthChangeEvent.passwordRecovery, null));
    events.addError(StateError('rețea indisponibilă'));
    expect(tracker.pending, isFalse);
  });

  test('filtrul callback acceptă parametrii SDK fără să considere type=recovery drept dovadă', () {
    expect(isAuthCallbackUri(Uri.parse('https://example.com/app/#access_token=x&type=recovery')), isTrue);
    expect(isAuthCallbackUri(Uri.parse('https://example.com/app/?code=x')), isTrue);
    expect(isAuthCallbackUri(Uri.parse('ro.manusa.app://login-callback#access_token=x')), isTrue);
    expect(isAuthCallbackUri(Uri.parse('https://example.com/app/?error=access_denied')), isTrue);
    expect(isAuthCallbackUri(Uri.parse('https://example.com/app/?type=recovery')), isFalse);
    expect(isAuthCallbackUri(Uri.parse('https://example.com/app/')), isFalse);
  });

  test('SDK-ul confirmă callbackul înainte ca providerul UI să existe, fără trimitere email', () async {
    final requests = <http.Request>[];
    final client = sb.SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        requests.add(req);
        return http.Response(jsonEncode(user.toJson()), 200, request: req, headers: {'content-type': 'application/json'});
      }),
    );
    final tracker = PasswordRecoveryTracker()..bind(client.auth.onAuthStateChange);
    addTearDown(client.dispose);
    addTearDown(tracker.dispose);
    await client.auth.getSessionFromUrl(
      Uri.parse(
        'https://example.com/app/#access_token=test-token&refresh_token=test-refresh&expires_in=3600&token_type=bearer&type=recovery',
      ),
    );
    // Livrarea evenimentului SDK este asincronă, ca la inițializare.
    await Future<void>.delayed(Duration.zero);
    final container = ProviderContainer(overrides: [passwordRecoveryBootstrapProvider.overrideWithValue(tracker)]);
    addTearDown(container.dispose);
    expect(container.read(passwordRecoveryProvider), isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'GET');
    expect(requests.single.url.path, '/auth/v1/user');
  });
}
