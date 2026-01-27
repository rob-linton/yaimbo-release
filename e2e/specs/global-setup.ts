import { test as setup } from '@playwright/test';
import { RedisHelper } from '../helpers/redis.helper';

const FH_ADMIN_URL = process.env.FH_ADMIN_URL || 'http://localhost:8888';
const REDIS_URL = process.env.REDIS_URL || 'redis://127.0.0.1:6379';

async function checkService(name: string, url: string, endpoint: string): Promise<void> {
  try {
    const response = await fetch(`${url}${endpoint}`, {
      signal: AbortSignal.timeout(5000)
    });
    if (!response.ok) {
      throw new Error(`${name} returned ${response.status}`);
    }
    console.log(`✓ ${name} is running at ${url}`);
  } catch (error) {
    console.error(`\n${'='.repeat(60)}`);
    console.error(`ERROR: ${name} is not available at ${url}`);
    console.error(`${'='.repeat(60)}`);
    console.error(`\nPlease ensure ${name} is running before running tests.`);
    console.error(`\nTo start the development environment:`);
    if (name === 'fh-admin') {
      console.error(`  cd fh-admin && dart run bin/server.dart --dev`);
    }
    console.error(`\n${'='.repeat(60)}\n`);
    process.exit(1);
  }
}

async function checkRedis(): Promise<void> {
  const redis = new RedisHelper(REDIS_URL);
  try {
    await redis.ping();
    console.log(`✓ Redis is running at ${REDIS_URL}`);
    await redis.disconnect();
  } catch (error) {
    console.error(`\n${'='.repeat(60)}`);
    console.error(`ERROR: Redis is not available at ${REDIS_URL}`);
    console.error(`${'='.repeat(60)}`);
    console.error(`\nPlease ensure Redis is running before running tests.`);
    console.error(`\nTo start Redis:`);
    console.error(`  redis-server`);
    console.error(`  # or`);
    console.error(`  docker run -d -p 6379:6379 redis:7-alpine`);
    console.error(`\n${'='.repeat(60)}\n`);
    process.exit(1);
  }
}

/**
 * Global setup that runs before all tests.
 * - Verifies all required services are available
 * - Ensures Redis is available
 * - Sets up test data
 */
setup('verify development environment', async () => {
  console.log('\n📋 Checking development environment...\n');

  // Check Redis (required for all tests)
  await checkRedis();

  // Check fh-admin (if running fh-admin tests)
  if (!process.env.SKIP_FH_ADMIN_CHECKS) {
    await checkService('fh-admin', FH_ADMIN_URL, '/api/status');
  }

  console.log('\n✅ All services are running. Starting tests...\n');
});

setup('initialize test data', async () => {
  const redis = new RedisHelper(REDIS_URL);

  try {
    // Verify Redis connection
    await redis.ping();
    console.log('Redis connection verified');

    // Ensure fh:initialized is set (skip setup wizard for most tests)
    await redis.ensureInitialized();

    // Create test tenants
    await redis.setupTestTenant('test-tenant', 'test123');
    await redis.setupTestTenant('acme', 'acme123');

    // Setup license
    await redis.setupLicense({ status: 'active', tier: 'professional' });

    console.log('✓ Test data initialized');
  } catch (error) {
    console.error('Global setup failed:', error);
    throw error;
  } finally {
    await redis.disconnect();
  }
});
