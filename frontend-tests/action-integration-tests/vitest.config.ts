import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['frontend-tests/action-integration-tests/**/*.test.{js,mjs,ts}'],
    environment: 'node',
    globals: true,
    testTimeout: 120000,
    hookTimeout: 420000,
    fileParallelism: false,
    sequence: {
      concurrent: false,
    },
  },
});
