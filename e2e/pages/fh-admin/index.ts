/**
 * fh-admin Page Objects
 *
 * Export all page objects for convenient imports in test specs.
 */

// Core pages
export { LoginPage } from './login.page';
export { DashboardPage } from './dashboard.page';
export { SetupWizardPage } from './setup-wizard.page';

// Entity management
export { TenantsPage } from './tenants.page';
export { DomainsPage } from './domains.page';
export { RoutesPage } from './routes.page';
export { UsersPage } from './users.page';

// Security
export { WafPage } from './waf.page';
export { DosPage } from './dos.page';
export { BotProtectionPage } from './bot-protection.page';
export { TrustPage } from './trust.page';
export { WhitelistPage } from './whitelist.page';

// Monitoring & Analytics
export { MetricsPage } from './metrics.page';
export { NotificationsPage } from './notifications.page';

// Configuration
export { SettingsPage } from './settings.page';
export { BillingPage } from './billing.page';

// AI Features
export { AiAssistantPage } from './ai-assistant.page';
