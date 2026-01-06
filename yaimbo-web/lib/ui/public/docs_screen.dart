import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

import '../widgets/public_layout.dart';

class DocsScreen extends StatelessWidget {
  const DocsScreen({super.key});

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
                  Text(
                    'Documentation',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Everything you need to get started with Yaimbo',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white.withOpacity(0.9),
                    ),
                  ),
                ],
              ),
            ),
            // Quick start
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
                    'Quick Start',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: '1. Deploy with Docker',
                    content: '''
```bash
# Pull and run the all-in-one container
docker run -d \\
  --name yaimbo \\
  -p 80:80 -p 443:443 \\
  -v yaimbo-data:/data \\
  -e REDIS_PASSWORD=your-secure-password \\
  yaimbo/all-in-one:latest
```
''',
                  ),
                  _buildDocSection(
                    context,
                    title: '2. Access the Admin Dashboard',
                    content: '''
Open your browser and navigate to `http://your-server/_admin/`

The first-run setup wizard will guide you through:
- Setting a super-admin password
- Creating your first tenant
- Adding domains and routes
''',
                  ),
                  _buildDocSection(
                    context,
                    title: '3. Configure DNS',
                    content: '''
Point your domains to your Yaimbo server:

```
A     example.com       → your-server-ip
A     api.example.com   → your-server-ip
CNAME www.example.com   → example.com
```

Yaimbo handles routing based on the Host header.
''',
                  ),
                  _buildDocSection(
                    context,
                    title: '4. Add Routes',
                    content: '''
In the admin dashboard, create routes to map domains to your backends:

- **Host**: `api.example.com`
- **Path Prefix**: `/`
- **Upstream**: `http://your-api-server:8080`

Enable health checks for automatic failover.
''',
                  ),
                  const SizedBox(height: 48),
                  Text(
                    'Docker Compose (Production)',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildDocSection(
                    context,
                    title: 'Multi-Container Setup',
                    content: '''
```yaml
# docker-compose.yml
version: '3.8'
services:
  redis:
    image: redis:7-alpine
    command: redis-server --requirepass \${REDIS_PASSWORD}
    volumes:
      - redis-data:/data

  proxy:
    image: yaimbo/proxy:latest
    ports:
      - "80:80"
      - "443:443"
    environment:
      - REDIS_URL=redis://:password@redis:6379
    depends_on:
      - redis

  admin:
    image: yaimbo/admin:latest
    ports:
      - "8888:8888"
    environment:
      - REDIS_URL=redis://:password@redis:6379
    depends_on:
      - redis

volumes:
  redis-data:
```
''',
                  ),
                ],
              ),
            ),
            // Documentation links
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: isWide ? 80 : 24,
                vertical: 60,
              ),
              color: theme.colorScheme.surfaceContainerHighest,
              child: Column(
                children: [
                  Text(
                    'More Resources',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Wrap(
                    spacing: 24,
                    runSpacing: 24,
                    alignment: WrapAlignment.center,
                    children: [
                      _buildResourceCard(
                        context,
                        icon: Icons.book,
                        title: 'API Reference',
                        description: 'Complete REST API documentation',
                      ),
                      _buildResourceCard(
                        context,
                        icon: Icons.storage,
                        title: 'Redis Schema',
                        description: 'Data model and key reference',
                      ),
                      _buildResourceCard(
                        context,
                        icon: Icons.code,
                        title: 'GitHub',
                        description: 'Source code and issue tracker',
                      ),
                    ],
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
      margin: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResourceCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
  }) {
    final theme = Theme.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth > 800;

    return Container(
      width: isWide ? 280 : double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outline.withOpacity(0.2)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.7),
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
