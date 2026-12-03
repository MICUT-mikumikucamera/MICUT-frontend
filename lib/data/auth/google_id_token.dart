import 'package:google_sign_in/google_sign_in.dart';

import 'api_auth_gateway.dart';

/// 구글 클라우드 콘솔(MiCut 프로젝트)의 **웹** 클라이언트 ID.
/// 서버는 ID 토큰의 `aud` 가 이 값인지 확인한다. 비밀값이 아니라서 코드에 둔다.
///
/// 안드로이드 클라이언트 ID 는 코드에 넣지 않는다. 구글이 패키지 이름
/// (`com.micut.micut`)과 APK 서명 SHA-1 로 앱을 알아본다. 다른 PC 에서 빌드한
/// APK 는 그 PC 의 SHA-1 을 콘솔에 등록해야 로그인된다 (안 하면 에러 10).
const String kGoogleServerClientId = String.fromEnvironment(
  'GOOGLE_SERVER_CLIENT_ID',
  defaultValue:
      '142599108745-lrugd9smqg2g7mtdis7retfi7surrur7.apps.googleusercontent.com',
);

class GoogleSignInIdTokenSource implements GoogleIdTokenSource {
  GoogleSignInIdTokenSource({this.serverClientId = kGoogleServerClientId});

  final String serverClientId;
  Future<void>? _init;

  Future<void> _ready() =>
      _init ??= GoogleSignIn.instance.initialize(serverClientId: serverClientId);

  @override
  Future<String> idToken() async {
    final GoogleSignInAccount account;
    try {
      await _ready();
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const SignInCanceled();
      }
      throw GoogleSignInFailed(e.code.name, e.description);
    }
    final token = account.authentication.idToken;
    if (token == null) {
      throw StateError('구글 ID 토큰을 받지 못했어요. serverClientId 를 확인하세요.');
    }
    return token;
  }

  @override
  Future<void> signOut() async {
    await _ready();
    await GoogleSignIn.instance.signOut();
  }
}
