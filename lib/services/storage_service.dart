import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static final Map<String, String> _memoryStorage = {};
  static SharedPreferences? _prefsInstance;

  static Future<SharedPreferences?> _getPrefs() async {
    if (_prefsInstance != null) return _prefsInstance;
    try {
      _prefsInstance = await SharedPreferences.getInstance();
      return _prefsInstance;
    } catch (e) {
      if (kDebugMode) {
        print('SharedPreferences init fallback to memory storage: $e');
      }
      return null;
    }
  }

  static Future<void> setString(String key, String value) async {
    _memoryStorage[key] = value;
    try {
      final prefs = await _getPrefs();
      await prefs?.setString(key, value);
    } catch (e) {
      if (kDebugMode) {
        print('SharedPreferences fallback to memory storage ($key): $e');
      }
    }
  }

  static Future<String?> getString(String key) async {
    try {
      final prefs = await _getPrefs();
      if (prefs != null) {
        final val = prefs.getString(key);
        if (val != null && val.isNotEmpty) {
          _memoryStorage[key] = val;
          return val;
        }
        if (val == null || val.isEmpty) {
          _memoryStorage.remove(key);
          return null;
        }
      }
    } catch (e) {
      if (kDebugMode) {
        print('SharedPreferences fallback to memory storage ($key): $e');
      }
    }
    return _memoryStorage[key];
  }

  static Future<void> remove(String key) async {
    _memoryStorage.remove(key);
    try {
      final prefs = await _getPrefs();
      await prefs?.remove(key);
    } catch (e) {
      if (kDebugMode) {
        print('SharedPreferences remove error: $e');
      }
    }
  }

  static Future<void> clearAll() async {
    _memoryStorage.clear();
    try {
      final prefs = await _getPrefs();
      await prefs?.clear();
    } catch (e) {
      if (kDebugMode) {
        print('SharedPreferences clear error: $e');
      }
    }
  }
}
