#!/usr/bin/env node
import { findBridge, followDevices } from './devices.js'
import { readOptions, USAGE } from './options.js'
import { isServing, startServer } from './server.js'

async function main() {
	const options = readOptions(process.argv.slice(2))

	if (options.help) {
		console.log(USAGE)

		return
	}

	const { close, port, workspace } = await startServer(process.cwd(), options)
	console.log(`Review of ${workspace}, on port ${port}.`)
	console.log('Open the app in development: the Review button shows up on it.')

	const bridge = findBridge()
	const stop = bridge
		? followDevices(bridge, port, (serial) =>
				console.log(`Android ${serial} reaches it.`),
			)
		: () => {}

	for (const signal of [
		'SIGINT',
		'SIGTERM',
	] as const) {
		process.once(signal, () => {
			stop()
			void close().then(() => process.exit(0))
		})
	}
}

main().catch(async (error: NodeJS.ErrnoException) => {
	const { port } =
		error.code === 'EADDRINUSE'
			? readOptions(process.argv.slice(2))
			: {
					port: 0,
				}

	if (port && (await isServing(port))) {
		console.log(
			`A review is already open on port ${port}: the apps use that one.`,
		)

		return
	}

	console.error(
		error.code === 'EADDRINUSE'
			? 'The port is taken by another program: choose one with --port.'
			: error.message,
	)
	process.exitCode = 1
})
