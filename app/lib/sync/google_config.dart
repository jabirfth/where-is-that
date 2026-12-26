/// Google sign-in configuration for Drive sync.
///
/// The web OAuth client ID is passed as `serverClientId`, which Android
/// sign-in needs when no `google-services.json` is used. Client IDs are
/// public identifiers, not secrets; no client secret is used or stored.
/// See docs/analysis/2026-12-24-google-cloud-setup.md.
library;

const googleServerClientId =
    '690770027554-8tt58l98ktvlngqej2uu7n0iu4721kc6.apps.googleusercontent.com';
