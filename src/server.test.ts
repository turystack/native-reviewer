import { execFileSync } from 'node:child_process'
import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { writeFile } from 'node:fs/promises'
import { createServer, request } from 'node:http'
import type { AddressInfo } from 'node:net'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

import { afterEach, beforeEach, expect, test, vi } from 'vitest'

import { BASE, isServing, startServer } from './server.js'

const CONTRACT = fileURLToPath(new URL('../contract/', import.meta.url))
const PIXEL =
	'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='

let folder: string
let server: Awaited<ReturnType<typeof startServer>>

const fixture = (name: string) =>
	JSON.parse(readFileSync(join(CONTRACT, name), 'utf8'))

/** As the apps ask: the origin is the server's own address. */
async function ask(path: string, init: RequestInit = {}) {
	const origin = `http://localhost:${server.port}`
	const response = await fetch(
		`http://localhost:${server.port}${BASE}/${path}`,
		{
			...init,
			headers: {
				'Content-Type': 'application/json',
				Origin: origin,
			},
		},
	)

	return {
		body: (await response.json()) as {
			mark: Record<string, unknown>
		},
		status: response.status,
	}
}

beforeEach(async () => {
	vi.stubEnv('GIT_CONFIG_GLOBAL', '/dev/null')
	vi.stubEnv('GIT_CONFIG_SYSTEM', '/dev/null')
	folder = mkdtempSync(join(tmpdir(), 'native-reviewer-'))
	execFileSync('git', [
		'init',
		'-q',
		folder,
	])
	await writeFile(join(folder, 'package.json'), '{"workspaces":[]}')
	mkdirSync(join(folder, 'apps/member/ios'), {
		recursive: true,
	})
	mkdirSync(join(folder, 'apps/management/ios'), {
		recursive: true,
	})
	await writeFile(
		join(folder, 'apps/member/ios/OrderCard.swift'),
		'struct OrderCard: View {}\nstruct OrdersPage: View {}',
	)
	await writeFile(
		join(folder, 'apps/management/ios/OrdersPage.swift'),
		'struct OrdersPage: View {}',
	)
	cpSync(join(CONTRACT, 'folder'), join(folder, '.review'), {
		recursive: true,
	})
	server = await startServer(folder, {
		port: 0,
	})
})

afterEach(async () => {
	await server.close()
	vi.unstubAllEnvs()
	rmSync(folder, {
		force: true,
		recursive: true,
	})
})

test.each([
	[
		'rounds.json',
		'rounds',
	],
	[
		'page.json',
		'page?app=member&path=%2Forders',
	],
	[
		'cases.json',
		'cases?app=member&path=%2Forders',
	],
])('answers what the apps read in contract/answers/%s', async (name, path) => {
	const { body, status } = await ask(path)

	expect(status).toBe(200)
	expect(body).toEqual(fixture(`answers/${name}`))
})

test.each([
	'element-mark.json',
	'note.json',
])('takes the mark the apps send in contract/%s', async (name) => {
	const mark = fixture(name)
	const { body, status } = await ask('marks', {
		body: JSON.stringify({
			mark,
			screenshots: {
				crop: null,
				screen: mark.mark ? PIXEL : null,
			},
		}),
		method: 'POST',
	})
	const { component_files, ...sent } = mark

	expect(status).toBe(201)
	expect(body.mark).toMatchObject(sent)
	expect(body.mark.component_files).toEqual(
		Object.keys(component_files).length > 0
			? {
					OrderCard: 'apps/member/ios/OrderCard.swift',
					OrdersPage: 'apps/member/ios/OrderCard.swift',
				}
			: {},
	)
})

test('refuses a page of another site and a write without an origin', async () => {
	const path = `http://127.0.0.1:${server.port}${BASE}/finish`
	const refused = await fetch(path, {
		headers: {
			Origin: 'https://example.com',
		},
		method: 'POST',
	})
	const nameless = await new Promise<number | undefined>((resolve, reject) => {
		request(
			path,
			{
				method: 'POST',
			},
			(response) => {
				response.resume()
				resolve(response.statusCode)
			},
		)
			.once('error', reject)
			.end()
	})

	expect([
		refused.status,
		nameless,
	]).toEqual([
		403,
		403,
	])
})

test('answers nothing outside of its own address', async () => {
	const response = await fetch(`http://localhost:${server.port}/rounds`)

	expect(response.status).toBe(404)
})

test('knows a review that is already open', async () => {
	expect(await isServing(server.port)).toBe(true)
	expect(await isServing(1)).toBe(false)
})

test('takes what a person does with a mark on the app', async () => {
	const mark = 'marks/2026-12-27-round-1-k3f9/20261227-140211-a07c'
	const note = 'marks/2026-12-27-round-1-k3f9/20261227-140500-b18d'
	const patch = (path: string, body: object) =>
		ask(path, {
			body: JSON.stringify(body),
			method: 'PATCH',
		}).then(({ status }) => status)

	expect([
		await patch(mark, {
			action: 'approve',
		}),
		await patch(mark, {
			action: 'reopen',
			comment: 'Still another green',
		}),
		await patch(mark, {
			action: 'edit',
			comment: 'The green of Paid',
			scope: {
				type: 'here',
			},
		}),
		await patch(note, {
			action: 'reply',
			comment: 'On every screen',
		}),
	]).toEqual([
		200,
		200,
		200,
		200,
	])
	expect(
		(
			await ask(note, {
				body: '{}',
				method: 'DELETE',
			})
		).status,
	).toBe(200)
	expect(
		(
			await ask('finish', {
				body: '{}',
				method: 'POST',
			})
		).status,
	).toBe(200)
})

test('takes what a person answers about a case on the app', async () => {
	const seen = {
		given: 'The order was already paid',
		then: 'The button is not there',
	}
	const answers = [
		await ask('cases/orders.json/pay-twice', {
			body: JSON.stringify({
				...seen,
				answer: 'right',
			}),
			method: 'PATCH',
		}),
		await ask('cases/orders.json/pay-twice', {
			body: JSON.stringify({
				...seen,
				answer: 'wrong',
				comment: 'It is there, off',
			}),
			method: 'PATCH',
		}),
		await ask('cases/orders.json', {
			body: JSON.stringify({
				path: '/orders',
				text: 'An order of another person',
			}),
			method: 'POST',
		}),
	]

	expect(answers.map(({ status }) => status)).toEqual([
		200,
		200,
		201,
	])
})

test('refuses a port that is already taken', async () => {
	await expect(
		startServer(folder, {
			port: server.port,
		}),
	).rejects.toMatchObject({
		code: 'EADDRINUSE',
	})
})

test('opens on the first address when another program has the second', async () => {
	const other = createServer()

	await new Promise<void>((resolve) => {
		other.listen(0, '::1', resolve)
	})

	const { port } = other.address() as AddressInfo
	const opened = await startServer(folder, {
		port,
	})

	try {
		expect(opened.port).toBe(port)
		expect(await isServing(port)).toBe(true)
	} finally {
		await opened.close()
		await new Promise((resolve) => other.close(resolve))
	}
})
