import 'package:flutter/material.dart';
import '../../config/theme.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/glass_panel.dart';
import 'legal_widgets.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy Policy')),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.contentMaxWidth(context),
            ),
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: Responsive.horizontalPadding(context),
                vertical: 20,
              ),
              physics: Responsive.scrollPhysics(context),
              children: [
                FadeSlideIn(
                  child: legalHero(
                    context,
                    icon: Icons.privacy_tip_rounded,
                    title: 'Privacy Policy',
                    subtitle: 'SmartShelfKart App',
                    meta: const [
                      'Effective Date: February 19, 2026',
                      'Last Updated: December 24, 2026',
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FadeSlideIn(
                  index: 1,
                  child: GlassPanel(
                    useContentVariant: true,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        legalSection('1. Introduction'),
                        legalBody(
                          context,
                          'Welcome to SmartShelfKart ("we", "our", "us"). We respect your '
                          'privacy and are committed to protecting your personal data. This '
                          'Privacy Policy explains how we collect, use, and safeguard your '
                          'information when you use our mobile and web application.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('2. Information We Collect'),
                        legalSubSection(context, 'Account Information'),
                        legalBulletList(context, const [
                          'Email address - Used for account creation and authentication',
                          'Display name - Used to personalize your experience',
                          'Password - Securely hashed, never stored in plain text',
                        ]),
                        legalSubSection(context, 'SmartShelfKart Data'),
                        legalBulletList(context, const [
                          'Product names, categories, descriptions, and quantities',
                          'Stock transaction records (stock in, stock out, damage reports, transfers)',
                          'Names of the places where you keep stock, such as a shop, godown or shelf. The app does not use your GPS location',
                          'Customer and supplier details you save, such as name, phone number, address and GSTIN, with their bills and payments',
                        ]),
                        legalSubSection(
                          context,
                          'Automatically Collected Data',
                        ),
                        legalBulletList(context, const [
                          'Device type, browser, and operating system',
                          'Basic server request logs and operational error/performance telemetry when enabled',
                        ]),
                        legalSubSection(context, 'Optional AI Feature Inputs'),
                        legalBulletList(context, const [
                          'Questions you type or say to the optional Nova AI assistant. When you speak, the speech service of your phone or browser turns your voice into text',
                          'Supplier-bill images or PDFs you upload for optional automated bill extraction',
                          'Shelf photos, pictures taken from shop videos on your device, and what you say while filming, when you use "Add products by video". They are used only to suggest products and are not stored by SmartShelfKart',
                        ]),
                        const SizedBox(height: 20),
                        legalSection('3. How We Use Your Information'),
                        legalBulletList(context, const [
                          'To provide and maintain the SmartShelfKart service',
                          'To authenticate your identity and secure your account',
                          'To store and manage your inventory data',
                          'To improve app performance and user experience',
                          'To send important service-related notifications',
                        ]),
                        const SizedBox(height: 20),
                        legalSection('4. Data Storage and Security'),
                        legalBody(
                          context,
                          'Your data is stored securely using Google Firebase and Google Cloud '
                          'services (including the asia-south1 Mumbai region for backups and '
                          'backend hosting):',
                        ),
                        legalBulletList(context, const [
                          'Firebase Authentication - For secure login management',
                          'Cloud Firestore - For inventory and billing data storage',
                          'Google Cloud Storage and Cloud Run - For encrypted backup exports and backend API hosting',
                          'Google Gemini / Vertex AI - For processing optional Nova AI questions, uploaded supplier-bill images or PDFs, and shelf photos and voice when you use AI features',
                          'Google Cloud Text-to-Speech - For reading Nova answers aloud when the natural voice is on',
                          'Optional observability telemetry - Operational traces and metrics may be exported to an OpenTelemetry-compatible backend (business identifiers are hashed)',
                        ]),
                        legalBody(
                          context,
                          'All data is encrypted in transit using TLS/SSL. Google Cloud and '
                          'Firebase maintain SOC 1, SOC 2, and SOC 3 compliance.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('5. Data Sharing'),
                        legalBody(
                          context,
                          'We do not sell or trade your personal data. Your inventory data is '
                          'private and only accessible to you, authorized users within your '
                          'business, and the cloud infrastructure and AI sub-processors listed '
                          'above strictly as needed to operate SmartShelfKart and features you '
                          'choose to use.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('6. Your Rights'),
                        legalBody(context, 'You have the right to:'),
                        legalBulletList(context, const [
                          'Access your personal data at any time through the app',
                          'Export your data using the built-in export feature',
                          'Request deletion of your account and all associated data',
                          'Update or correct your personal information',
                        ]),
                        const SizedBox(height: 20),
                        legalSection('7. Data Retention'),
                        legalBody(
                          context,
                          'We retain your data as long as your account is active. When you '
                          'delete your account, active operational data is removed promptly. '
                          'Point-in-time recovery history expires within 7 days, daily managed '
                          'Firestore backups roll off automatically over up to 14 weeks, and '
                          'weekly encrypted Coldline archives are retained for up to 8 years '
                          '(2,920 days) where Indian GST statutory ledger retention applies '
                          'before automatic deletion.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('8. Children\'s Privacy'),
                        legalBody(
                          context,
                          'SmartShelfKart is not intended for children under the age of 13. '
                          'We do not knowingly collect personal information from children under 13.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('9. Changes to This Policy'),
                        legalBody(
                          context,
                          'We may update this Privacy Policy from time to time. We will '
                          'notify you of any changes by posting the new Privacy Policy on '
                          'this page and updating the "Last Updated" date.',
                        ),
                        const SizedBox(height: 20),
                        legalSection('10. Contact Us'),
                        legalBody(
                          context,
                          'If you have any questions about this Privacy Policy, please contact us at:',
                        ),
                        legalBody(context, 'Email: support@smartshelfkart.com'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FadeSlideIn(index: 2, child: legalFooter(context)),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
