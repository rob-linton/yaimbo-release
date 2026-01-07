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
                  Text(
                    'Registration Flow',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildRegistrationFlowDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Domain Format Rules',
                    content: '''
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
                  Text(
                    'Verification Process',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildVerificationProcessDiagram(context),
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
                  Text(
                    'How ACME Works',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildAcmeFlowDiagram(context),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'ACME Requirements',
                    content: '''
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
                  Text(
                    'Transfer Process',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildTransferProcessDiagram(context),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.withAlpha(50)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.blue.shade700, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'TLS certificates remain with the domain during transfer.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.blue.shade700,
                            ),
                          ),
                        ),
                      ],
                    ),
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

  Widget _buildRegistrationFlowDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildFlowStep(
            context,
            number: '1',
            title: 'Request Registration',
            description: 'Tenant requests domain registration',
            icon: Icons.add_circle_outline,
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '2',
            title: 'Check Availability',
            description: 'fh:domain:{domain} must not exist',
            icon: Icons.search,
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '3',
            title: 'Register Atomically',
            description: 'SET fh:domain:{domain} {tenant_id} NX',
            icon: Icons.lock_outline,
            color: Colors.purple,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '4',
            title: 'Pending Verification',
            description: 'Traffic will not route until verified',
            icon: Icons.hourglass_empty,
            color: Colors.amber,
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationProcessDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildFlowStep(
            context,
            number: '1',
            title: 'Initiate Verification',
            description: 'Generate token (24h expiry)',
            icon: Icons.generating_tokens,
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '2',
            title: 'Add DNS Record',
            description: 'CNAME or A record',
            icon: Icons.dns,
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '3',
            title: 'Check Status',
            description: 'Query via Google DNS-over-HTTPS',
            icon: Icons.fact_check,
            color: Colors.purple,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '4',
            title: 'Mark Verified',
            description: 'Domain active for routing',
            icon: Icons.verified,
            color: Colors.green,
          ),
        ],
      ),
    );
  }

  Widget _buildAcmeFlowDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildFlowStep(
            context,
            number: '1',
            title: 'Request Certificate',
            description: 'Provide email, choose environment',
            icon: Icons.mail_outline,
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '2',
            title: 'HTTP-01 Challenge',
            description: '/.well-known/acme-challenge/{token}',
            icon: Icons.security,
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '3',
            title: 'Certificate Issued',
            description: 'Stored encrypted, auto-renewal enabled',
            icon: Icons.workspace_premium,
            color: Colors.purple,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '4',
            title: 'Certificate Active',
            description: 'Expiry tracked, renewal scheduled',
            icon: Icons.check_circle,
            color: Colors.green,
          ),
        ],
      ),
    );
  }

  Widget _buildTransferProcessDiagram(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final boxColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
    final borderColor = theme.colorScheme.outline.withAlpha(50);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: boxColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          _buildFlowStep(
            context,
            number: '1',
            title: 'Initiate Transfer',
            description: 'Super-admin specifies from/to tenants',
            icon: Icons.admin_panel_settings,
            color: Colors.blue,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '2',
            title: 'Update Ownership',
            description: 'Atomic Redis operations',
            icon: Icons.swap_horiz,
            color: Colors.orange,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '3',
            title: 'Transfer Verification',
            description: 'Move verified status to new tenant',
            icon: Icons.verified_user,
            color: Colors.purple,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '4',
            title: 'Notify via Pub/Sub',
            description: 'domain_changed event published',
            icon: Icons.campaign,
            color: Colors.teal,
          ),
          _buildFlowArrow(context),
          _buildFlowStep(
            context,
            number: '5',
            title: 'Update Routes',
            description: 'New tenant can create routes',
            icon: Icons.route,
            color: Colors.green,
          ),
        ],
      ),
    );
  }

  Widget _buildFlowStep(
    BuildContext context, {
    required String number,
    required String title,
    required String description,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);

    return Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withAlpha(30),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Text(
              number,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Icon(icon, color: color, size: 24),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                description,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFlowArrow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 15, top: 8, bottom: 8),
      child: Row(
        children: [
          Container(
            width: 2,
            height: 24,
            color: Theme.of(context).colorScheme.outline.withAlpha(100),
          ),
        ],
      ),
    );
  }
}
