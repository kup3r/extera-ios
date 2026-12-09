import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('audit', Path(__file__).resolve().parents[1] / 'tools' / 'audit_android_plugin.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class AuditTests(unittest.TestCase):
    def test_android_hooks_are_reported_without_execution(self):
        result = module.audit('''
from java.lang import Class
from base_plugin import BasePlugin
import android.view
__id__ = "sample"
raise RuntimeError("must never execute")
class Plugin(BasePlugin):
    def on_plugin_load(self): pass
    def send_message_hook(self, account, params): pass
''')
        self.assertEqual(result['androidDependencies'], ['android.view', 'java.lang'])
        self.assertEqual(result['exteraSDKDependencies'], ['base_plugin'])
        self.assertIn('send_message_hook', result['hooks'])
        self.assertEqual(result['metadata']['__id__'], 'sample')
        self.assertFalse(result['runsUnmodifiedOnIOS'])

    def test_dynamic_code_is_reported(self):
        self.assertTrue(module.audit('__import__("java")')['dynamicCodeOrReflection'])

    def test_pure_python_is_not_claimed_compatible(self):
        self.assertFalse(module.audit('def transform(text): return text.upper()')['runsUnmodifiedOnIOS'])

    def test_invalid_syntax_is_rejected(self):
        with self.assertRaises(SyntaxError):
            module.audit('def broken(')

    def test_no_false_platform_prefix_match(self):
        self.assertEqual(module.audit('import javaproperties')['androidDependencies'], [])


if __name__ == '__main__':
    unittest.main()
