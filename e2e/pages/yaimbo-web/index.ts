/**
 * yaimbo-web Page Object Index
 *
 * Re-exports all page objects for easy importing.
 */

// Auth pages
export { YaimboLoginPage } from './auth/login.page';
export { YaimboRegisterPage } from './auth/register.page';

// Public pages
export { YaimboHomePage } from './public/home.page';
export { YaimboPricingPage } from './public/pricing.page';

// Portal (customer) pages
export { YaimboDashboardPage } from './portal/dashboard.page';
export { YaimboLicensesPage } from './portal/licenses.page';

// Dev (developer) pages
export { YaimboDevOverviewPage } from './dev/overview.page';
