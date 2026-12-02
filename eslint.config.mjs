import js from '@eslint/js';
import globals from 'globals';

export default [
  {
    ignores: [
      '**/node_modules/**',
      'Application/src/_ControlAddIns/**',
      'frontend-tests/**',
      'backend-tests/**',
      'tools/**',
    ],
  },
  {
    files: ['Application/src/**/*.js'],
    ...js.configs.recommended,
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: 'script',
      globals: {
        ...globals.browser,
        ...globals.es2021,
        // Dragonglass v3 workflow execution globals injected by AsyncFunction wrapper
        workflow: 'readonly',
        popup: 'readonly',
        runtime: 'readonly',
        hwc: 'readonly',
        data: 'readonly',
        lifecycle: 'readonly',
        cache: 'readonly',
        toast: 'readonly',
        customList: 'readonly',
        state: 'readonly',
      },
    },
    rules: {
      // Syntax/parse errors are always fatal in ESLint.
      // Action scripts define `const main = async (...) => { ... }` which Dragonglass invokes
      // from its wrapper, so `main` appears unused inside the file itself.
      'no-unused-vars': ['warn', { varsIgnorePattern: '^main$', args: 'none' }],
      'no-undef': 'error',
      'no-debugger': 'error',
      'no-dupe-keys': 'error',
      'no-duplicate-case': 'error',
      'no-unreachable': 'error',
      'no-redeclare': 'warn',
      'no-empty': 'warn',
      'no-useless-escape': 'warn',
      'no-case-declarations': 'warn',
      'no-prototype-builtins': 'warn',
      'no-control-regex': 'warn',
      'no-constant-condition': 'warn',
      'no-async-promise-executor': 'warn',
      'no-inner-declarations': 'warn',
      'no-cond-assign': 'warn',
      'no-func-assign': 'error',
      'no-import-assign': 'error',
      'no-const-assign': 'error',
      'no-dupe-args': 'error',
      'valid-typeof': 'error',
      'use-isnan': 'error',
    },
  },
];
