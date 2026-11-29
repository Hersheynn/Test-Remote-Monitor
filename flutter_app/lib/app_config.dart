class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ldcutxpmfcpkyxxqdvfg.supabase.co',
  );
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_GtPTS-ZpMqWoCTdQCBxsXg_CwFvIPjh',
  );

  static const turnUrl = String.fromEnvironment('TURN_URL');
  static const turnUsername = String.fromEnvironment('TURN_USERNAME');
  static const turnCredential = String.fromEnvironment('TURN_CREDENTIAL');

  static List<Map<String, dynamic>> get iceServers => [
    {'urls': 'stun:stun.l.google.com:19302'},
    if (turnUrl.isNotEmpty)
      {'urls': turnUrl, 'username': turnUsername, 'credential': turnCredential},
  ];
}
