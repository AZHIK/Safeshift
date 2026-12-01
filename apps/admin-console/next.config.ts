import type { NextConfig } from 'next';

const nextConfig: NextConfig = {
  reactStrictMode: true,
  agentRules: false,
  // Use the TypeScript compiler API to keep large route lists out of the CLI stdout pipe.
  experimental: { useTypeScriptCli: false },
  poweredByHeader: false,
  // The official administrative areas are read from disk at run time
  // (lib/admin-areas.ts); include them in production builds.
  outputFileTracingIncludes: {
    '/**': ['./data/admin-areas/*.json'],
  },
  async headers() {
    return [
      {
        source: '/:path*',
        headers: [
          // The console must never be shown inside another site's frame.
          { key: 'X-Frame-Options', value: 'DENY' },
          { key: 'Content-Security-Policy', value: "frame-ancestors 'none'" },
          { key: 'X-Content-Type-Options', value: 'nosniff' },
          { key: 'Referrer-Policy', value: 'strict-origin-when-cross-origin' },
          { key: 'Permissions-Policy', value: 'camera=(), microphone=(), geolocation=()' },
        ],
      },
    ];
  },
};

export default nextConfig;
