import { execFile } from 'node:child_process'
import { existsSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { promisify } from 'node:util'

const run = promisify(execFile)
const EVERY_MS = 3000

export type Bridge = (argumentList: string[]) => Promise<string>

/** Android's `adb`, or null on a computer without it. */
export function findBridge(
	environment: NodeJS.ProcessEnv = process.env,
): Bridge | null {
	const program = [
		environment.ANDROID_HOME,
		environment.ANDROID_SDK_ROOT,
		join(homedir(), 'Library/Android/sdk'),
		join(homedir(), 'Android/Sdk'),
	]
		.flatMap((folder) =>
			folder
				? [
						join(folder, 'platform-tools/adb'),
					]
				: [],
		)
		.find((file) => existsSync(file))

	return program
		? async (argumentList) => (await run(program, argumentList)).stdout
		: null
}

/** The ones ready to be used: not offline, nor waiting for a permission. */
export const readyDevices = (output: string) =>
	output.split('\n').flatMap((line) => {
		const [serial, state] = line.trim().split(/\s+/u)

		return serial && state === 'device'
			? [
					serial,
				]
			: []
	})

/**
 * Lets each Android device reach the server at its own `localhost`. A device
 * may show up at any time, and one that restarts forgets it.
 */
export function followDevices(
	bridge: Bridge,
	port: number,
	onDevice: (serial: string) => void,
) {
	let reached = new Set<string>()
	let stopped = false
	let timer: ReturnType<typeof setTimeout> | undefined

	const look = async () => {
		const ready = readyDevices(
			await bridge([
				'devices',
			]).catch(() => ''),
		)
		const now = new Set<string>()

		for (const serial of ready) {
			if (reached.has(serial)) {
				now.add(serial)
				continue
			}

			try {
				await bridge([
					'-s',
					serial,
					'reverse',
					`tcp:${port}`,
					`tcp:${port}`,
				])
				now.add(serial)
				onDevice(serial)
			} catch {
				// Still starting: tried again on the next round.
			}
		}

		reached = now

		if (!stopped) {
			timer = setTimeout(look, EVERY_MS)
		}
	}

	void look()

	return () => {
		stopped = true
		clearTimeout(timer)
	}
}
