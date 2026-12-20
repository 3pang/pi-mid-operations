import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";

const [modelsPath, configPath] = process.argv.slice(2);
const secretDir = process.env.PI_SECRET_DIR || "/etc/pi-secrets";
const secretModelsPath = `${secretDir}/models.json`;
const secretConfigPath = `${secretDir}/config.json`;

function readJson(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

const models = existsSync(secretModelsPath) ? readJson(secretModelsPath) : readJson(modelsPath);
const apiKey = process.env.PI_LLM_API_KEY || "";
if (apiKey && models.providers && models.providers["private-10-10-1-168"]) {
  models.providers["private-10-10-1-168"].apiKey = apiKey;
}
writeFileSync(modelsPath, `${JSON.stringify(models, null, 2)}\n`);
chmodSync(modelsPath, 0o600);

let existing = {};
if (existsSync(configPath)) {
  existing = readJson(configPath);
}

let config = existing;
if (existsSync(secretConfigPath)) {
  config = { ...readJson(secretConfigPath) };
  if (existing.pairing_code) {
    config.allowed_chat_ids = Array.isArray(existing.allowed_chat_ids) ? existing.allowed_chat_ids : [];
    config.allowed_open_ids = Array.isArray(existing.allowed_open_ids) ? existing.allowed_open_ids : [];
    config.pairing_code = existing.pairing_code;
  }
}

if (process.env.FEISHU_APP_ID) config.app_id = process.env.FEISHU_APP_ID;
if (process.env.FEISHU_APP_SECRET) config.app_secret = process.env.FEISHU_APP_SECRET;
writeFileSync(configPath, `${JSON.stringify(config, null, 2)}\n`);
chmodSync(configPath, 0o600);

const provider = process.env.FEISHU_PI_PROVIDER || "(pi default)";
const model = process.env.FEISHU_PI_MODEL || "(pi default)";
console.log(`[pi-feishu] model: ${provider}/${model}`);
console.log(`[pi-feishu] cwd: ${process.env.FEISHU_PI_CWD || "/root"}`);
console.log(`[pi-feishu] config: ${configPath}`);
console.log(`[pi-feishu] pairing code: ${config.pairing_code}`);
console.log(`[pi-feishu] send in Feishu: /pair ${config.pairing_code}`);
