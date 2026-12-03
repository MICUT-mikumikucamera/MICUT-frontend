import 'package:flutter/material.dart';
import '../auth/legal_preview_screen.dart';
import '../auth/auth_providers.dart';
import '../../app/router.dart';
import '../../core/widgets/micut_back_button.dart';
import '../../core/widgets/micut_icon.dart';

class LegalListScreen extends StatelessWidget {
  const LegalListScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            leading: const MiCutBackButton(), title: const Text('약관 및 개인정보')),
        body: ListView(children: [
          for (final entry in [
            ('이용약관', Routes.terms),
            ('개인정보 처리방침', Routes.privacy)
          ])
            ListTile(
                title: Text(entry.$1),
                subtitle: Text(AuthLegalLinks.validUrl(entry.$1 == '이용약관'
                            ? AuthLegalLinks.terms
                            : AuthLegalLinks.privacy) ==
                        null
                    ? '검토용 초안 · 2026.12.02'
                    : '게시된 문서'),
                trailing: const MiCutIcon(Icons.chevron_right),
                onTap: () => openLegalDocument(context, entry.$1)),
        ]),
      );
}
