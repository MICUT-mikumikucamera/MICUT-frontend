import 'package:url_launcher/url_launcher.dart';
import 'auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/spacing.dart';
import '../../core/widgets/micut_back_button.dart';

/// Bundled drafts are readable offline; opening them does not record consent.
class LegalPreviewScreen extends StatefulWidget {
  const LegalPreviewScreen({super.key, required this.title});
  final String title;

  @override
  State<LegalPreviewScreen> createState() => _LegalPreviewScreenState();
}

class _LegalPreviewScreenState extends State<LegalPreviewScreen> {
  late Future<String> _document = _load();
  Future<String> _load() => rootBundle.loadString(
      'assets/legal/${widget.title == '이용약관' ? 'terms' : 'privacy'}.txt');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar:
            AppBar(leading: const MiCutBackButton(), title: Text(widget.title)),
        body: FutureBuilder<String>(
            future: _document,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: TextButton(
                  onPressed: () => setState(() => _document = _load()),
                  child: const Text('문서를 열지 못했어요. 다시 시도'),
                ));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final paragraphs =
                  snapshot.data!.trim().split(RegExp(r'\r?\n\s*\r?\n'));
              return SelectionArea(
                  child: ListView.builder(
                padding: EdgeInsets.fromLTRB(
                    Spacing.screenH,
                    Spacing.screenH,
                    Spacing.screenH,
                    Spacing.screenH + MediaQuery.paddingOf(context).bottom),
                itemCount: paragraphs.length,
                itemBuilder: (context, index) {
                  final paragraph = paragraphs[index];
                  final heading = paragraph.startsWith('#');
                  return Padding(
                    padding: EdgeInsets.only(
                        top: heading && index > 0 ? Spacing.lg : 0,
                        bottom: Spacing.lg),
                    child: Semantics(
                        header: heading,
                        child: Text(
                          paragraph.replaceFirst(RegExp(r'^#+\s*'), ''),
                          style: heading
                              ? Theme.of(context).textTheme.titleLarge
                              : Theme.of(context).textTheme.bodyMedium,
                        )),
                  );
                },
              ));
            }),
      );
}

Future<void> openLegalDocument(BuildContext context, String title) async {
  final address =
      title == '이용약관' ? AuthLegalLinks.terms : AuthLegalLinks.privacy;
  final uri = AuthLegalLinks.validUrl(address);
  if (uri == null) {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => LegalPreviewScreen(title: title)));
    return;
  }
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Do not silently substitute a draft for a configured published document.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('문서를 열지 못했어요. 연결을 확인하고 다시 시도해 주세요.')));
  }
}
