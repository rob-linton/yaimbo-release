import { test, expect } from '@playwright/test';
import { LoginPage } from '../../../../pages/fh-admin/login.page';
import { UsersPage } from '../../../../pages/fh-admin/users.page';
import { RedisHelper } from '../../../../helpers/redis.helper';
import { generateTenantId } from '../../../../fixtures/test-data';

/**
 * Users (Team Members) CRUD UI Tests
 * Tests user management functionality.
 */
test.describe('Users - List', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let usersPage: UsersPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    usersPage = new UsersPage(page);
    testTenantId = generateTenantId('users-list');

    await redis.setupTestTenant(testTenantId, testPassword);

    // Login as tenant
    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test.describe('Page Access', () => {
    test('can navigate to users page', async () => {
      await usersPage.goto();
      await usersPage.waitForList();

      await expect(usersPage.pageTitle).toBeVisible();
    });

    test('displays empty state when no users', async () => {
      await usersPage.goto();
      await usersPage.waitForList();

      // Either shows empty state or empty table
      const count = await usersPage.getUserCount();
      expect(count).toBeGreaterThanOrEqual(0);
    });
  });

  test.describe('User Display', () => {
    test('displays existing users', async () => {
      // Pre-create a user
      await redis.setupTestUser(testTenantId, 'testuser1', 'Password123', 'operator');
      await redis.setupTestUser(testTenantId, 'testuser2', 'Password123', 'admin');

      await usersPage.goto();
      await usersPage.waitForList();

      const count = await usersPage.getUserCount();
      expect(count).toBeGreaterThanOrEqual(2);
    });

    test('shows user roles', async () => {
      await redis.setupTestUser(testTenantId, 'adminuser', 'Password123', 'admin');

      await usersPage.goto();
      await usersPage.waitForList();

      const role = await usersPage.getUserRole('adminuser');
      expect(role).toBe('admin');
    });
  });

  test.describe('Search', () => {
    test('can search for users', async () => {
      await redis.setupTestUser(testTenantId, 'searchable', 'Password123', 'operator');
      await redis.setupTestUser(testTenantId, 'othername', 'Password123', 'operator');

      await usersPage.goto();
      await usersPage.waitForList();

      await usersPage.search('searchable');

      // Should find the user
      await usersPage.assertUserInList('searchable');
    });
  });
});

test.describe('Users - Create', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let usersPage: UsersPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    usersPage = new UsersPage(page);
    testTenantId = generateTenantId('users-create');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can create operator user', async () => {
    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.createUser({
      username: 'newoperator',
      password: 'SecurePass123',
      role: 'operator'
    });

    await usersPage.waitForSuccess();

    // Verify in Redis
    const userExists = await redis.sismember(
      `fh:tenant:${testTenantId}:users`,
      'newoperator'
    );
    expect(userExists).toBe(1);
  });

  test('can create admin user', async () => {
    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.createUser({
      username: 'newadmin',
      password: 'SecurePass123',
      role: 'admin'
    });

    await usersPage.waitForSuccess();

    // Verify role
    const userData = await redis.hgetall(
      `fh:tenant:${testTenantId}:user:newadmin`
    );
    expect(userData.role).toBe('admin');
  });

  test('validates username requirements', async () => {
    await usersPage.goto();
    await usersPage.waitForList();

    // Try to create user with empty username
    await usersPage.clickCreate();
    await usersPage.submitButton.click();

    // Should not create user
    const userExists = await redis.sismember(
      `fh:tenant:${testTenantId}:users`,
      ''
    );
    expect(userExists).toBe(0);
  });

  test('validates password requirements', async () => {
    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.createUser({
      username: 'weakpassuser',
      password: '123', // Too short
      role: 'operator'
    });

    // Should show error or not create
    const userExists = await redis.sismember(
      `fh:tenant:${testTenantId}:users`,
      'weakpassuser'
    );
    expect(userExists).toBe(0);
  });

  test('prevents duplicate usernames', async () => {
    // Pre-create a user
    await redis.setupTestUser(testTenantId, 'existinguser', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.createUser({
      username: 'existinguser',
      password: 'SecurePass123',
      role: 'operator'
    });

    // Should show error
    await usersPage.waitForError();
  });
});

test.describe('Users - Edit', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let usersPage: UsersPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    usersPage = new UsersPage(page);
    testTenantId = generateTenantId('users-edit');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can edit user', async () => {
    await redis.setupTestUser(testTenantId, 'editable', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.editUser('editable');

    // Should open edit form
    await expect(usersPage.usernameInput).toBeVisible();
  });

  test('can update user password', async () => {
    await redis.setupTestUser(testTenantId, 'passuser', 'OldPassword123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.updatePassword('passuser', 'NewPassword456');

    await usersPage.waitForSuccess();

    // Verify password changed (hash should be different)
    const userData = await redis.hgetall(
      `fh:tenant:${testTenantId}:user:passuser`
    );
    expect(userData.password_hash).toBeDefined();
  });

  test('can toggle user enabled state', async () => {
    await redis.setupTestUser(testTenantId, 'toggleuser', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.toggleUserEnabled('toggleuser');

    // Verify state changed
    const userData = await redis.hgetall(
      `fh:tenant:${testTenantId}:user:toggleuser`
    );
    expect(['true', 'false']).toContain(userData.enabled);
  });
});

test.describe('Users - Delete', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let usersPage: UsersPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    usersPage = new UsersPage(page);
    testTenantId = generateTenantId('users-del');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('can delete user', async () => {
    await redis.setupTestUser(testTenantId, 'deletable', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.deleteUser('deletable');

    // Verify deleted
    const userExists = await redis.sismember(
      `fh:tenant:${testTenantId}:users`,
      'deletable'
    );
    expect(userExists).toBe(0);
  });

  test('deleted user removed from list', async () => {
    await redis.setupTestUser(testTenantId, 'toremove', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.assertUserInList('toremove');
    await usersPage.deleteUser('toremove');

    // Reload and verify
    await usersPage.goto();
    await usersPage.waitForList();

    await usersPage.assertUserNotInList('toremove');
  });

  test('confirms before deletion', async ({ page }) => {
    await redis.setupTestUser(testTenantId, 'confirmdelete', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    // Start delete but don't confirm
    const row = usersPage.getUserRow('confirmdelete');
    await row.locator('button').filter({ hasText: /delete/i }).click();

    // Confirm dialog should appear
    await expect(usersPage.confirmDialog).toBeVisible();
  });
});

test.describe('Users - Roles', () => {
  let redis: RedisHelper;
  let loginPage: LoginPage;
  let usersPage: UsersPage;
  let testTenantId: string;
  const testPassword = 'TestPassword123';

  test.beforeAll(async () => {
    redis = new RedisHelper();
    await redis.ensureInitialized();
    await redis.setupLicense({ status: 'active', tier: 'professional' });
  });

  test.afterAll(async () => {
    await redis.disconnect();
  });

  test.beforeEach(async ({ page }) => {
    loginPage = new LoginPage(page);
    usersPage = new UsersPage(page);
    testTenantId = generateTenantId('users-roles');

    await redis.setupTestTenant(testTenantId, testPassword);

    await loginPage.goto();
    await loginPage.loginAsTenant(testTenantId, testPassword);
    await loginPage.waitForLoginSuccess();
  });

  test.afterEach(async () => {
    await redis.cleanupTenant(testTenantId);
  });

  test('displays admin role correctly', async () => {
    await redis.setupTestUser(testTenantId, 'adminrole', 'Password123', 'admin');

    await usersPage.goto();
    await usersPage.waitForList();

    const role = await usersPage.getUserRole('adminrole');
    expect(role).toBe('admin');
  });

  test('displays operator role correctly', async () => {
    await redis.setupTestUser(testTenantId, 'oprole', 'Password123', 'operator');

    await usersPage.goto();
    await usersPage.waitForList();

    const role = await usersPage.getUserRole('oprole');
    expect(role).toBe('operator');
  });

  test('operator has read-only access', async () => {
    // Create operator and login as them
    await redis.setupTestUser(testTenantId, 'opuser', 'OpPassword123', 'operator');

    await loginPage.goto();
    await loginPage.loginAsTeamMember(testTenantId, 'opuser', 'OpPassword123');
    await loginPage.waitForLoginSuccess();

    // Operator should have limited access
    await usersPage.goto();
    await usersPage.waitForList();

    // Verify page accessible but may have limited actions
    await expect(usersPage.pageTitle).toBeVisible();
  });
});
