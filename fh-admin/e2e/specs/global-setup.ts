import { test as setup } from '@playwright/test';
import { RedisHelper } from '../helpers/redis.helper';

/**
 * Global setup that runs before all tests.
 * - Ensures Redis is available
 * - Sets up test data
 * - Creates authentication states for reuse
 */
setup('global setup', async ({ }) => {
  const redis = new RedisHelper();

  try {
    // Verify Redis connection
    await redis.ping();
    console.log('Redis connection verified');

    // Ensure fh:initialized is set (skip setup wizard for most tests)
    await redis.ensureInitialized();

    // Create test tenants
    await redis.setupTestTenant('test-tenant', 'test123');
    await redis.setupTestTenant('acme', 'acme123');

    console.log('Global setup complete');
  } catch (error) {
    console.error('Global setup failed:', error);
    throw error;
  } finally {
    await redis.disconnect();
  }
});
