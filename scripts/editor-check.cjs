// Compatibility entry point for the old check command; now tests the real editor bundle.
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const result = spawnSync(process.execPath, ['--test', 'editor.test.mjs'], { cwd: path.join(__dirname, '..', 'Editor'), stdio: 'inherit' });
process.exit(result.status ?? 1);
