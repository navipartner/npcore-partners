import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { isAlRunnerCacheWarm, markAlRunnerCacheWarm } from '../shared/al-runner-bridge/index.mjs';

const tempDirs = [];
let savedWarmEnv;

function makeTempCache() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'npcore-cache-warm-test-'));
  tempDirs.push(dir);
  return dir;
}

function seedWarmCache(cacheDir, build = '29.0.54011.58375') {
  const demoDir = path.join(cacheDir, 'artifacts', build, 'demo', 'w1');
  const appsDir = path.join(cacheDir, 'artifacts', build, 'apps');
  const compileDir = path.join(cacheDir, 'compile');
  fs.mkdirSync(demoDir, { recursive: true });
  fs.mkdirSync(appsDir, { recursive: true });
  fs.mkdirSync(compileDir, { recursive: true });
  fs.writeFileSync(path.join(demoDir, 'BusinessCentral-W1.bak'), 'bak');
  fs.writeFileSync(path.join(appsDir, 'Base Application.Source.zip'), 'zip');
  fs.writeFileSync(path.join(compileDir, 'abc123-deps-def456.alcc'), 'alcc');
}

beforeEach(() => {
  savedWarmEnv = process.env.ALRUNNER_CACHE_WARM;
  delete process.env.ALRUNNER_CACHE_WARM;
});

afterEach(() => {
  if (savedWarmEnv === undefined) {
    delete process.env.ALRUNNER_CACHE_WARM;
  } else {
    process.env.ALRUNNER_CACHE_WARM = savedWarmEnv;
  }
  while (tempDirs.length > 0) {
    fs.rmSync(tempDirs.pop(), { recursive: true, force: true });
  }
});

describe('isAlRunnerCacheWarm', () => {
  it('returns true in CI for populated artifacts and compile layers without any dotfile marker', () => {
    const cacheDir = makeTempCache();
    seedWarmCache(cacheDir, '29.0.54011.58375');

    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: true })).toBe(true);
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29', ci: true })).toBe(true);
  });

  it('requires a build-version marker locally so upgrading al-runner warms serially once', () => {
    const cacheDir = makeTempCache();
    seedWarmCache(cacheDir, '29.0.54011.58375');

    const v16 = 'al-runner 3.0.0-alpha.16 (aaa111)';
    const v17 = 'al-runner 3.0.0-alpha.17 (bbb222)';

    // Stale compile layers from an older build without a matching marker report cold.
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: false, runnerVersion: v16 })).toBe(false);

    markAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', runnerVersion: v16 });
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: false, runnerVersion: v16 })).toBe(true);

    // Upgrading al-runner invalidates the marker until the new binary warms once.
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: false, runnerVersion: v17 })).toBe(false);

    // Missing compile layers still report cold even when the marker exists.
    fs.rmSync(path.join(cacheDir, 'compile'), { recursive: true });
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: false, runnerVersion: v16 })).toBe(false);
  });

  it('returns false when only a different BC version is cached', () => {
    const cacheDir = makeTempCache();
    seedWarmCache(cacheDir, '28.0.54011.58375');

    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: true })).toBe(false);
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '28.1', ci: true })).toBe(false);
    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '2', ci: true })).toBe(false);
  });

  it('returns false when demo backup, Microsoft apps, or compile layers are missing', () => {
    const missingBak = makeTempCache();
    seedWarmCache(missingBak);
    fs.rmSync(path.join(missingBak, 'artifacts', '29.0.54011.58375', 'demo'), { recursive: true });
    expect(isAlRunnerCacheWarm({ cacheDir: missingBak, targetBc: '29.0', ci: true })).toBe(false);

    const missingApps = makeTempCache();
    seedWarmCache(missingApps);
    fs.rmSync(path.join(missingApps, 'artifacts', '29.0.54011.58375', 'apps'), { recursive: true });
    expect(isAlRunnerCacheWarm({ cacheDir: missingApps, targetBc: '29.0', ci: true })).toBe(false);

    const missingCompile = makeTempCache();
    seedWarmCache(missingCompile);
    fs.rmSync(path.join(missingCompile, 'compile'), { recursive: true });
    expect(isAlRunnerCacheWarm({ cacheDir: missingCompile, targetBc: '29.0', ci: true })).toBe(false);
  });

  it('follows symlinked build directories and artifact files and rejects broken symlinks', () => {
    const backingDir = makeTempCache();
    seedWarmCache(backingDir, '29.0.54011.58375');
    const backingBak = path.join(backingDir, 'BusinessCentral-W1.bak');
    fs.writeFileSync(backingBak, 'bak');
    const backingAlcw = path.join(backingDir, 'abc-ws-123.alcw');
    fs.writeFileSync(backingAlcw, 'alcw');

    const modeCache = makeTempCache();
    const buildLinkDir = path.join(modeCache, 'artifacts', '29.0.54011.58375');
    fs.mkdirSync(path.join(modeCache, 'artifacts'), { recursive: true });
    fs.symlinkSync(path.join(backingDir, 'artifacts', '29.0.54011.58375'), buildLinkDir, 'junction');
    fs.mkdirSync(path.join(modeCache, 'compile'), { recursive: true });
    fs.symlinkSync(backingAlcw, path.join(modeCache, 'compile', 'abc-ws-123.alcw'));

    expect(isAlRunnerCacheWarm({ cacheDir: modeCache, targetBc: '29.0', ci: true })).toBe(true);

    // Symlinked .bak file inside a real build dir exercises isFileEntry symlink resolution.
    const fileLinkCache = makeTempCache();
    const demoDir = path.join(fileLinkCache, 'artifacts', '29.0.54011.58375', 'demo', 'w1');
    const appsDir = path.join(fileLinkCache, 'artifacts', '29.0.54011.58375', 'apps');
    fs.mkdirSync(demoDir, { recursive: true });
    fs.mkdirSync(appsDir, { recursive: true });
    fs.symlinkSync(backingBak, path.join(demoDir, 'BusinessCentral-W1.bak'));
    fs.writeFileSync(path.join(appsDir, 'Base Application.Source.zip'), 'zip');
    fs.mkdirSync(path.join(fileLinkCache, 'compile'), { recursive: true });
    fs.writeFileSync(path.join(fileLinkCache, 'compile', 'abc-deps.alcc'), 'alcc');

    expect(isAlRunnerCacheWarm({ cacheDir: fileLinkCache, targetBc: '29.0', ci: true })).toBe(true);

    // Broken build-dir and .bak symlinks must return false without throwing.
    const brokenDirCache = makeTempCache();
    fs.mkdirSync(path.join(brokenDirCache, 'artifacts'), { recursive: true });
    fs.symlinkSync(path.join(backingDir, 'does-not-exist'), path.join(brokenDirCache, 'artifacts', '29.0.54011.58375'), 'junction');
    fs.mkdirSync(path.join(brokenDirCache, 'compile'), { recursive: true });
    fs.writeFileSync(path.join(brokenDirCache, 'compile', 'abc-deps.alcc'), 'alcc');
    expect(isAlRunnerCacheWarm({ cacheDir: brokenDirCache, targetBc: '29.0', ci: true })).toBe(false);

    fs.rmSync(backingBak);
    expect(isAlRunnerCacheWarm({ cacheDir: fileLinkCache, targetBc: '29.0', ci: true })).toBe(false);
  });

  it('respects ALRUNNER_CACHE_WARM=0 override', () => {
    const cacheDir = makeTempCache();
    seedWarmCache(cacheDir, '29.0.54011.58375');
    process.env.ALRUNNER_CACHE_WARM = '0';

    expect(isAlRunnerCacheWarm({ cacheDir, targetBc: '29.0', ci: true })).toBe(false);
  });
});
