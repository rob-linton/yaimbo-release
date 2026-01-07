# Stripe Integration Guide

This guide covers setting up Stripe for Yaimbo license payments, including the Agency tier metered billing.

## Table of Contents

- [Prerequisites](#prerequisites)
- [Environment Variables](#environment-variables)
- [Creating Products and Prices](#creating-products-and-prices)
- [Agency Metered Billing Setup](#agency-metered-billing-setup)
- [Webhook Configuration](#webhook-configuration)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)

---

## Prerequisites

1. A Stripe account (https://stripe.com)
2. Access to the Stripe Dashboard
3. For production: Complete Stripe account activation

---

## Environment Variables

Configure these environment variables for the Yaimbo portal:

```bash
# Required
STRIPE_SECRET_KEY=sk_live_xxx        # or sk_test_xxx for testing
STRIPE_PUBLISHABLE_KEY=pk_live_xxx   # or pk_test_xxx for testing
STRIPE_WEBHOOK_SECRET=whsec_xxx      # From webhook endpoint setup

# Optional
STRIPE_PRICE_PERSONAL_MONTHLY=price_xxx
STRIPE_PRICE_PERSONAL_YEARLY=price_xxx
STRIPE_PRICE_PROFESSIONAL_MONTHLY=price_xxx
STRIPE_PRICE_PROFESSIONAL_YEARLY=price_xxx
STRIPE_PRICE_BUSINESS_MONTHLY=price_xxx
STRIPE_PRICE_BUSINESS_YEARLY=price_xxx
STRIPE_PRICE_AGENCY_MONTHLY=price_xxx   # Metered price
STRIPE_PRICE_AGENCY_YEARLY=price_xxx    # Metered price
```

---

## Creating Products and Prices

### Step 1: Create Products in Stripe Dashboard

Navigate to **Products** in the Stripe Dashboard and create the following products:

| Product Name | Description |
|--------------|-------------|
| Yaimbo Personal | For individual developers |
| Yaimbo Professional | For small teams needing automation |
| Yaimbo Business | For growing agencies |
| Yaimbo Agency | For web agencies and MSPs - pay per tenant |

### Step 2: Create Prices for Each Product

For each product (except Agency), create two prices:

#### Personal ($10/month or $99/year)

1. Click on the **Yaimbo Personal** product
2. Add a recurring price:
   - **Monthly**: $10.00 USD, billed monthly
   - **Yearly**: $99.00 USD, billed yearly
3. Note the price IDs (e.g., `price_1ABC...`)

#### Professional ($50/month or $499/year)

1. Click on the **Yaimbo Professional** product
2. Add a recurring price:
   - **Monthly**: $50.00 USD, billed monthly
   - **Yearly**: $499.00 USD, billed yearly

#### Business ($150/month or $1,499/year)

1. Click on the **Yaimbo Business** product
2. Add a recurring price:
   - **Monthly**: $150.00 USD, billed monthly
   - **Yearly**: $1,499.00 USD, billed yearly

---

## Agency Metered Billing Setup

The Agency tier uses **metered billing** where customers pay per tenant. Usage is reported via the Stripe Usage Records API.

### Step 1: Create the Agency Product

1. Go to **Products** → **Add product**
2. Name: `Yaimbo Agency`
3. Description: `Unlimited tenants - pay per tenant`

### Step 2: Create Metered Prices

For the Agency product, create **metered** prices:

#### Monthly Metered Price ($100/tenant/month)

1. Click **Add price**
2. Select **Recurring**
3. Configure:
   - **Price**: $100.00 USD
   - **Billing period**: Monthly
   - **Usage type**: **Metered** (important!)
   - **Charge for metered usage by**: **Maximum usage during period**
   - **Price model**: Per unit
4. Click **Add price**
5. Note the price ID (e.g., `price_agency_monthly_xxx`)

#### Yearly Metered Price ($1,000/tenant/year)

1. Click **Add price**
2. Select **Recurring**
3. Configure:
   - **Price**: $1,000.00 USD
   - **Billing period**: Yearly
   - **Usage type**: **Metered**
   - **Charge for metered usage by**: **Maximum usage during period**
   - **Price model**: Per unit
4. Click **Add price**
5. Note the price ID (e.g., `price_agency_yearly_xxx`)

### Understanding Metered Billing Aggregation

The **"Maximum usage during period"** aggregation means:
- Usage is reported throughout the billing period
- At the end of the period, the customer is billed for the **highest** tenant count reported
- This is ideal for tenant-based billing where we want to charge for peak usage

Alternative aggregation methods:
- **Sum**: Total of all usage records (not suitable for tenant counting)
- **Last during period**: Only the final reported value counts
- **Last ever**: Cumulative across all periods

### How Usage Reporting Works

1. **Phone-home reports**: fh-admin instances report metrics including `tenant_count`
2. **Portal receives report**: The `/api/phone-home` endpoint processes the report
3. **Usage reported to Stripe**: For Agency licenses, the portal calls Stripe's Usage Records API
4. **Monthly billing**: Stripe bills based on the maximum tenant count during the period

```
fh-admin instance                 Yaimbo Portal                    Stripe
      │                                │                              │
      │ POST /api/phone-home           │                              │
      │ {tenant_count: 15, ...}        │                              │
      ├───────────────────────────────►│                              │
      │                                │ POST /subscription_items/    │
      │                                │   {si_xxx}/usage_records     │
      │                                │ {quantity: 15, action: set}  │
      │                                ├─────────────────────────────►│
      │                                │                              │
      │                                │              200 OK          │
      │                                │◄─────────────────────────────┤
      │         200 OK                 │                              │
      │◄───────────────────────────────┤                              │
```

---

## Webhook Configuration

### Step 1: Create Webhook Endpoint

1. Go to **Developers** → **Webhooks**
2. Click **Add endpoint**
3. Configure:
   - **Endpoint URL**: `https://portal.yaimbo.example.com/api/webhooks/stripe`
   - **Events to send**: Select the following:
     - `checkout.session.completed`
     - `invoice.paid`
     - `invoice.payment_failed`
     - `customer.subscription.deleted`
     - `customer.subscription.updated`
4. Click **Add endpoint**
5. Copy the **Signing secret** (starts with `whsec_`)
6. Set as `STRIPE_WEBHOOK_SECRET` environment variable

### Webhook Events Explained

| Event | Trigger | Action |
|-------|---------|--------|
| `checkout.session.completed` | Customer completes checkout | Generate license, email to customer |
| `invoice.paid` | Subscription renewal | Extend license expiry |
| `invoice.payment_failed` | Payment fails | Send warning email |
| `customer.subscription.deleted` | Subscription cancelled | Mark license as expired |
| `customer.subscription.updated` | Subscription changed | Check for scheduled cancellation |

---

## Testing

### Test Mode

Use test mode credentials for development:

```bash
STRIPE_SECRET_KEY=sk_test_xxx
STRIPE_PUBLISHABLE_KEY=pk_test_xxx
```

### Test Card Numbers

| Card Number | Scenario |
|-------------|----------|
| 4242 4242 4242 4242 | Successful payment |
| 4000 0000 0000 0002 | Card declined |
| 4000 0000 0000 3220 | 3D Secure authentication |

Use any future expiry date and any 3-digit CVC.

### Testing Metered Billing

1. Create a test Agency subscription through checkout
2. Verify the subscription item ID is stored in the database:
   ```sql
   SELECT id, tier, stripe_subscription_id, stripe_subscription_item_id
   FROM licenses WHERE tier = 'agency';
   ```
3. Trigger a phone-home report with tenant_count:
   ```bash
   curl -X POST https://portal.yaimbo.example.com/api/phone-home \
     -H "Content-Type: application/json" \
     -d '{
       "license_key": "YOUR_LICENSE_KEY",
       "instance_id": "test-instance",
       "tenant_count": 5,
       "domain_count": 10
     }'
   ```
4. Check usage in Stripe Dashboard:
   - Go to **Customers** → Select customer → **Subscriptions**
   - Click on the subscription → **Usage**
   - Verify usage record shows 5 tenants

### Testing Webhooks Locally

Use the Stripe CLI for local webhook testing:

```bash
# Install Stripe CLI
brew install stripe/stripe-cli/stripe

# Login to Stripe
stripe login

# Forward webhooks to local server
stripe listen --forward-to localhost:8080/api/webhooks/stripe

# Note the webhook signing secret (whsec_xxx) and use it locally
```

---

## Troubleshooting

### Webhook Signature Verification Failed

**Symptom**: 400 error with "Invalid webhook signature"

**Solutions**:
1. Verify `STRIPE_WEBHOOK_SECRET` matches the signing secret in Dashboard
2. Ensure the raw request body is passed to verification (no JSON parsing beforehand)
3. Check the webhook endpoint URL is correct (no trailing slash issues)

### Subscription Item ID Not Stored

**Symptom**: Agency licenses have `stripe_subscription_item_id = NULL`

**Solutions**:
1. Check webhook logs for errors after checkout completion
2. Verify the subscription ID is being passed in checkout session
3. Manually fetch and update:
   ```bash
   # Get subscription items via Stripe CLI
   stripe subscriptions retrieve sub_xxx --expand items.data

   # Update in database
   UPDATE licenses
   SET stripe_subscription_item_id = 'si_xxx'
   WHERE stripe_subscription_id = 'sub_xxx';
   ```

### Usage Not Being Reported

**Symptom**: Stripe shows no usage records for Agency subscription

**Solutions**:
1. Verify phone-home is enabled in fh-admin
2. Check portal logs for "Agency usage reported" messages
3. Verify `tenant_count` is included in phone-home payload
4. Check Stripe API errors in portal logs
5. Ensure `stripe_subscription_item_id` is set on the license

### Incorrect Billing Amount

**Symptom**: Customer billed for wrong number of tenants

**Solutions**:
1. Check usage records in Stripe Dashboard
2. Verify aggregation method is "Maximum usage during period"
3. Review phone-home reports in database:
   ```sql
   SELECT * FROM instance_reports
   WHERE license_id = 'xxx'
   ORDER BY reported_at DESC;
   ```

---

## API Reference

### Checkout Session Metadata

When creating checkout sessions, include tier information in metadata:

```json
{
  "metadata": {
    "tier": "agency",
    "license_type": "monthly"
  }
}
```

### Usage Record API

The portal uses Stripe's Usage Records API:

```
POST /v1/subscription_items/{subscription_item_id}/usage_records
```

Parameters:
- `quantity`: Number of tenants
- `action`: `set` (replace current value) or `increment` (add to existing)
- `timestamp`: Optional Unix timestamp

---

## Price ID Reference

After creating products and prices, document the IDs here:

| Tier | Billing | Price ID |
|------|---------|----------|
| Personal | Monthly | `price_xxx` |
| Personal | Yearly | `price_xxx` |
| Professional | Monthly | `price_xxx` |
| Professional | Yearly | `price_xxx` |
| Business | Monthly | `price_xxx` |
| Business | Yearly | `price_xxx` |
| Agency | Monthly (metered) | `price_xxx` |
| Agency | Yearly (metered) | `price_xxx` |

---

## Security Considerations

1. **Never expose secret keys**: Only use `STRIPE_PUBLISHABLE_KEY` in client-side code
2. **Always verify webhooks**: Use the signing secret to verify webhook authenticity
3. **Use HTTPS**: All Stripe communication must be over HTTPS
4. **PCI Compliance**: Use Stripe Checkout or Elements to avoid handling card data directly
5. **Idempotency**: Webhook handlers should be idempotent (handle duplicate events gracefully)
