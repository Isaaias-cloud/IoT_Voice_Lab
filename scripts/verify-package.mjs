import { execFileSync } from 'node:child_process';

const command = process.platform === 'win32' ? (process.env.ComSpec ?? 'cmd.exe') : 'npm';
const args = process.platform === 'win32' ? ['/d', '/s', '/c', 'npm.cmd pack --dry-run --json --ignore-scripts'] : ['pack', '--dry-run', '--json', '--ignore-scripts'];
const result = JSON.parse(execFileSync(command, args, { encoding: 'utf8' }))[0];
const files = new Set(result.files.map(({ path }) => path.replaceAll('\\', '/')));
if (!files.has('assets/js/voice-module.js')) throw new Error('Falta en el paquete: assets/js/voice-module.js');
for (const path of files) {
  if (/\.env($|\.)|\.pem$|\.key$|\.mp3$/i.test(path) || path.startsWith('voice-api/')) throw new Error(`Archivo privado o backend fuera de distribución: ${path}`);
}
console.log(`OK: ${files.size} archivos de Voice incluidos; sin credenciales ni backend.`);
