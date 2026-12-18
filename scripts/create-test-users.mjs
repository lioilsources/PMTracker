#!/usr/bin/env node
// Creates the six test accounts supabase/seed.sql expects.
// Kept as the documented entry point; the logic lives in setup-company.mjs.
//   node --env-file=.env scripts/create-test-users.mjs

import { main } from './setup-company.mjs';

try {
  process.exitCode = await main(['--test-users']);
} catch (e) {
  console.error(`✗ ${e.message}`);
  process.exitCode = 1;
}
