#pragma once

// Copy privately into the teammate's existing firmware configuration.
// Keep disabled until the migration is approved/applied and the device is provisioned.
#define SUPABASE_ENABLED false
#define PLANTCARE_LOCAL_GATEWAY_ENABLED false // Physical devices use direct verified HTTPS.
const char* SUPABASE_URL = "https://YOUR_PROJECT_REF.supabase.co";
// Existing firmware Bearer headers need the legacy public anon JWT, not sb_publishable_*.
const char* SUPABASE_ANON = "YOUR_LEGACY_PUBLIC_ANON_JWT";
const char* DEVICE_ID = "YOUR_PROVISIONED_DEVICE_UUID";
const char* DEVICE_SECRET = "YOUR_RANDOM_DEVICE_SECRET_FROM_ADMIN_PROVISIONING";
