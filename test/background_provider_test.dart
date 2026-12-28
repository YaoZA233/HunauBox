import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_hunan_agri/providers/background_provider.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('background blur clamps boundaries and legacy values', () {
    expect(clampBackgroundBlurSigma(0), 0);
    expect(
      clampBackgroundBlurSigma(maxBackgroundBlurSigma),
      maxBackgroundBlurSigma,
    );
    expect(clampBackgroundBlurSigma(30), maxBackgroundBlurSigma);
    expect(clampBackgroundBlurSigma(-1), 0);
    expect(
      const AppBackgroundSettings(blurSigma: 30).effectiveBlurSigma,
      maxBackgroundBlurSigma,
    );
  });

  test('loads legacy blur 30 clamped to the new maximum', () async {
    SharedPreferences.setMockInitialValues({'app_background_blur': 30.0});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(appBackgroundProvider);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      container.read(appBackgroundProvider).blurSigma,
      maxBackgroundBlurSigma,
    );
  });

  test('saving blur clamps to the new maximum', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(appBackgroundProvider.notifier);

    await notifier.updateBlur(30);
    expect(
      container.read(appBackgroundProvider).blurSigma,
      maxBackgroundBlurSigma,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('app_background_blur'), maxBackgroundBlurSigma);

    await notifier.updateBlur(0);
    expect(container.read(appBackgroundProvider).blurSigma, 0);
  });
}
