import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class DomainsDocsScreen extends StatelessWidget {
  const DomainsDocsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return PublicLayout(
      child: SingleChildScrollView(
        child: Column(
          children: [
            // Header
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.primary,
              child: Column(
                children: [
                  // Breadcrumb
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => context.go('/docs'),
                        child: Text(
                          'Documentation',
                          style: TextStyle(color: Colors.white.withAlpha(200)),
                        ),
                      ),
                      Icon(Icons.chevron_right, color: Colors.white.withAlpha(200)),
                      Text(
                        'Domains & TLS',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Domains & TLS',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Domain registration, DNS verification, and certificate management',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                  ),
                ],
              ),
            ),

            // Domain Registration
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Domain Registration',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each domain can only be registered to one tenant, ensuring unique ownership.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Registration Flow',
                    content: '''
```
1. Tenant requests domain registration
            │
            ▼
2. Check domain availability
   - fh:domain:{domain} must not exist
            │
            ▼
3. Register domain atomically
   - SET fh:domain:{domain} {tenant_id} NX
   - SADD fh:tenant:{id}:domains {domain}
            │
            ▼
4. Domain pending verification
   - Traffic will not route until verified
   - (or verification can be skipped for internal use)
```

**Domain Format Rules:**
- Must be a valid hostname
- Case-insensitive (stored lowercase)
- Cannot be an IP address
- Cannot contain wildcards (routes use wildcards, domains don't)
''',
                  ),
                ],
              ),
            ),

            // DNS Verification
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DNS Verification',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Verify domain ownership by adding a DNS record.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Verification Methods',
                    content: '''
**Option 1: CNAME Verification (Recommended)**

Add a CNAME record to prove ownership:

```
_yaimbo-verify.example.com  CNAME  {token}.verify.yaimbo.example.com
```

The token is generated when verification is initiated and expires after 24 hours.

**Option 2: A Record Verification**

Point the domain directly to Yaimbo:

```
example.com  A  {yaimbo-server-ip}
```

This method verifies by checking that the domain resolves to your Yaimbo instance.
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Verification Process',
                    content: '''
```
1. Initiate verification
   - Generate unique token
   - Store at fh:domain:{domain}:verify:token
   - Token expires in 24 hours
            │
            ▼
2. Add DNS record
   - CNAME or A record as instructed
   - Allow time for DNS propagation
            │
            ▼
3. Check verification status
   - Query DNS via Google DNS-over-HTTPS
   - Verify record matches expected value
            │
            ▼
4. Mark as verified
   - SADD fh:tenant:{id}:domains:verified {domain}
   - SET fh:domain:{domain}:verified_at {timestamp}
   - Domain now active for routing
```
''',
                  ),
                ],
              ),
            ),

            // TLS Management
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TLS Certificate Management',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo supports automatic certificates via ACME (Let\'s Encrypt) and manual certificate upload.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'TLS Modes',
                    content: '''
| Mode | Description | Use Case |
|------|-------------|----------|
| **Off** | No TLS termination | Behind Cloudflare Flexible |
| **ACME** | Automatic Let's Encrypt | Standard production |
| **Custom** | Manual certificate upload | Enterprise, EV certs |

**Note:** If using Cloudflare or another edge proxy that terminates TLS, you may not need Yaimbo to handle certificates.
''',
                  ),
                ],
              ),
            ),

            // ACME
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Automatic Certificates (ACME)',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'How ACME Works',
                    content: '''
```
1. Request certificate
   - Provide email for notifications
   - Choose production or staging
            │
            ▼
2. HTTP-01 Challenge
   - ACME server requests:
     http://{domain}/.well-known/acme-challenge/{token}
   - Yaimbo responds with proof
            │
            ▼
3. Certificate Issued
   - Stored in Redis encrypted
   - Loaded into TLS context
   - Auto-renewal 30 days before expiry
            │
            ▼
4. Certificate Active
   - Status: "active"
   - Expiry tracked
   - Renewal scheduled
```

**ACME Requirements:**
- Domain must be publicly accessible on port 80
- DNS must resolve to Yaimbo server
- Email required for expiry notifications
''',
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Certificate Storage',
                    content: '''
Certificates are stored in Redis:

| Key | Content |
|-----|---------|
| `fh:domain:{domain}:tls:mode` | "off", "acme", or "custom" |
| `fh:domain:{domain}:tls:status` | "pending", "active", "expired", "error" |
| `fh:domain:{domain}:tls:cert` | PEM certificate (base64) |
| `fh:domain:{domain}:tls:key` | PEM private key (base64) |
| `fh:domain:{domain}:tls:chain` | Certificate chain (optional) |
| `fh:domain:{domain}:tls:expires_at` | Expiry timestamp |
| `fh:domain:{domain}:tls:issuer` | Certificate issuer |
''',
                  ),
                ],
              ),
            ),

            // Custom Certificates
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Custom Certificates',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Uploading Custom Certificates',
                    content: '''
Upload your own certificates for:
- Extended Validation (EV) certificates
- Wildcard certificates
- Certificates from specific CAs
- Internal/private CAs

**Required Files:**
1. **Certificate** (PEM format)
   - Your domain certificate

2. **Private Key** (PEM format)
   - Unencrypted private key

3. **Certificate Chain** (optional)
   - Intermediate certificates

**Upload via Dashboard:**
1. Go to Domains → Select domain → TLS
2. Set mode to "Custom"
3. Upload certificate files
4. Verify certificate is valid

**Certificate Validation:**
- Must be valid PEM format
- Key must match certificate
- Certificate must cover the domain
- Expiry date is extracted and tracked
''',
                  ),
                ],
              ),
            ),

            // Domain Transfer
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Domain Transfer',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Domains can be transferred between tenants by super-admins.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildDocSection(
                    context,
                    title: 'Transfer Process',
                    content: '''
```
1. Super-admin initiates transfer
   - From tenant: "acme"
   - To tenant: "newco"
   - Domain: "api.acme.com"
            │
            ▼
2. Update domain ownership
   - SET fh:domain:api.acme.com "newco"
   - SREM fh:tenant:acme:domains api.acme.com
   - SADD fh:tenant:newco:domains api.acme.com
            │
            ▼
3. Transfer verification status
   - Move from acme:domains:verified to newco:domains:verified
            │
            ▼
4. Notify via pub/sub
   - {"action":"domain_changed","domain":"api.acme.com"}
            │
            ▼
5. Routes using domain must be updated
   - Old tenant's routes with this host no longer match
   - New tenant can create routes for this domain
```

**Important:** TLS certificates remain with the domain during transfer.
''',
                  ),
                ],
              ),
            ),

            // Navigation
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 40,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: () => context.go('/docs/routes'),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Routes & Load Balancing'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/docs/metrics'),
                    icon: const Text('Metrics & Monitoring'),
                    label: const Icon(Icons.arrow_forward),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDocSection(
    BuildContext context, {
    required String title,
    required String content,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
          ],
          MarkdownBody(
            data: content.trim(),
            selectable: true,
            styleSheet: MarkdownStyleSheet(
              p: theme.textTheme.bodyMedium,
              code: GoogleFonts.robotoMono(
                fontSize: 14,
                height: 1.5,
              ),
              codeblockDecoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              codeblockPadding: const EdgeInsets.all(16),
              listBullet: theme.textTheme.bodyMedium,
              strong: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              tableHead: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
              tableBody: theme.textTheme.bodyMedium,
              tableBorder: TableBorder.all(
                color: theme.colorScheme.outline.withAlpha(50),
              ),
              tableCellsPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ],
      ),
    );
  }
}
