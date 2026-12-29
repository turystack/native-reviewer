import { execFile } from 'node:child_process'
import { readFile } from 'node:fs/promises'
import { join, sep } from 'node:path'
import { promisify } from 'node:util'

const run = promisify(execFile)
const FRESH_MS = 30_000

type Platform = 'android' | 'ios'

const LANGUAGES: Record<
	Platform,
	{
		declaration: RegExp
		extension: string
	}
> = {
	android: {
		declaration: /\bfun\s+(?:<[^>]*>\s*)?(?:[\w.]+\.)?([A-Z]\w*)\s*\(/gu,
		extension: '.kt',
	},
	ios: {
		declaration: /\b(?:struct|class)\s+([A-Z]\w*)/gu,
		extension: '.swift',
	},
}

/** A component of a test declares names the app has too. */
const TESTS = /(^|\/)(\w*Tests?|androidTest)\//u

type Index = Map<string, string[]>

/** What git follows and what is new, never what is built or ignored. */
async function filesOf(workspace: string): Promise<string[]> {
	const { stdout } = await run(
		'git',
		[
			'ls-files',
			'-z',
			'--cached',
			'--others',
			'--exclude-standard',
			'--',
			'*.swift',
			'*.kt',
		],
		{
			cwd: workspace,
			maxBuffer: 64 * 1024 * 1024,
		},
	)

	return [
		...new Set(stdout.split('\0')),
	].filter((file) => file !== '' && !TESTS.test(file))
}

async function read(workspace: string): Promise<Index> {
	const index: Index = new Map()

	await Promise.all(
		(await filesOf(workspace)).map(async (file) => {
			const platform = file.endsWith('.kt') ? 'android' : 'ios'
			// Deleted and not committed yet: git still lists it.
			const text = await readFile(join(workspace, file), 'utf8').catch(() => '')

			for (const [, name] of text.matchAll(LANGUAGES[platform].declaration)) {
				const key = `${platform}:${name}`
				const files = index.get(key) ?? []

				if (!files.includes(file)) {
					index.set(key, [
						...files,
						file,
					])
				}
			}
		}),
	)

	return index
}

/**
 * The file a component is declared in. An app on a device knows its components
 * by name alone, so the address it sends is `platform:app:Name`. With the same
 * name in two apps, the one in the folder of the app that asked. When there is
 * no telling, null: a wrong file is worse than none.
 */
export function createSourceFiles(workspace: string) {
	let known: Promise<Index> | null = null
	let readAt = 0

	return async (address: string): Promise<string | null> => {
		const [platform = '', app = '', name = ''] = address.split(':')

		if (!known || Date.now() - readAt > FRESH_MS) {
			readAt = Date.now()
			known = read(workspace).catch(() => new Map())
		}

		const files = (await known).get(`${platform}:${name}`) ?? []
		const own = files.filter((file) => file.split('/').includes(app))
		const [file, another] = files.length > 1 ? own : files

		return file && !another ? join(workspace, file.split('/').join(sep)) : null
	}
}
