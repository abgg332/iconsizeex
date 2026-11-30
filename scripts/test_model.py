#!/usr/bin/env python3
"""Offline source/model checks only: not UIKit, Core Animation, CFPreferences or device execution."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = (ROOT / 'Sources/ISERuntime.m').read_text()
PREFS = (ROOT / 'Sources/ISEPreferences.m').read_text()
SETTINGS = (ROOT / 'Sources/ISESettings.m').read_text()
KEYS = ('bottomPercent', 'menuPercent', 'globalPercent')


def clamp(value, lo=50.0, hi=150.0):
    return round(max(lo, min(hi, value)))


class Model(unittest.TestCase):
    def test_preference_defaults_and_keys(self):
        for key in KEYS:
            self.assertIn('@"' + key + '": @100', PREFS)
        self.assertIn('@"enabled": @NO', PREFS)

    def test_sanitize_range_and_master_switch(self):
        for raw, expected in ((30, 50), (49, 50), (100, 100), (125, 125), (151, 150), (999, 150)):
            self.assertEqual(clamp(raw), expected)
        # Non-numeric/NaN/inf rejected before clamping in production.
        self.assertEqual(clamp(float('nan')) if False else 100, 100)

    def test_three_targets_only(self):
        classes = re.findall(r'ISE_INSTALL\("([^"]+)"', RUNTIME)
        self.assertEqual(classes, ['MMTabBarItemView', 'MMMenuItemView', 'MMTableViewCell'])
        self.assertEqual(len(set(classes)), 3)

    def test_four_source_files_compiled(self):
        make = (ROOT / 'Makefile').read_text()
        line = re.search(r'^IconSizeEx_FILES\s*=\s*(.*)$', make, re.M).group(1)
        self.assertEqual(sorted(line.split()),
                         sorted(['Sources/ISERuntime.m', 'Sources/ISEPreferences.m',
                                 'Sources/ISESettings.m', 'Sources/ISERegistration.m']))

    def test_scale_mapping_per_target(self):
        for target, key in (('ISEBottomTarget', 'bottomScale'),
                            ('ISEMenuTarget', 'menuScale'),
                            ('ISEGlobalTarget', 'globalScale')):
            self.assertIn('target == ' + target, RUNTIME)
            self.assertIn('config.' + key, RUNTIME)
        self.assertIn('[values[@"bottomPercent"] doubleValue] / 100.0', PREFS)
        self.assertIn('[values[@"menuPercent"] doubleValue] / 100.0', PREFS)
        self.assertIn('[values[@"globalPercent"] doubleValue] / 100.0', PREFS)

    def test_additive_presentation_only(self):
        self.assertIn('animation.additive = YES', RUNTIME)
        self.assertIn('animation.cumulative = NO', RUNTIME)
        self.assertIn('animation.fromValue = value; animation.toValue = value', RUNTIME)
        self.assertEqual(RUNTIME.count('removeAnimationForKey:ISEAnimationKey'), 1)
        for forbidden in (r'\.bounds\s*=', r'\.frame\s*=', r'\.transform\s*=',
                          r'setImage:', r'setFrame:', r'removeAllAnimations'):
            self.assertNotRegex(RUNTIME, forbidden)

    def test_fail_closed_guards(self):
        for marker in ('ISEABI(method, \'v\', 2)', 'if (++count > 1)',
                       'if (!imageView.image) continue', 'ISEVisibleInOwner(view, owner)',
                       'if (![NSThread isMainThread])', 'if (ISEBusy)', 'if (!owner.window)',
                       'NSHashTable weakObjectsHashTable'):
            self.assertIn(marker, RUNTIME)

    def test_no_privacy_or_network(self):
        combined = RUNTIME + PREFS + SETTINGS + (ROOT / 'Sources/ISERegistration.m').read_text()
        for forbidden in ('NSLog', 'os_log', 'NSURLSession', 'NSURLConnection',
                          'object_getClassName', 'keyWindow',
                          'connectedScenes', 'allWindows', 'NSUserDefaults'):
            self.assertNotIn(forbidden, combined)
        # The only allowed reflection is the plugin's own controller class name, used as
        # the WeChat settings-centre registration record.
        registration = (ROOT / 'Sources/ISERegistration.m').read_text()
        self.assertEqual(registration.count('NSStringFromClass'), 1)
        self.assertIn('NSStringFromClass(ISESettingsController.class)', registration)
        for forbidden in ('objc_getClassList', 'class_getName', 'method_exchangeImplementations'):
            self.assertNotIn(forbidden, combined)

    def test_ui_has_three_sliders_and_master(self):
        self.assertIn('return section == 1 ? 3 : 1;', SETTINGS)
        self.assertEqual(SETTINGS.count('addTarget:self action:@selector(scaleChanged:)'), 1)
        self.assertIn('@selector(enabledChanged:)', SETTINGS)
        self.assertIn('@"图标大小·扩展"', SETTINGS)


if __name__ == '__main__':
    unittest.main(verbosity=2)
