import type { ExtensionAPI } from "@earendil-works/pi-coding-agent"
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { execFileSync } from "node:child_process"

export default function (pi: ExtensionAPI) {
	pi.registerShortcut("alt+e", {
		description: "Open current prompt in Neovim",
		handler: async (ctx) => {
			const currentText = ctx.ui.getEditorText()
			const tempDir = mkdtempSync(join(tmpdir(), "pi-prompt-"))
			const tmpFile = join(tempDir, "prompt.md")

			try {
				writeFileSync(tmpFile, currentText, "utf-8")
				execFileSync("nvim", [tmpFile], { stdio: "inherit" })
				const newText = readFileSync(tmpFile, "utf-8")
				if (newText !== currentText) {
					ctx.ui.setEditorText(newText)
				}
			} finally {
				rmSync(tempDir, { recursive: true, force: true })
			}
		},
	})
}
