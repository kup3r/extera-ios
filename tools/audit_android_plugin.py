#!/usr/bin/env python3
"""Static migration inventory. Does not import/execute plugins or certify them safe."""
import argparse
import ast
import json
from pathlib import Path

ANDROID_PREFIXES = ('android', 'java', 'javax', 'com', 'org.telegram', 'de.robv', 'jnius', 'chaquopy')
SDK_MODULES = {'base_plugin', 'client_utils', 'hook_utils', 'android_utils', 'ui', 'plugin_settings', 'elyxcore'}


def audit(source):
    tree = ast.parse(source)
    imports, hooks, metadata = set(), set(), {}
    dynamic = False
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            imports.update(alias.name for alias in node.names)
        elif isinstance(node, ast.ImportFrom):
            imports.add(node.module or '<relative>')
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            if 'hook' in node.name or node.name.startswith('on_'):
                hooks.add(node.name)
        elif isinstance(node, ast.Call):
            name = node.func.id if isinstance(node.func, ast.Name) else getattr(node.func, 'attr', '')
            dynamic |= name in {'eval', 'exec', '__import__', 'import_module', 'find_class', 'autoclass'}
        elif isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name) and target.id in {'__id__', '__name__', '__version__', '__author__'}:
                    try:
                        value = ast.literal_eval(node.value)
                        if isinstance(value, (str, int, float, bool, type(None))):
                            metadata[target.id] = value
                    except (ValueError, TypeError):
                        pass
    return {
        'metadata': metadata,
        'imports': sorted(imports),
        'androidDependencies': sorted(name for name in imports if any(name == prefix or name.startswith(prefix + '.') for prefix in ANDROID_PREFIXES)),
        'exteraSDKDependencies': sorted(name for name in imports if name.split('.')[0] in SDK_MODULES),
        'hooks': sorted(hooks),
        'dynamicCodeOrReflection': dynamic,
        'runsUnmodifiedOnIOS': False,
        'nextStep': 'Manually port pure text logic to API v1. Java/Xposed/UI/network hooks require new native iOS APIs.',
        'limitations': 'Static inventory only; dynamic imports, aliases and runtime-generated code may be missed. No safety verdict.'
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('plugin', type=Path)
    args = parser.parse_args()
    try:
        if args.plugin.stat().st_size > 1024 * 1024:
            raise ValueError('Input exceeds 1 MiB')
        print(json.dumps(audit(args.plugin.read_text(encoding='utf-8-sig')), ensure_ascii=False, indent=2))
    except (OSError, SyntaxError, ValueError, RecursionError) as error:
        parser.exit(1, str(error) + '\n')
