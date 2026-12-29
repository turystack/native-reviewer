import {
	chmodSync,
	mkdirSync,
	mkdtempSync,
	rmSync,
	writeFileSync,
} from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

import { afterEach, expect, test, vi } from 'vitest'

import { findBridge, followDevices, readyDevices } from './devices.js'

test('reads the devices ready to be used', () => {
	expect(
		readyDevices(
			'List of devices attached\nemulator-5554\tdevice\nR58N\tunauthorized\nemulator-5556\toffline\n\n',
		),
	).toEqual([
		'emulator-5554',
	])
})

test('opens the way once for each device, and again when it restarts', async () => {
	vi.useFakeTimers()
	const lists = [
		'emulator-5554\tdevice',
		'emulator-5554\tdevice',
		'',
		'emulator-5554\tdevice',
	]
	const reversed: string[] = []
	const stop = followDevices(
		async ([command, ...rest]) => {
			if (command === 'devices') {
				return lists.shift() ?? ''
			}

			reversed.push(rest.join(' '))

			return ''
		},
		4748,
		() => {},
	)

	await vi.advanceTimersByTimeAsync(10_000)
	stop()
	vi.useRealTimers()

	expect(reversed).toEqual([
		'emulator-5554 reverse tcp:4748 tcp:4748',
		'emulator-5554 reverse tcp:4748 tcp:4748',
	])
})

const folders: string[] = []

afterEach(() => {
	vi.useRealTimers()
	vi.unstubAllEnvs()

	for (const folder of folders.splice(0)) {
		rmSync(folder, {
			force: true,
			recursive: true,
		})
	}
})

function temporaryFolder() {
	const folder = mkdtempSync(join(tmpdir(), 'native-reviewer-'))

	folders.push(folder)

	return folder
}

/** An Android SDK whose `adb` prints what it was asked. */
function writeSdk(folder: string) {
	const program = join(folder, 'platform-tools/adb')

	mkdirSync(join(folder, 'platform-tools'), {
		recursive: true,
	})
	writeFileSync(program, `#!/bin/sh\necho "$@"\n`)
	chmodSync(program, 0o755)
}

test('runs the adb of the SDK the environment names', async () => {
	const folder = temporaryFolder()

	writeSdk(folder)

	const bridge = findBridge({
		ANDROID_SDK_ROOT: folder,
	})

	expect(
		await bridge?.([
			'devices',
			'-l',
		]),
	).toBe('devices -l\n')
})

test('finds the adb Android Studio leaves in the home folder', async () => {
	const home = temporaryFolder()

	vi.stubEnv('HOME', home)
	vi.stubEnv('ANDROID_HOME', join(home, 'missing'))
	vi.stubEnv('ANDROID_SDK_ROOT', '')

	expect(findBridge()).toBeNull()

	writeSdk(join(home, 'Library/Android/sdk'))

	expect(
		await findBridge()?.([
			'version',
		]),
	).toBe('version\n')
})

test('tries again a device still starting, and a list that failed', async () => {
	vi.useFakeTimers()
	const reached: string[] = []
	let lists = 0
	let reverses = 0
	const stop = followDevices(
		async ([command]) => {
			if (command === 'devices') {
				lists += 1

				if (lists === 1) {
					throw new Error('adb is starting')
				}

				return 'emulator-5554\tdevice'
			}

			reverses += 1

			if (reverses === 1) {
				throw new Error('device still starting')
			}

			return ''
		},
		4748,
		(serial) => reached.push(serial),
	)

	await vi.advanceTimersByTimeAsync(3000)
	expect(reached).toEqual([])

	await vi.advanceTimersByTimeAsync(3000)
	stop()
	expect(reached).toEqual([
		'emulator-5554',
	])
})

test('looks no more once stopped, even in the middle of a look', async () => {
	vi.useFakeTimers()
	const bridge = vi.fn(async () => '')
	const stop = followDevices(bridge, 4748, () => {})

	stop()
	await vi.advanceTimersByTimeAsync(10_000)

	expect(bridge).toHaveBeenCalledOnce()
})
