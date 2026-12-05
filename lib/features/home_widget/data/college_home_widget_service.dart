import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../domain/home_widget_projection.dart';

const collegeHomeWidgetProviderName = 'CollegeOsHomeWidgetProvider';

/// The link a tap on the widget opens CollegeOS with (set in
/// CollegeOsHomeWidgetProvider.kt).
final collegeHomeWidgetTimetableUri = Uri.parse('collegeos://widget/timetable');

abstract interface class HomeWidgetPlatformAdapter {
  Future<void> save(String key, String value);
  Future<void> update();
  Future<bool> supportsPinning();
  Future<void> requestPin();

  /// The widget link CollegeOS was started from, or `null`.
  Future<Uri?> initialLaunchUri();

  /// Widget taps while CollegeOS is already running.
  Stream<Uri?> get launches;
}

final class AndroidHomeWidgetPlatformAdapter
    implements HomeWidgetPlatformAdapter {
  @override
  Future<void> save(String key, String value) async {
    await HomeWidget.saveWidgetData<String>(key, value);
  }

  @override
  Future<void> update() async {
    await HomeWidget.updateWidget(androidName: collegeHomeWidgetProviderName);
  }

  @override
  Future<bool> supportsPinning() async =>
      await HomeWidget.isRequestPinWidgetSupported() ?? false;

  @override
  Future<void> requestPin() =>
      HomeWidget.requestPinWidget(androidName: collegeHomeWidgetProviderName);

  @override
  Future<Uri?> initialLaunchUri() =>
      HomeWidget.initiallyLaunchedFromHomeWidget();

  @override
  Stream<Uri?> get launches => HomeWidget.widgetClicked;
}

enum HomeWidgetPinResult { requested, unsupported, unavailable }

final class CollegeHomeWidgetService {
  CollegeHomeWidgetService(this._platform);

  final HomeWidgetPlatformAdapter _platform;
  String? _lastFingerprint;

  Future<bool> sync(HomeWidgetProjection projection) async {
    if (!_isAndroid || projection.fingerprint == _lastFingerprint) return false;
    try {
      for (final entry in projection.values.entries) {
        await _platform.save(entry.key, entry.value);
      }
      await _platform.update();
      _lastFingerprint = projection.fingerprint;
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<HomeWidgetPinResult> requestPin() async {
    if (!_isAndroid) return HomeWidgetPinResult.unsupported;
    try {
      if (!await _platform.supportsPinning()) {
        return HomeWidgetPinResult.unsupported;
      }
      await _platform.requestPin();
      return HomeWidgetPinResult.requested;
    } on MissingPluginException {
      return HomeWidgetPinResult.unavailable;
    } on PlatformException {
      return HomeWidgetPinResult.unavailable;
    }
  }

  /// Calls [onTimetable] when CollegeOS was opened from the widget, now or
  /// later. Nothing happens off Android or when the widget plugin is absent.
  Future<StreamSubscription<Uri?>?> listenForLaunches(
    void Function() onTimetable,
  ) async {
    if (!_isAndroid) return null;
    try {
      // Also probes the plugin: the click stream is only listened to when the
      // method channel answered, so a missing plugin never reports an error.
      if (isTimetableLaunch(await _platform.initialLaunchUri())) onTimetable();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    return _platform.launches.listen((uri) {
      if (isTimetableLaunch(uri)) onTimetable();
    }, onError: (Object _) {});
  }

  static bool isTimetableLaunch(Uri? uri) =>
      uri != null &&
      uri.scheme == collegeHomeWidgetTimetableUri.scheme &&
      uri.host == collegeHomeWidgetTimetableUri.host;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}
