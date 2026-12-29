import { execFileSync } from 'node:child_process'
import {
	chmodSync,
	mkdirSync,
	mkdtempSync,
	readFileSync,
	realpathSync,
	rmSync,
	writeFileSync,
} from 'node:fs'
import { createServer, type Server } from 'node:http'
import type { AddressInfo } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

import { afterEach, beforeEach, expect, test, vi } from 'vitest'

import { isServing, startServer } from './server.js'

let folder: string
let printed: string[]
let refused: string[]
let signals: Map<string | symbol, () => void>
const closing: (() => Promise<void>)[] = []

beforeEach(() => {
	folder = realpathSync(mkdtempSync(join(tmpdir(), 'native-reviewer-')))
	execFileSync('git', [
		'init',
		'-q',
		folder,
	])
	writeFileSync(join(folder, 'package.json'), '{"workspaces":[]}')
	printed = []
	refused = []
	signals = new Map()
	vi.resetModules()
	// No SDK of this computer: the only `adb` a test sees is the one it writes.
	vi.stubEnv('HOME', folder)
	vi.stubEnv('ANDROID_HOME', join(folder, 'sdk'))
	vi.stubEnv('ANDROID_SDK_ROOT', '')
	vi.spyOn(process, 'cwd').mockReturnValue(folder)
	vi.spyOn(console, 'log').mockImplementation((line) => {
		printed.push(line)
	})
	vi.spyOn(console, 'error').mockImplementation((line) => {
		refused.push(line)
	})

	const once = process.once.bind(process)

	vi.spyOn(process, 'once').mockImplementation((event, listener) => {
		if (event === 'SIGINT' || event === 'SIGTERM') {
			signals.set(event, listener as () => void)

			return process
		}

		return once(event, listener)
	})
})

afterEach(async () => {
	for (const close of closing.splice(0)) {
		await close()
	}

	process.exitCode = undefined
	vi.unstubAllEnvs()
	vi.restoreAllMocks()
	rmSync(folder, {
		force: true,
		recursive: true,
	})
})

/** Runs the command with `args`, until it prints `line`. */
async function run(args: string[], line: string) {
	vi.spyOn(process, 'argv', 'get').mockReturnValue([
		'node',
		'native-reviewer',
		...args,
	])
	await import('./cli.js')
	await vi.waitFor(() => {
		expect(
			[
				...printed,
				...refused,
			].join('\n'),
		).toContain(line)
	})
}

function listen(server: Server) {
	return new Promise<number>((resolve) => {
		server.listen(0, '127.0.0.1', () => {
			resolve((server.address() as AddressInfo).port)
		})
	})
}

async function freePort() {
	const server = createServer()
	const port = await listen(server)

	await new Promise((resolve) => server.close(resolve))

	return port
}

/** Stops the command as Ctrl+C does, and answers the code it ends with. */
async function interrupt() {
	const exit = vi.spyOn(process, 'exit').mockReturnValue(undefined as never)

	signals.get('SIGINT')?.()
	await vi.waitFor(() => expect(exit).toHaveBeenCalled())

	return exit.mock.calls[0]?.[0]
}

test('shows how to use it, and opens nothing', async () => {
	await run(
		[
			'--help',
		],
		'Usage: native-reviewer [options]',
	)

	expect(signals.size).toBe(0)
})

test('opens the review until it is interrupted', async () => {
	const port = await freePort()

	await run(
		[
			'--port',
			String(port),
		],
		'Open the app in development',
	)

	expect(printed[0]).toBe(`Review of ${folder}, on port ${port}.`)
	expect(await isServing(port)).toBe(true)
	expect([
		...signals.keys(),
	]).toEqual([
		'SIGINT',
		'SIGTERM',
	])

	expect(await interrupt()).toBe(0)
	expect(await isServing(port)).toBe(false)
})

test('opens the way for the Android devices connected', async () => {
	const port = await freePort()
	const program = join(folder, 'sdk/platform-tools/adb')

	mkdirSync(join(folder, 'sdk/platform-tools'), {
		recursive: true,
	})
	writeFileSync(
		program,
		[
			'#!/bin/sh',
			`echo "$@" >> "${folder}/asked"`,
			'if [ "$1" = devices ]; then echo "emulator-5554 device"; fi',
			'',
		].join('\n'),
	)
	chmodSync(program, 0o755)

	await run(
		[
			'--port',
			String(port),
		],
		'Android emulator-5554 reaches it.',
	)
	await interrupt()

	expect(readFileSync(join(folder, 'asked'), 'utf8')).toBe(
		`devices\n-s emulator-5554 reverse tcp:${port} tcp:${port}\n`,
	)
})

test('leaves the review already open on the port to the apps', async () => {
	const { close, port } = await startServer(folder, {
		port: 0,
	})

	closing.push(close)
	await run(
		[
			'--port',
			String(port),
		],
		`A review is already open on port ${port}: the apps use that one.`,
	)

	expect(refused).toEqual([])
	expect(process.exitCode).toBeUndefined()
})

test('asks for another port when another program has it', async () => {
	const other = createServer((_request, response) => {
		response.end('{}')
	})
	const port = await listen(other)

	closing.push(
		() =>
			new Promise((resolve) => {
				other.close(() => resolve())
				other.closeAllConnections()
			}),
	)
	await run(
		[
			'--port',
			String(port),
		],
		'The port is taken by another program: choose one with --port.',
	)

	expect(process.exitCode).toBe(1)
})

test('ends with the reason when an option is wrong', async () => {
	await run(
		[
			'--port',
			'first',
		],
		'“first” is not a port.',
	)

	expect(process.exitCode).toBe(1)
})
