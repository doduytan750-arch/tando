const { spawnSync } = require('node:child_process');
if (process.env.NODE_ENV === 'production' || !process.env.DATABASE_URL?.startsWith('file:')) {
  console.error('Local migration refused: require explicit local file DATABASE_URL and non-production environment.');
  process.exit(1);
}
const result = spawnSync('npx', ['--yes', 'prisma@6.19.3', 'migrate', 'deploy'], { stdio: 'inherit', shell: process.platform === 'win32' });
process.exit(result.status ?? 1);
