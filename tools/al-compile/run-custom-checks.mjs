import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const WORKFLOWS_CONFIG_PATH = path.join(REPO_ROOT, '.github', 'Workflows.config.json');

function toUtf8Base64(value) {
  return Buffer.from(JSON.stringify(value), 'utf8').toString('base64');
}

function runProcess(name, cmd, args) {
  return new Promise((resolve) => {
    const t0 = Date.now();
    const child = spawn(cmd, args, {
      cwd: REPO_ROOT,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (chunk) => {
      stdout += chunk.toString('utf8');
    });
    child.stderr.on('data', (chunk) => {
      stderr += chunk.toString('utf8');
    });
    child.on('error', (err) => {
      resolve({
        name,
        code: 1,
        sec: ((Date.now() - t0) / 1000).toFixed(1),
        stdout,
        stderr: `${stderr}\n${err.message}`,
      });
    });
    child.on('close', (code) => {
      resolve({
        name,
        code: code ?? 1,
        sec: ((Date.now() - t0) / 1000).toFixed(1),
        stdout,
        stderr,
      });
    });
  });
}

async function main() {
  const binRoot = path.resolve(REPO_ROOT, process.argv[2] || 'DotNetDevops/.release-cache');
  const wfConfig = JSON.parse(fs.readFileSync(WORKFLOWS_CONFIG_PATH, 'utf8'));
  const appFolder = wfConfig.appFolder || 'Application';
  const srcCandidate = path.join(REPO_ROOT, appFolder, 'src');
  const projectSourceDir = fs.existsSync(srcCandidate)
    ? srcCandidate
    : path.join(REPO_ROOT, appFolder);

  const tasks = [];

  // 1. Validate all *.xlf files with System.Xml.XmlDocument (exact parity with navipartner/devops ValidateXlf).
  const xlfScript = [
    '$ErrorActionPreference = "Stop"',
    `$files = @(Get-ChildItem -Path "${REPO_ROOT.replace(/"/g, '`"')}" -Include "*.xlf" -Recurse -File -Force)`,
    'if ($files.Count -eq 0) { Write-Host "No XLF translation files in workspace."; exit 0 }',
    'foreach ($f in $files) {',
    '  $xml = [System.Xml.XmlDocument]::new()',
    '  $xml.Load($f.FullName)',
    '}',
    'Write-Host "Validated $($files.Count) XLF translation file(s)."',
  ].join('\n');
  tasks.push(runProcess('ValidateXlf', 'pwsh', ['-NoProfile', '-NonInteractive', '-Command', xlfScript]));

  const dllPath = (proj) => path.join(binRoot, proj, `${proj}.dll`);

  if (wfConfig.objectsVisibilityCheck?.enabled) {
    const publicFolder = wfConfig.objectsVisibilityCheck.publicFolderName || '_public';
    tasks.push(
      runProcess('CheckALObjectsVisibility', 'dotnet', [
        dllPath('CheckALObjectsVisibility'),
        projectSourceDir,
        publicFolder,
      ])
    );
  }

  if (wfConfig.applicationAreasCheck?.enabled) {
    const allowedB64 = toUtf8Base64(wfConfig.applicationAreasCheck.allowed || []);
    const exceptionsB64 = toUtf8Base64(wfConfig.applicationAreasCheck.exceptions || []);
    tasks.push(
      runProcess('CheckApplicationAreas', 'dotnet', [
        dllPath('CheckApplicationAreas'),
        projectSourceDir,
        allowedB64,
        exceptionsB64,
      ])
    );
  }

  if (wfConfig.obsoleteTagsCheck?.enabled) {
    tasks.push(
      runProcess('CheckObsoleteTags', 'dotnet', [
        dllPath('CheckObsoleteTags'),
        projectSourceDir,
      ])
    );
  }

  if (wfConfig.externalBusinessEventVersionCheck?.enabled) {
    tasks.push(
      runProcess('CheckExternalBusinessEventVersion', 'dotnet', [
        dllPath('CheckExternalBusinessEventVersion'),
        projectSourceDir,
      ])
    );
  }

  const wallStart = Date.now();
  console.log(`[custom-checks] Running ${tasks.length} checks in parallel against ${path.relative(REPO_ROOT, projectSourceDir)}...`);
  const results = await Promise.all(tasks);
  const wallSec = ((Date.now() - wallStart) / 1000).toFixed(1);

  let failed = 0;
  for (const r of results) {
    const status = r.code === 0 ? 'PASS' : `FAIL (exit=${r.code})`;
    console.log(`\n=== ${r.name}: ${status} (${r.sec}s) ===`);
    if (r.stdout.trim()) process.stdout.write(`${r.stdout.trim()}\n`);
    if (r.stderr.trim()) process.stderr.write(`${r.stderr.trim()}\n`);
    if (r.code !== 0) failed += 1;
  }

  console.log(`\n[custom-checks] Completed ${results.length} checks in ${wallSec}s wall time (${failed} failed).`);
  if (failed > 0) {
    process.exit(1);
  }
}

main().catch((err) => {
  console.error(`[custom-checks] Fatal error: ${err.stack || err.message}`);
  process.exit(1);
});
