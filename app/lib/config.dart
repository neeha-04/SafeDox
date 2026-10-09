/// Server the app talks to. Set at build time:
///   flutter build apk --release --dart-define=SERVER=https://your-app.onrender.com
/// (the GitHub workflow does this for you from the SAFEDOX_SERVER variable).
const String kDefaultServer = String.fromEnvironment('SERVER', defaultValue: '');

const int kMaxFileBytes = 15 * 1024 * 1024; // 15 MB per document
const List<String> kAllowedExt = ['pdf', 'doc', 'docx'];
const String kAppVersion = '1.0.0';
