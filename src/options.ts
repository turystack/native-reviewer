import { parseArgs } from 'node:util'

/** The apps look for the server here, unless they are told another one. */
export const DEFAULT_PORT = 4748

export const USAGE = `Usage: native-reviewer [options]

  --port <number>       Where the apps find it. Default: ${DEFAULT_PORT}
  --directory <folder>  Folder of the records. Default: .review at the workspace root
  --cases <folder>      Folder of the test cases. Default: cases in the folder of the records
  --help                Shows this`

export type Options = {
	cases?: string
	directory?: string
	help: boolean
	port: number
}

export function readOptions(argumentList: string[]): Options {
	const { values } = parseArgs({
		args: argumentList,
		options: {
			cases: {
				type: 'string',
			},
			directory: {
				type: 'string',
			},
			help: {
				default: false,
				type: 'boolean',
			},
			port: {
				default: String(DEFAULT_PORT),
				type: 'string',
			},
		},
	})
	const port = Number(values.port)

	if (!Number.isInteger(port) || port < 1 || port > 65_535) {
		throw new TypeError(`“${values.port}” is not a port.`)
	}

	return {
		cases: values.cases,
		directory: values.directory,
		help: values.help,
		port,
	}
}
