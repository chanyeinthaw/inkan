import { defineConfig } from 'vite-plus'

const ignorePatterns = [
  'node_modules/**',
  '**/dist/**',
  '**/bin/**',
  'pnpm-lock.yaml',
  'docs/**',
  'native/**',
  'packages/**',
  '.agents/**',
  '.blood/**',
  '.claude/**',
  '.toolchain/**',
]

export default defineConfig({
  fmt: {
    semi: false,
    singleQuote: true,
    arrowParens: 'avoid',
    trailingComma: 'all',
    printWidth: 100,
    sortPackageJson: {},
    ignorePatterns: [...ignorePatterns, '*.md', '.github/**'],
  },
  lint: {
    ignorePatterns,
    plugins: ['eslint', 'oxc', 'unicorn', 'typescript'],
    categories: { correctness: 'error', suspicious: 'warn', perf: 'warn' },
    rules: {
      'eslint/no-underscore-dangle': ['warn', { allow: ['_tag'] }],
      'typescript/no-explicit-any': 'error',
      'typescript/consistent-type-assertions': ['error', { assertionStyle: 'never' }],
      'eslint/no-unused-vars': [
        'error',
        { argsIgnorePattern: '^_', varsIgnorePattern: '^_', caughtErrorsIgnorePattern: '^_' },
      ],
    },
    options: { typeAware: false, typeCheck: false },
  },
})
