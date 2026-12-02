import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const REPO_ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
export const APPLICATION_SRC = path.join(REPO_ROOT, 'Application', 'src');

// Matches any comment referencing NPR_INJECT_FROM_FILE, including malformed trailing ## markers.
const ANY_MARKER_RE = /\/\/###NPR_INJECT_FROM_FILE:([^\r\n]*)/;
const VALID_MARKER_RE = /\/\/###NPR_INJECT_FROM_FILE:([\w.\- ]+\.js)###\s*$/;

export function walkAlFiles(dir = APPLICATION_SRC, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkAlFiles(full, out);
    } else if (entry.name.endsWith('.al')) {
      out.push(full);
    }
  }
  return out;
}

export function toPosixRel(absPath) {
  return path.relative(REPO_ROOT, absPath).split(path.sep).join('/');
}

/**
 * Discovers every NPR_INJECT_FROM_FILE marker across Application/src.
 * Returns normalized records with exact AL path, line number, target JS path,
 * embedded AL literal (next non-empty line), and any malformed/missing errors.
 */
export function discoverActionMarkers(rootDir = APPLICATION_SRC) {
  const alFiles = walkAlFiles(rootDir).sort();
  const dirEntriesCache = new Map();
  const hasExactFile = (dir, filename) => {
    let set = dirEntriesCache.get(dir);
    if (!set) {
      set = new Set(fs.readdirSync(dir));
      dirEntriesCache.set(dir, set);
    }
    return set.has(filename);
  };
  const markers = [];

  for (const alPath of alFiles) {
    const content = fs.readFileSync(alPath, 'utf8');
    const lines = content.split(/\r?\n/);

    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      if (!line.includes('NPR_INJECT_FROM_FILE')) continue;

      const anyMatch = line.match(ANY_MARKER_RE);
      const validMatch = line.match(VALID_MARKER_RE);
      const alRel = toPosixRel(alPath);
      const lineNo = i + 1;

      if (!validMatch) {
        markers.push({
          alPath,
          alRel,
          lineNo,
          rawMarker: anyMatch ? anyMatch[0] : line.trim(),
          malformed: true,
          jsFilename: null,
          jsPath: null,
          jsRel: null,
          jsExists: false,
          embeddedLineIndex: i + 1,
          embeddedRawLine: lines[i + 1] ?? '',
        });
        continue;
      }

      const jsFilename = validMatch[1];
      const alDir = path.dirname(alPath);
      const jsPath = path.join(alDir, jsFilename);
      // Use exact directory listing membership so Windows/macOS catch case mismatches locally.
      const jsExists = hasExactFile(alDir, jsFilename);
      const jsRel = toPosixRel(jsPath);

      markers.push({
        alPath,
        alRel,
        lineNo,
        rawMarker: validMatch[0],
        malformed: false,
        jsFilename,
        jsPath,
        jsRel,
        jsExists,
        embeddedLineIndex: i + 1,
        embeddedRawLine: lines[i + 1] ?? '',
      });
    }
  }

  return markers;
}

export function extractAlStringLiteral(rawLine) {
  const trimmed = rawLine.trim().replace(/;$/, '').replace(/\+$/, '').trim();
  const first = trimmed.indexOf("'");
  const last = trimmed.lastIndexOf("'");
  if (first === -1 || last <= first) return null;
  return trimmed.slice(first + 1, last).replaceAll("''", "'");
}

export function formatAlStringLiteral(minifiedJs) {
  return `'${minifiedJs.replaceAll("'", "''")}'`;
}
