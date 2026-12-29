import { execFileSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { dirname, join } from 'node:path'

import { afterEach, beforeEach, expect, test } from 'vitest'

import { createSourceFiles } from './source-file.js'

let folder: string

beforeEach(() => {
	folder = mkdtempSync(join(tmpdir(), 'native-reviewer-'))
	execFileSync('git', [
		'init',
		'-q',
		folder,
	])

	for (const [file, text] of Object.entries({
		'.gitignore': 'build/',
		'apps/management/ios/HomePage.swift': 'struct HomePage: View {}',
		'apps/member/android/HomePage.kt':
			'@Composable\nfun HomePage() {}\nfun ColumnScope.OrderRow(id: String) {}',
		'apps/member/ios/build/OrderCard.swift': 'struct OrderCard: View {}',
		'apps/member/ios/HomePage.swift': 'struct HomePage: View {}',
		'apps/member/ios/MemberAppTests/OnlyInTests.swift': 'struct OnlyInTests {}',
		'packages/ui/One.swift': 'struct Repeated: View {}',
		'packages/ui/Two.swift': 'struct Repeated: View {}',
	})) {
		mkdirSync(join(folder, dirname(file)), {
			recursive: true,
		})
		writeFileSync(join(folder, file), text)
	}
})

afterEach(() => {
	rmSync(folder, {
		force: true,
		recursive: true,
	})
})

test.each([
	[
		'ios:member:HomePage',
		'apps/member/ios/HomePage.swift',
	],
	[
		'android:member:HomePage',
		'apps/member/android/HomePage.kt',
	],
	[
		'android:member:OrderRow',
		'apps/member/android/HomePage.kt',
	],
	[
		'ios:member:Repeated',
		null,
	],
	[
		'ios:member:OnlyInTests',
		null,
	],
	[
		'ios:member:OrderCard',
		null,
	],
])('%s is in %s', async (address, file) => {
	expect(await createSourceFiles(folder)(address)).toBe(
		file && join(folder, file),
	)
})

test('leaves out a file deleted and not committed yet', async () => {
	execFileSync('git', [
		'-C',
		folder,
		'add',
		'.',
	])
	rmSync(join(folder, 'packages/ui/Two.swift'))

	expect(await createSourceFiles(folder)('ios:member:Repeated')).toBe(
		join(folder, 'packages/ui/One.swift'),
	)
})

test('counts once a component a file declares twice', async () => {
	writeFileSync(
		join(folder, 'packages/ui/Twice.kt'),
		'fun Twice(id: Int) {}\nfun Twice(id: String) {}',
	)

	expect(await createSourceFiles(folder)('android:member:Twice')).toBe(
		join(folder, 'packages/ui/Twice.kt'),
	)
})

test('knows no component outside of a git workspace', async () => {
	rmSync(join(folder, '.git'), {
		force: true,
		recursive: true,
	})

	expect(await createSourceFiles(folder)('ios:member:HomePage')).toBeNull()
})
