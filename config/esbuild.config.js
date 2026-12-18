const path = require('path');
const rails = require('esbuild-rails');

const watch = process.argv.includes('--watch');

require('esbuild').context({
  entryPoints: [
    'app/javascript/application.ts',
    'app/javascript/comfy_admin.js',
    'app/javascript/admin_passkeys.js'
  ],
  bundle: true,
  outdir: 'app/assets/builds',
  absWorkingDir: path.join(process.cwd()),
  plugins: [rails()],
  sourcemap: true,
  minify: true,
  format: 'iife',
  loader: {
    '.ts': 'ts',
    '.js': 'js',
    '.png': 'file',
    '.jpg': 'file',
    '.gif': 'file',
    '.svg': 'file',
  },
  assetNames: 'assets/[name]-[hash]',
}).then(context => {
  if (watch) {
    context.watch();
  } else {
    context.rebuild().then(result => {
      context.dispose();
    });
  }
}).catch(() => process.exit(1));
