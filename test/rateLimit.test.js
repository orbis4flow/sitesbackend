import assert from 'node:assert/strict';
import test from 'node:test';

import { rateLimitIp } from '../src/middleware/rateLimit.js';

test('uses Cloudflare visitor IP rather than the shared proxy address', () => {
  const req = {
    ip: '10.24.81.178',
    get: (name) => name === 'cf-connecting-ip' ? '102.212.11.86' : undefined
  };

  assert.equal(rateLimitIp(req), '102.212.11.86');
});

test('falls back to Express IP when Cloudflare visitor IP is missing or invalid', () => {
  for (const visitorIp of [undefined, 'not-an-ip']) {
    const req = {
      ip: '10.24.81.178',
      get: () => visitorIp
    };

    assert.equal(rateLimitIp(req), '10.24.81.178');
  }
});
