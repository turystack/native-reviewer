import { expect, test } from 'vitest'

import { DEFAULT_PORT, readOptions, USAGE } from './options.js'

test('uses the port the apps look for when none is given', () => {
	expect(readOptions([])).toEqual({
		cases: undefined,
		directory: undefined,
		help: false,
		port: DEFAULT_PORT,
	})
	expect(USAGE).toContain(`Default: ${DEFAULT_PORT}`)
})

test('reads every option', () => {
	expect(
		readOptions([
			'--port=5000',
			'--directory',
			'reviews',
			'--cases',
			'checks',
			'--help',
		]),
	).toEqual({
		cases: 'checks',
		directory: 'reviews',
		help: true,
		port: 5000,
	})
})

test.each([
	'0',
	'65536',
	'47.5',
	'first',
])('refuses the port %s', (port) => {
	expect(() =>
		readOptions([
			'--port',
			port,
		]),
	).toThrow(new TypeError(`“${port}” is not a port.`))
})

test('accepts the last port there is', () => {
	expect(
		readOptions([
			'--port',
			'65535',
		]).port,
	).toBe(65_535)
})

test('refuses an option it does not have', () => {
	expect(() =>
		readOptions([
			'--watch',
		]),
	).toThrow("Unknown option '--watch'")
})
