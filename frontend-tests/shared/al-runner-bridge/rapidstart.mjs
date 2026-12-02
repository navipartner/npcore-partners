import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import zlib from 'node:zlib';

export const PLAYWRIGHT_RAPIDSTART_URL =
  'https://npretailbasedata.blob.core.windows.net/pos-test-data/PLAYWRIGHT.rapidstart';

// Pinned SHA-256 of the upstream PLAYWRIGHT.rapidstart blob (set PLAYWRIGHT_RAPIDSTART_ALLOW_DRIFT=1 to warn only).
export const PINNED_RAPIDSTART_SHA256 =
  '252a182e6e233cc0ae269ca35429e22c003830c5f854fb4c39944526f6adfb49';
export const EXPECTED_RAPIDSTART_SHA256 =
  process.env.PLAYWRIGHT_RAPIDSTART_SHA256 || PINNED_RAPIDSTART_SHA256;

// Large archival/media-buffer tables not required for POS UI execution (keeps OnRun() fast).
const SKIPPED_TABLE_IDS = new Set([
  8630, // Config. Media Buffer (28.9 MB raw images)
  6059796, // NPR POS Layout Archive (11.9 MB historical layout revisions)
]);

export function getCacheDir() {
  const dir = process.env.NPCORE_TEST_CACHE_DIR || path.join(os.homedir(), '.cache', 'npcore-test-data');
  fs.mkdirSync(dir, { recursive: true });
  return dir;
}

function sha256File(filePath) {
  return crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex');
}

export async function ensureRapidStartFile() {
  if (process.env.PLAYWRIGHT_RAPIDSTART_PATH) {
    const p = path.resolve(process.env.PLAYWRIGHT_RAPIDSTART_PATH);
    if (!fs.existsSync(p)) {
      throw new Error(`PLAYWRIGHT_RAPIDSTART_PATH does not exist: ${p}`);
    }
    return p;
  }

  const cacheDir = getCacheDir();
  const digestPrefix = EXPECTED_RAPIDSTART_SHA256.slice(0, 16);
  const cachedPath = path.join(cacheDir, `PLAYWRIGHT-${digestPrefix}.rapidstart`);
  const legacyPath = path.join(cacheDir, 'PLAYWRIGHT.rapidstart');

  // Reuse an existing local copy only if its SHA-256 matches the pinned digest.
  if (!fs.existsSync(cachedPath) && fs.existsSync(legacyPath)) {
    if (sha256File(legacyPath) === EXPECTED_RAPIDSTART_SHA256) {
      fs.copyFileSync(legacyPath, cachedPath);
    }
  }

  if (!fs.existsSync(cachedPath)) {
    const res = await fetch(PLAYWRIGHT_RAPIDSTART_URL);
    if (!res.ok) {
      throw new Error(`Failed to download PLAYWRIGHT.rapidstart (${res.status} ${res.statusText})`);
    }
    const buf = Buffer.from(await res.arrayBuffer());
    const tmp = `${cachedPath}.tmp.${process.pid}`;
    fs.writeFileSync(tmp, buf);
    try {
      fs.renameSync(tmp, cachedPath);
    } catch (err) {
      fs.rmSync(tmp, { force: true });
      if (!fs.existsSync(cachedPath)) throw err;
    }
  }

  const hash = sha256File(cachedPath);
  if (hash !== EXPECTED_RAPIDSTART_SHA256) {
    const msg = `PLAYWRIGHT.rapidstart SHA-256 mismatch: expected ${EXPECTED_RAPIDSTART_SHA256}, got ${hash}`;
    if (process.env.PLAYWRIGHT_RAPIDSTART_ALLOW_DRIFT === '1') {
      console.warn(`[rapidstart] WARNING: ${msg}`);
    } else {
      throw new Error(msg);
    }
  }

  return cachedPath;
}

function unescapeXml(str) {
  if (!str.includes('&')) return str;
  return str
    .replace(/&#x([0-9a-fA-F]+);/g, (_m, hex) => String.fromCodePoint(parseInt(hex, 16)))
    .replace(/&#(\d+);/g, (_m, dec) => String.fromCodePoint(parseInt(dec, 10)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');
}

/**
 * Parses a BC RapidStart XML payload (gzipped UTF-16LE or UTF-8) into a compact JSONL file
 * readable by AL `NPR POS Bridge RapidStart`. Cached by input SHA-256 so repeated runs skip XML parsing.
 */
export async function prepareRapidStartManifest(targetFilesDir = null) {
  const rapidStartPath = await ensureRapidStartFile();
  const gzBuf = fs.readFileSync(rapidStartPath);
  const sha = crypto.createHash('sha256').update(gzBuf).digest('hex').slice(0, 16);
  const cacheSubDir = path.join(getCacheDir(), `rapidstart-${sha}-v3`);
  const cachedManifest = path.join(cacheSubDir, 'rapidstart-data.jsonl');

  if (!fs.existsSync(cachedManifest)) {
    const tmpDir = `${cacheSubDir}.tmp.${process.pid}.${Date.now()}`;
    fs.rmSync(tmpDir, { recursive: true, force: true });
    fs.mkdirSync(tmpDir, { recursive: true });

    const raw = gzBuf[0] === 0x1f && gzBuf[1] === 0x8b ? zlib.gunzipSync(gzBuf) : gzBuf;
    const isUtf16Le = raw[0] === 0xff && raw[1] === 0xfe;
    const xml = isUtf16Le ? raw.subarray(2).toString('utf16le') : raw.toString('utf8');

    const sectionRe = /  <([A-Za-z0-9_]+)>\r?\n    <TableID>(\d+)<\/TableID>/g;
    const matches = [...xml.matchAll(sectionRe)];
    const outLines = [];
    let blobSeq = 0;

    const metaTags = new Set([
      'TableID',
      'PageID',
      'ProcessingOrder',
      'SkipTableTriggers',
      'DimensionsasColumns',
    ]);

    for (let i = 0; i < matches.length; i++) {
      const tableId = Number(matches[i][2]);
      if (SKIPPED_TABLE_IDS.has(tableId)) continue;

      const start = matches[i].index;
      const end = i + 1 < matches.length ? matches[i + 1].index : xml.length;
      const chunk = xml.slice(start, end);
      const skipTriggers = chunk.includes('<SkipTableTriggers>1</SkipTableTriggers>');

      // Extract each 4-space indented record element <RecordTag>...</RecordTag>.
      const rows = [];
      const recStartRe = /\n    <([A-Za-z0-9_]+)>/g;
      let m;
      while ((m = recStartRe.exec(chunk)) !== null) {
        const tag = m[1];
        if (metaTags.has(tag)) continue;
        const bodyStart = m.index + m[0].length;
        const closeMarker = `\n    </${tag}>`;
        const bodyEnd = chunk.indexOf(closeMarker, bodyStart);
        if (bodyEnd === -1) continue;
        recStartRe.lastIndex = bodyEnd + closeMarker.length;

        const recBody = chunk.slice(bodyStart, bodyEnd);
        const fields = {};

        const fieldRe = /<([A-Za-z0-9_]+)([^>]*)>([\s\S]*?)<\/\1>/g;
        let fm;
        while ((fm = fieldRe.exec(recBody)) !== null) {
          const fieldName = fm[1];
          const rawVal = fm[3];
          let val = unescapeXml(rawVal).trim();
          // Externalize large base64 BLOBs to binary sidecar files so AL ReadText lines stay compact
          // and CopyStream loads full layout JSON payloads without base64/buffer limits.
          if (val.length > 2048) {
            const compact = val.replace(/\s+/g, '');
            if (compact.length % 4 === 0 && /^[A-Za-z0-9+/]+=*$/.test(compact)) {
              const blobName = `blob_${blobSeq++}.bin`;
              fs.writeFileSync(path.join(tmpDir, blobName), Buffer.from(compact, 'base64'));
              val = `__BLOB_FILE__:${blobName}`;
            }
          }
          if (val !== '') {
            fields[fieldName] = val;
          }
        }

        if (Object.keys(fields).length > 0) {
          rows.push({ fields });
        }
      }

      if (rows.length > 0) {
        // Chunk rows by count AND serialized byte size so AL InStream.ReadText never splits a JSON line.
        const MAX_ROWS = 40;
        const MAX_LINE_BYTES = 24000;
        let batch = [];
        let batchBytes = 0;
        const flushBatch = () => {
          if (batch.length === 0) return;
          outLines.push(JSON.stringify({ tableId, skipTriggers, rows: batch }));
          batch = [];
          batchBytes = 0;
        };
        for (const row of rows) {
          const rowBytes = Buffer.byteLength(JSON.stringify(row), 'utf8');
          if (batch.length > 0 && (batch.length >= MAX_ROWS || batchBytes + rowBytes > MAX_LINE_BYTES)) {
            flushBatch();
          }
          batch.push(row);
          batchBytes += rowBytes;
        }
        flushBatch();
      }
    }

    fs.writeFileSync(path.join(tmpDir, 'rapidstart-data.jsonl'), outLines.join('\n') + '\n', 'utf8');
    // Atomic publish without deleting an already-populated cacheSubDir (safe for concurrent runs).
    try {
      fs.renameSync(tmpDir, cacheSubDir);
    } catch (err) {
      fs.rmSync(tmpDir, { recursive: true, force: true });
      if (!fs.existsSync(cachedManifest)) throw err;
    }
  }

  if (targetFilesDir) {
    for (const entry of fs.readdirSync(cacheSubDir)) {
      fs.copyFileSync(path.join(cacheSubDir, entry), path.join(targetFilesDir, entry));
    }
  }
  return { manifestName: 'rapidstart-data.jsonl', rapidStartPath, sha };
}
