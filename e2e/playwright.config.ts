import { defineConfig, devices } from '@playwright/test';
import * as dotenv from 'dotenv';

// Load environment variables from .env file
dotenv.config();

/**
 * Playwright configuration for Yaimbo E2E tests.
 *
 * Supports both fh-admin and yaimbo-web testing with:
 * - Sequential execution (1 worker) to prevent Redis/PostgreSQL state conflicts
 * - Multi-project setup for API and UI tests
 * - Service availability checks in global setup
 *
 * See https://playwright.dev/docs/test-configuration
 */
export default defineConfig({
  testDir: './specs',

  // CRITICAL: Sequential execution only - prevents Redis state conflicts
  // The setup wizard tests modify fh:initialized which affects all other tests
  fullyParallel: false,
  workers: 1,

  // Fail the build on CI if you accidentally left test.only in the source code
  forbidOnly: !!process.env.CI,

  // Retry on CI only
  retries: process.env.CI ? 2 : 0,

  // Reporter configuration
  reporter: [
    ['html', { outputFolder: 'reports/html' }],
    ['list'],
    ['json', { outputFile: 'reports/results.json' }],
  ],

  // Shared settings for all the projects below
  use: {
    // Collect trace when retrying the failed test
    trace: 'on-first-retry',

    // Take screenshot on failure
    screenshot: 'only-on-failure',

    // Video recording
    video: 'on-first-retry',
  },

  // Configure projects for different test types
  projects: [
    // Global setup - runs before all tests to verify environment and initialize data
    {
      name: 'setup',
      testMatch: /global-setup\.ts/,
    },

    // fh-admin API tests (sequential, no browser)
    {
      name: 'fh-admin-api',
      testMatch: /fh-admin\/api\/.+\.api\.spec\.ts/,
      use: {
        baseURL: process.env.FH_ADMIN_URL || 'http://localhost:8888',
      },
      dependencies: ['setup'],
    },

    // fh-admin UI tests (sequential, browser)
    // NOTE: Use port 3000 (Flutter dev server) for UI tests
    // Production build at 8888 has /_admin/ prefix which complicates URL matching
    // FH_ADMIN_UI_URL overrides for UI tests, falls back to FH_ADMIN_URL, then port 3000
    {
      name: 'fh-admin-ui',
      testMatch: /fh-admin\/ui\/.+\.spec\.ts/,
      use: {
        baseURL: process.env.FH_ADMIN_UI_URL || 'http://localhost:3000',
        ...devices['Desktop Chrome'],
      },
      dependencies: ['setup'],
    },

    // yaimbo-web API tests (sequential, no browser)
    {
      name: 'yaimbo-web-api',
      testMatch: /yaimbo-web\/api\/.+\.api\.spec\.ts/,
      use: {
        baseURL: process.env.YAIMBO_WEB_URL || 'http://localhost:8090',
      },
      dependencies: ['setup'],
    },

    // yaimbo-web UI tests (sequential, browser)
    {
      name: 'yaimbo-web-ui',
      testMatch: /yaimbo-web\/ui\/.+\.spec\.ts/,
      use: {
        baseURL: process.env.YAIMBO_WEB_URL || 'http://localhost:8090',
        ...devices['Desktop Chrome'],
      },
      dependencies: ['setup'],
    },
  ],

  // NO webServer config - tests assume dev environment is already running
  // Global setup will check and exit with error if services are unavailable

  // Global timeout for each test
  timeout: 30 * 1000,

  // Expect timeout
  expect: {
    timeout: 10 * 1000,
  },
});
