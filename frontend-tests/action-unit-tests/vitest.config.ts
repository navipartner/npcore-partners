import { defineConfig } from 'vitest/config';

export default defineConfig({
  test: {
    include: ['frontend-tests/action-unit-tests/**/*.test.{js,mjs,ts}'],
    environment: 'node',
    globals: true,
    testTimeout: 15000,
  },
});
