const { defineConfig, devices } = require("@playwright/test");
const path = require("node:path");
const dotenv = require("dotenv");

// Preserve optional .env values (e.g. restaurant/MPOS test vars) without overriding explicit env vars.
dotenv.config({ path: path.resolve(__dirname, ".env"), quiet: true });

const bridgePort = Number(process.env.AL_BRIDGE_PORT || 8787);
const useExternalServer = Boolean(process.env.E2E_URL);
const baseURL = process.env.E2E_URL || `http://127.0.0.1:${bridgePort}`;

// Provide default al-runner test credentials when no .env overrides them.
process.env.E2E_URL = baseURL;
process.env.E2E_USER_0_USERNAME = process.env.E2E_USER_0_USERNAME || "E2EWORKER1";
process.env.E2E_USER_0_PASSWORD = process.env.E2E_USER_0_PASSWORD || "e2e!UserP@ssw0rd";
process.env.E2E_USER_1_USERNAME = process.env.E2E_USER_1_USERNAME || "E2EWORKER2";
process.env.E2E_USER_1_PASSWORD = process.env.E2E_USER_1_PASSWORD || "e2e!UserP@ssw0rd";
process.env.E2E_USER_2_USERNAME = process.env.E2E_USER_2_USERNAME || "E2EWORKER3";
process.env.E2E_USER_2_PASSWORD = process.env.E2E_USER_2_PASSWORD || "e2e!UserP@ssw0rd";

module.exports = defineConfig({
  testDir: "./e2e",
  fullyParallel: false,
  forbidOnly: Boolean(process.env.CI),
  retries: 0,
  workers: 1,
  reporter: [
    ["list"],
    ["html", { open: "never", outputFolder: "playwright-report" }],
  ],
  timeout: 240000,
  use: {
    baseURL,
    trace: "retain-on-failure",
    video: "retain-on-failure",
    ignoreHTTPSErrors: true,
  },
  projects: [
    {
      name: "chromium",
      use: { ...devices["Desktop Chrome"] },
    },
  ],
  webServer: useExternalServer
    ? undefined
    : {
        command: `node ${path.resolve(__dirname, "../shared/al-runner-bridge/start-server.mjs")}`,
        url: `${baseURL}/health`,
        // Never silently reuse a local server from a different NPR_FEATURE_MODE; pass E2E_URL to reuse externally.
        reuseExistingServer: false,
        timeout: 300000,
        stdout: "pipe",
        stderr: "pipe",
      },
});
