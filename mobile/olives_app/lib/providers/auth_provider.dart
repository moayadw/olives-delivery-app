import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import '../models/models.dart';
import '../repositories/repositories.dart';
import 'base.dart';

/// Holds the logged-in user. The role decides which part of the app is shown:
/// Driver → driver screens, everyone else → Back Office screens.
class AuthProvider extends ChangeNotifier with AsyncState {
  AuthProvider(this._api, this._repo);

  static const _key = 'session';
  final ApiClient _api;
  final AuthRepository _repo;

  final usernameController = TextEditingController();
  final passwordController = TextEditingController();

  AppUser? _user;
  bool _restored = false;

  AppUser? get user => _user;
  bool get isLoggedIn => _user != null;
  bool get restored => _restored;

  Future<void> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      _user = AppUser.fromJson(jsonDecode(raw));
      _api.token = _user!.token;
    }
    _restored = true;
    safeNotify();
  }

  Future<void> login() async {
    await run(() async {
      final u = await _repo.login(usernameController.text.trim(), passwordController.text);
      _user = u;
      _api.token = u.token;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(u.toJson()));
      passwordController.clear();
    });
  }

  Future<void> logout() async {
    _user = null;
    _api.token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    safeNotify();
  }

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }
}
