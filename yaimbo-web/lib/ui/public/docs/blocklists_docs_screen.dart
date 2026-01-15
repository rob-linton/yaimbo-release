import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/public_layout.dart';

class BlocklistsDocsScreen extends StatelessWidget {
  const BlocklistsDocsScreen({super.key});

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
                        'IP Blocklists',
                        style: TextStyle(color: Colors.white.withAlpha(200)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'IP Blocklists',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Comprehensive IP blocking with GeoIP, CIDR, and advanced pattern matching',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withAlpha(230),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),

            // Overview Stats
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
                    'Block Rule Types',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Yaimbo supports six different types of blocking rules, from simple IP addresses '
                    'to complex pattern-based blocking. All rules persist across restarts.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildStatCard(context, '6', 'Rule Types', 'IP to headers')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, '200+', 'Countries', 'GeoIP blocking')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'CIDR', 'Ranges', 'Subnet blocking')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildStatCard(context, 'ASN', 'Support', 'Network blocking')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, '6', 'Rule Types', 'IP to headers')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, '200+', 'Countries', 'GeoIP')),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: _buildStatCard(context, 'CIDR', 'Ranges', 'Subnets')),
                            const SizedBox(width: 16),
                            Expanded(child: _buildStatCard(context, 'ASN', 'Support', 'Networks')),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),

            // Rule Types Section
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
                    'Supported Rule Types',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Each rule type serves a specific blocking purpose, from granular single IP blocks '
                    'to broad geographic or network-based restrictions.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildRuleTypesGrid(context, isWide),
                ],
              ),
            ),

            // GeoIP Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.blue.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.public, color: Colors.blue, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'MaxMind GeoIP Integration',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Geographic and network intelligence for advanced blocking',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface.withAlpha(180),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildGeoIpFeatureCard(
                            context,
                            icon: Icons.flag,
                            title: 'Country Database',
                            items: [
                              'Block entire countries by ISO code',
                              'Common blocks: CN, RU, KP, IR',
                              'Over 200 countries supported',
                              'IPv4 and IPv6 support',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildGeoIpFeatureCard(
                            context,
                            icon: Icons.cloud,
                            title: 'ASN Database',
                            items: [
                              'Block by network provider',
                              'Cloud hosting (AWS, GCP, Azure)',
                              'VPN and proxy providers',
                              'Data center networks',
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildGeoIpFeatureCard(
                            context,
                            icon: Icons.settings,
                            title: 'Database Management',
                            items: [
                              'Free GeoLite2 databases',
                              'Automatic download from MaxMind',
                              'Redis-backed for high performance',
                              'ZSET-based range lookups',
                            ],
                          ),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildGeoIpFeatureCard(
                          context,
                          icon: Icons.flag,
                          title: 'Country Database',
                          items: [
                            'Block entire countries by ISO code',
                            'Common blocks: CN, RU, KP, IR',
                            'Over 200 countries supported',
                            'IPv4 and IPv6 support',
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildGeoIpFeatureCard(
                          context,
                          icon: Icons.cloud,
                          title: 'ASN Database',
                          items: [
                            'Block by network provider',
                            'Cloud hosting (AWS, GCP, Azure)',
                            'VPN and proxy providers',
                            'Data center networks',
                          ],
                        ),
                        const SizedBox(height: 24),
                        _buildGeoIpFeatureCard(
                          context,
                          icon: Icons.settings,
                          title: 'Database Management',
                          items: [
                            'Free GeoLite2 databases',
                            'Automatic download from MaxMind',
                            'Redis-backed for high performance',
                            'ZSET-based range lookups',
                          ],
                        ),
                      ],
                    ),
                  const SizedBox(height: 32),
                  _buildGeoIpSetupCard(context, isWide),
                ],
              ),
            ),

            // CIDR Section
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
                    'CIDR Range Blocking',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Block entire IP ranges using CIDR notation. Supports both IPv4 and IPv6 ranges '
                    'with automatic network address validation.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildCidrExamples(context, isWide),
                ],
              ),
            ),

            // Global Whitelist Section
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.withAlpha(25),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.verified_user, color: Colors.green, size: 28),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Global Whitelist',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Trusted IPs that bypass ALL security checks',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurface.withAlpha(180),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: _buildWhitelistCard(context),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: _buildWhitelistUseCases(context),
                        ),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildWhitelistCard(context),
                        const SizedBox(height: 24),
                        _buildWhitelistUseCases(context),
                      ],
                    ),
                ],
              ),
            ),

            // Advanced Patterns Section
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
                    'Advanced Pattern Blocking',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Beyond IP-based blocking, Yaimbo supports pattern matching on User-Agent strings '
                    'and HTTP headers for granular request filtering.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _buildPatternCard(context, 'User-Agent Patterns', Icons.smart_toy, Colors.amber, [
                          'Block by user agent substring',
                          'Support for wildcards',
                          'Common bot signatures',
                          'Regex pattern matching',
                        ])),
                        const SizedBox(width: 24),
                        Expanded(child: _buildPatternCard(context, 'Header Patterns', Icons.code, Colors.cyan, [
                          'Missing header detection',
                          'Header value matching',
                          'Contains/equals/regex modes',
                          'Custom header blocking',
                        ])),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildPatternCard(context, 'User-Agent Patterns', Icons.smart_toy, Colors.amber, [
                          'Block by user agent substring',
                          'Support for wildcards',
                          'Common bot signatures',
                          'Regex pattern matching',
                        ]),
                        const SizedBox(height: 24),
                        _buildPatternCard(context, 'Header Patterns', Icons.code, Colors.cyan, [
                          'Missing header detection',
                          'Header value matching',
                          'Contains/equals/regex modes',
                          'Custom header blocking',
                        ]),
                      ],
                    ),
                  const SizedBox(height: 32),
                  _buildHeaderConditionsTable(context),
                ],
              ),
            ),

            // Redis Keys Section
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
                    'Redis Storage',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Block rules and whitelist entries are stored in Redis for persistence and multi-instance support.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 32),
                  _buildRedisKeysTable(context),
                ],
              ),
            ),

            // Related Docs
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
                    'Related Documentation',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  if (isWide)
                    Row(
                      children: [
                        Expanded(child: _buildRelatedDocCard(context, 'Bot Protection', '/docs/bot',
                          'Signature-based bot detection with auto-blocking')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'Connection Management', '/docs/connections',
                          'Real-time per-IP behavioral profiling')),
                        const SizedBox(width: 16),
                        Expanded(child: _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and adaptive blocking')),
                      ],
                    )
                  else
                    Column(
                      children: [
                        _buildRelatedDocCard(context, 'Bot Protection', '/docs/bot',
                          'Signature-based bot detection with auto-blocking'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'Connection Management', '/docs/connections',
                          'Real-time per-IP behavioral profiling'),
                        const SizedBox(height: 16),
                        _buildRelatedDocCard(context, 'DoS Protection', '/docs/dos',
                          'Rate limiting and adaptive blocking'),
                      ],
                    ),
                ],
              ),
            ),

            const SizedBox(height: 60),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(BuildContext context, String value, String label, String sublabel) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 4),
          Text(label, style: theme.textTheme.titleMedium),
          Text(sublabel, style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(150),
          )),
        ],
      ),
    );
  }

  Widget _buildRuleTypesGrid(BuildContext context, bool isWide) {
    final ruleTypes = [
      _RuleTypeInfo('IP Address', Icons.pin_drop, Colors.red,
        'Block individual IP addresses (IPv4 or IPv6)', '192.168.1.100'),
      _RuleTypeInfo('CIDR Range', Icons.lan, Colors.orange,
        'Block entire IP ranges using subnet notation', '10.0.0.0/8'),
      _RuleTypeInfo('Country', Icons.public, Colors.blue,
        'Block by country using ISO 3166-1 codes', 'CN, RU, KP'),
      _RuleTypeInfo('ASN', Icons.cloud, Colors.purple,
        'Block by Autonomous System Number', 'AS14061'),
      _RuleTypeInfo('User-Agent', Icons.smart_toy, Colors.amber,
        'Block by User-Agent string pattern', '*bot*'),
      _RuleTypeInfo('Header', Icons.code, Colors.cyan,
        'Block by HTTP header conditions', 'X-Custom: value'),
    ];

    if (isWide) {
      return Wrap(
        spacing: 16,
        runSpacing: 16,
        children: ruleTypes.map((r) => SizedBox(
          width: (MediaQuery.of(context).size.width - 160 - 32) / 3,
          child: _buildRuleTypeCard(context, r),
        )).toList(),
      );
    }

    return Column(
      children: ruleTypes.map((r) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: _buildRuleTypeCard(context, r),
      )).toList(),
    );
  }

  Widget _buildRuleTypeCard(BuildContext context, _RuleTypeInfo info) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: info.color.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: info.color.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(info.icon, color: info.color, size: 20),
              ),
              const SizedBox(width: 12),
              Text(info.name, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 12),
          Text(info.description, style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurface.withAlpha(180),
          )),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              'Example: ${info.example}',
              style: GoogleFonts.robotoMono(
                fontSize: 12,
                color: theme.colorScheme.onSurface.withAlpha(180),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeoIpFeatureCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required List<String> items,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text(title, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(Icons.check_circle, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(item)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildGeoIpSetupCard(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withAlpha(15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.primary.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Text('GeoIP Setup', style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.primary,
              )),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'To enable country and ASN blocking, you need a free MaxMind GeoLite2 license:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSetupStep(context, '1', 'Create a free account at maxmind.com'),
                _buildSetupStep(context, '2', 'Generate a license key in your account settings'),
                _buildSetupStep(context, '3', 'Enter credentials in Settings > Global Settings > GeoIP'),
                _buildSetupStep(context, '4', 'Click "Download Databases" to fetch the data'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSetupStep(BuildContext context, String number, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: Text(
                number,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }

  Widget _buildCidrExamples(BuildContext context, bool isWide) {
    final theme = Theme.of(context);
    final examples = [
      ('10.0.0.0/8', '16.7M addresses', 'Class A private network'),
      ('172.16.0.0/12', '1M addresses', 'Class B private range'),
      ('192.168.0.0/16', '65,536 addresses', 'Class C private network'),
      ('203.0.113.0/24', '256 addresses', 'Documentation range'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 2, child: Text('CIDR Notation', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 2, child: Text('Coverage', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 3, child: Text('Description', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...examples.map((e) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(
                color: theme.colorScheme.outline.withAlpha(30),
              )),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(e.$1, style: GoogleFonts.robotoMono(fontSize: 13)),
                ),
                Expanded(flex: 2, child: Text(e.$2)),
                Expanded(flex: 3, child: Text(e.$3, style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                ))),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildWhitelistCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bypass All Security', style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 16),
          Text(
            'Whitelisted IPs and CIDR ranges bypass ALL security checks:',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          _buildBypassItem(context, Icons.block, 'IP Blocklist', Colors.red),
          _buildBypassItem(context, Icons.smart_toy, 'Bot Protection', Colors.orange),
          _buildBypassItem(context, Icons.shield, 'WAF/OWASP CRS', Colors.blue),
          _buildBypassItem(context, Icons.flash_on, 'DoS Protection', Colors.purple),
          _buildBypassItem(context, Icons.warning, 'Auto-Block Rules', Colors.amber),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.amber.withAlpha(25),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.amber.withAlpha(100)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber, color: Colors.amber, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Use with caution! Whitelisted IPs have unrestricted access.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.amber.shade700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBypassItem(BuildContext context, IconData icon, String label, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 12),
          Text(label),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.green.withAlpha(30),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text('BYPASSED', style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.green,
            )),
          ),
        ],
      ),
    );
  }

  Widget _buildWhitelistUseCases(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Common Use Cases', style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          )),
          const SizedBox(height: 16),
          _buildUseCaseItem(context, 'Office IPs', 'Allow team access without security friction'),
          _buildUseCaseItem(context, 'CI/CD Servers', 'Deployment pipelines that trigger webhooks'),
          _buildUseCaseItem(context, 'Monitoring Tools', 'Health check services like Pingdom'),
          _buildUseCaseItem(context, 'Partner APIs', 'Trusted third-party integrations'),
          _buildUseCaseItem(context, 'Load Balancers', 'Internal infrastructure IPs'),
        ],
      ),
    );
  }

  Widget _buildUseCaseItem(BuildContext context, String title, String description) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(description, style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withAlpha(180),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPatternCard(BuildContext context, String title, IconData icon, Color color, List<String> items) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withAlpha(25),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Text(title, style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              )),
            ],
          ),
          const SizedBox(height: 16),
          ...items.map((item) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(Icons.arrow_right, size: 16, color: color),
                const SizedBox(width: 8),
                Expanded(child: Text(item)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildHeaderConditionsTable(BuildContext context) {
    final theme = Theme.of(context);
    final conditions = [
      ('Missing', 'Header must not exist', 'X-Real-IP'),
      ('Present', 'Header must exist', 'Authorization'),
      ('Equals', 'Exact value match', 'X-API-Key: bad'),
      ('Contains', 'Value contains text', 'User-Agent: *curl*'),
      ('Regex', 'Value matches pattern', r'X-ID: ^[0-9]+$'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Header Condition Types', style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            )),
          ),
          ...conditions.map((c) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(
                color: theme.colorScheme.outline.withAlpha(30),
              )),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 100,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.cyan.withAlpha(25),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(c.$1, style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: Colors.cyan.shade700,
                    )),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(child: Text(c.$2)),
                SizedBox(
                  width: 150,
                  child: Text(c.$3, style: GoogleFonts.robotoMono(
                    fontSize: 11,
                    color: theme.colorScheme.onSurface.withAlpha(150),
                  )),
                ),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildRedisKeysTable(BuildContext context) {
    final theme = Theme.of(context);
    final keys = [
      ('fh:tenant:{id}:blocklist', 'SET', 'Permanently blocked IPs'),
      ('fh:tenant:{id}:whitelist', 'SET', 'Whitelist entries (ip:X, cidr:X)'),
      ('fh:tenant:{id}:whitelist:metadata', 'HASH', 'Entry metadata (note, added_at)'),
      ('fh:geo:country:v4', 'ZSET', 'IPv4 country ranges'),
      ('fh:geo:asn:v4', 'ZSET', 'IPv4 ASN ranges'),
      ('fh:geo:settings', 'HASH', 'MaxMind credentials'),
    ];

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withAlpha(20),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
            ),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text('Key Pattern', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(child: Text('Type', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
                Expanded(flex: 2, child: Text('Description', style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ))),
              ],
            ),
          ),
          ...keys.map((k) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(
                color: theme.colorScheme.outline.withAlpha(30),
              )),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(k.$1, style: GoogleFonts.robotoMono(fontSize: 12)),
                ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(k.$2, style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    )),
                  ),
                ),
                Expanded(flex: 2, child: Text(k.$3, style: theme.textTheme.bodySmall)),
              ],
            ),
          )),
        ],
      ),
    );
  }

  Widget _buildRelatedDocCard(BuildContext context, String title, String path, String description) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => context.go(path),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outline.withAlpha(50)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  )),
                  const SizedBox(height: 8),
                  Text(description, style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurface.withAlpha(180),
                  )),
                ],
              ),
            ),
            Icon(Icons.arrow_forward, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}

class _RuleTypeInfo {
  final String name;
  final IconData icon;
  final Color color;
  final String description;
  final String example;

  _RuleTypeInfo(this.name, this.icon, this.color, this.description, this.example);
}
