import { startFullPosBridge } from './index.mjs';
import { getFeatureMode } from '../workflow-runtime/index.mjs';

const port = Number(process.env.AL_BRIDGE_PORT || 8787);
const hwcPort = Number(process.env.AL_BRIDGE_HWC_PORT || 60992);
const featureMode = getFeatureMode();

const bridge = await startFullPosBridge({ port, hwcPort, featureMode });
console.log(
  `[al-runner-bridge] Full POS bridge listening at ${bridge.baseUrl} (hwc ws://127.0.0.1:${bridge.hwcPort}, features=${bridge.featureMode}, alRunnerSeed=${bridge.alRunnerSeed} [${bridge.alRunnerSeedSource}], Dragonglass=${bridge.bundleVersion}, seeded in ${bridge.ready.elapsedMs}ms)`
);
console.log(`[al-runner-bridge] Seed summary:`, JSON.stringify(bridge.ready.info));

const shutdown = async () => {
  await bridge.stop();
  process.exit(0);
};

process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
