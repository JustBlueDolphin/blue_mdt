// Made with AI. Tests use only synthetic calls and local projection maths.
import test from 'node:test'
import assert from 'node:assert/strict'
import { ATLAS, atlasTiles, fit, lists, markers } from '../src/modules/cad/board.js'

test('the live map loads the 16 local tiles only in the tablet', () => {
    assert.deepEqual(atlasTiles('https://mdt.test'), [])
    const tiles = atlasTiles('https://cfx-nui-blue_mdt')
    assert.equal(new Set(tiles).size, 16)
    assert.equal(tiles[0], 'https://cfx-nui-blue_dispatch/web/build/map/0_0.webp')
    assert.equal(tiles[15], 'https://cfx-nui-blue_dispatch/web/build/map/3_3.webp')
})

test('calls and units share visible assignments and discard inactive rows', () => {
    const { calls, units } = lists({
        units: [{ citizenid: 'A', name: 'Officer' }],
        calls: [
            { id: 2, priority: 3, units: {} },
            { id: 3, priority: 1, status: 'closed', units: ['A'] },
            { id: 1, priority: 1, units: ['A', 'hidden'] },
        ],
    })
    assert.deepEqual(calls.map(row => row.id), [1, 2])
    assert.deepEqual(calls[0].crew.map(row => row.citizenid), ['A'])
    assert.deepEqual(units[0].calls.map(row => row.id), [1])
    assert.deepEqual(lists({ units: {}, calls: {} }), { calls: [], units: [] })
})

test('markers track the atlas on resize, group neighbours and omit unknown positions', () => {
    const x = (ATLAS.maxX + ATLAS.minX) / 2
    const y = (ATLAS.maxY + ATLAS.minY) / 2
    for (const [width, height] of [[375, 600], [1280, 720], [1600, 1600]]) {
        const groups = markers([{ x, y }, { x: x + 1, y }, {}, { x, y: y + 2500 }], width, height, ATLAS)
        assert.equal(groups.length, 2)
        assert.equal(groups[0].items.length, 2)
        assert.equal(groups[0].x, width / 2)
        assert.equal(groups[0].y, height / 2)
        assert.equal(groups[1].y, height / 2 - 2500 * fit(width, height, ATLAS).scale)
    }
})
