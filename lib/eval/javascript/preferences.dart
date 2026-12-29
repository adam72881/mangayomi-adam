import 'package:flutter_qjs/flutter_qjs.dart';
import 'package:mangayomi/models/source.dart';
import 'package:mangayomi/services/extension_preferences_service.dart';
import 'package:mangayomi/services/js_bridge_error.dart';

class JsPreferences {
  late JavascriptRuntime runtime;
  late Source? source;
  JsPreferences(this.runtime, this.source);

  void init() {
    runtime.onMessage('get', (dynamic args) {
      try {
        final id = source?.id;
        if (id == null) {
          throw StateError('Preference read is missing its source');
        }
        return getPreferenceValue(id, args[0], source: source);
      } catch (error) {
        throw jsBridgeErrorMap(error);
      }
    });
    runtime.onMessage('getString', (dynamic args) {
      try {
        final id = source?.id;
        if (id == null) {
          throw StateError('Preference read is missing its source');
        }
        return getSourcePreferenceStringValue(id, args[0], args[1]);
      } catch (error) {
        throw jsBridgeErrorMap(error);
      }
    });
    runtime.onMessage('setString', (dynamic args) async {
      try {
        final id = source?.id;
        if (id == null) {
          throw StateError('Preference write is missing its source');
        }
        await setSourcePreferenceStringValue(id, args[0], args[1]);
        return null;
      } catch (error) {
        throw jsBridgeErrorMap(error);
      }
    });

    runtime.evaluate('''
class SharedPreferences {
    get(key) {
        return sendMessage(
            "get",
            JSON.stringify([key])
        );
    }
    getString(key, defaultValue) {
        return sendMessage(
            "getString",
            JSON.stringify([key, defaultValue])
        );
    }
    setString(key, defaultValue) {
        return sendMessage(
            "setString",
            JSON.stringify([key, defaultValue])
        );
    }
}
''');
  }
}
