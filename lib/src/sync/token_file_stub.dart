/// Web stand-in for token_file.dart (Windows DPAPI). Never used on the web: web sign-in
/// doesn't keep a refresh token.
class TokenFile {
  TokenFile(this.path);
  factory TokenFile.standard() => TokenFile('');
  final String path;
  Future<String?> read() async => null;
  Future<void> write(String secret) async {}
  Future<void> delete() async {}
}
