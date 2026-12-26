import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const passwordAlreadyAsked = { password_manager: { os_password_blank: false, os_password_last_changed: "99999999999999999" } };

function profileThatTriesNoWindowsLogon() {
	const profile = mkdtempSync(join(tmpdir(), "neon-chrome-"));
	writeFileSync(join(profile, "Local State"), JSON.stringify(passwordAlreadyAsked));
	return profile;
}

export async function launchChrome(playwrightPath, options = {}) {
	const { chromium } = await import(pathToFileURL(playwrightPath).href);
	const profile = profileThatTriesNoWindowsLogon();
	const context = await chromium.launchPersistentContext(profile, { channel: process.env.NEON_CHROME_CHANNEL ?? "chrome", ...options });
	process.on("exit", () => rmSync(profile, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 }));
	return context.browser();
}
