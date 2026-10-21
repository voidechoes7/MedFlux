abstract final class CloudConfig {
  // Supply these at build time from your NEW Supabase project.
  // Keep administrator/service-role credentials on a trusted server only.
  static const supabaseUrl = String.fromEnvironment(
    'COMMERCIAL_SUPABASE_URL',
    defaultValue: 'https://qxmoeeghcjgklwrnnwtp.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'COMMERCIAL_SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_9b-SdxuXMgodvY5-1V4yQg_yCAIRJAP',
  );
}
