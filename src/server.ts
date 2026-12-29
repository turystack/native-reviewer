import { createServer, type Server } from 'node:http'
import type { AddressInfo } from 'node:net'

import { openReview, workspaceRootOf } from '@turystack/react-reviewer/server'

import type { Options } from './options.js'
import { createSourceFiles } from './source-file.js'

export const BASE = '/@native-reviewer'

const listening = (server: Server, port: number, host: string) =>
	new Promise<void>((resolve, reject) => {
		server.once('error', reject)
		server.listen(port, host, () => {
			server.off('error', reject)
			resolve()
		})
	})

/**
 * The routes of react-reviewer, for apps on a device. The simulator shares this
 * computer's network and Android comes through `adb reverse`, so it listens on
 * this computer alone and still asks every request to be from localhost.
 */
export async function startServer(
	root: string,
	{ cases, directory, port }: Pick<Options, 'cases' | 'directory' | 'port'>,
) {
	const workspace = workspaceRootOf(root)
	const watching = new AbortController()
	const routes = await openReview(
		root,
		{
			cases,
			directory,
			fileOf: createSourceFiles(workspace),
			signal: watching.signal,
		},
		workspace,
	)
	const answer: Parameters<typeof createServer>[1] = (request, response) => {
		if (!request.url?.startsWith(`${BASE}/`)) {
			response.statusCode = 404
			response.end()

			return
		}

		request.url = request.url.slice(BASE.length)
		void routes(request, response)
	}
	const server = createServer(answer)
	const second = createServer(answer)

	try {
		await listening(server, port, '127.0.0.1')
	} catch (error) {
		watching.abort()
		throw error
	}

	const { port: actual } = server.address() as AddressInfo
	// `localhost` may be either one. A computer without IPv6 has only the first.
	await listening(second, actual, '::1').catch(() => null)

	return {
		close: async () => {
			watching.abort()
			await Promise.all(
				[
					server,
					second,
				].map(
					(each) =>
						new Promise<void>((resolve) => {
							each.close(() => resolve())
							each.closeAllConnections()
						}),
				),
			)
		},
		port: actual,
		workspace,
	}
}

/** Whether what answers on the port is this same server, opened before. */
export async function isServing(port: number): Promise<boolean> {
	try {
		const response = await fetch(`http://127.0.0.1:${port}${BASE}/page`)

		return 'waiting_cases' in ((await response.json()) as object)
	} catch {
		return false
	}
}
