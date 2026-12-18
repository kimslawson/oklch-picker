// Tests for affinity/src/core.js. Reference values come from Oklchroma
// itself (the same ones the Swift tests use) and from culori, the library
// Oklchroma uses, when it's available next to this repository.
//   node --test affinity/test
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const require = createRequire(import.meta.url);
const core = require('../src/core.js');
const close = (a, b, tol = 1e-4) => Math.abs(a - b) <= tol;
const hueClose = (a, b, tol = 1e-3) => { const d = Math.abs(a - b) % 360; return Math.min(d, 360 - d) <= tol; };

test('pure red matches reference', () => {
    const red = core.parseHex('#ff0000').color;
    assert.ok(close(red.l, 0.627955, 1e-5) && close(red.c, 0.257683, 1e-5) && close(red.h, 29.2339, 1e-3));
});

test('hex round-trips', () => {
    for (const h of ['#000000', '#ffffff', '#4d84df', '#123456', '#c0ffee', '#808080']) {
        assert.equal(core.hex(core.parseHex(h).color), h);
    }
});

test('hex with alpha', () => {
    const c = { l: 0.62, c: 0.15, h: 260 };
    assert.equal(core.hex(c, 1), '#4d84df');
    assert.equal(core.hex(c, 0.5), '#4d84df80');
    const p = core.parse('#4d84df80');
    assert.equal(core.hex(p.color), '#4d84df');
    assert.ok(close(p.alpha, 128 / 255));
    assert.equal(core.parseHex('#4d84df8'), null);
});

test('gamut mapping matches Oklchroma hex output', () => {
    assert.equal(core.hex({ l: 0.7, c: 0.3, h: 145 }), '#00c300');
    assert.equal(core.hex({ l: 0.62, c: 0.15, h: 260 }), '#4d84df');
    assert.equal(core.hex({ l: 0.9, c: 0.37, h: 100 }), '#ffdf00');
    assert.equal(core.hex({ l: 1, c: 0.2, h: 260 }), '#ffffff');
});

test('ramps match Oklchroma', () => {
    const refs = [
        [{ l: 0.62, c: 0.15, h: 260 }, 'none', [[0.124, 0.071692, 277.52], [0.248, 0.111898, 275.04], [0.372, 0.126153, 272.56], [0.496, 0.119992, 270.08], [0.62, 0.098952, 267.6], [0.696, 0.07617, 266.08], [0.772, 0.052805, 264.56], [0.848, 0.030935, 263.04], [0.924, 0.01264, 261.52], [1, 0, 260]]],
        [{ l: 0.7, c: 0.3, h: 145 }, 'srgb', [[0.14, 0.030341, 162.2], [0.28, 0.045965, 159.4], [0.42, 0.049694, 156.6], [0.56, 0.044352, 153.8], [0.7, 0.03276, 151], [0.76, 0.024077, 149.8], [0.82, 0.015941, 148.6], [0.88, 0.00887, 147.4], [0.94, 0.003384, 146.2], [1, 0, 145]]],
        [{ l: 0.7, c: 0.3, h: 145 }, 'p3', [[0.14, 0.039443, 162.2], [0.28, 0.059754, 159.4], [0.42, 0.064603, 156.6], [0.56, 0.057658, 153.8], [0.7, 0.042588, 151], [0.76, 0.0313, 149.8], [0.82, 0.020723, 148.6], [0.88, 0.011532, 147.4], [0.94, 0.004399, 146.2], [1, 0, 145]]],
        [{ l: 0.45, c: 0.2, h: 30 }, 'srgb', [[0.09, 0.023948, 48.2], [0.18, 0.039144, 46.4], [0.27, 0.04691, 44.6], [0.36, 0.048568, 42.8], [0.45, 0.045441, 41], [0.56, 0.038537, 38.8], [0.67, 0.028566, 36.6], [0.78, 0.017503, 34.4], [0.89, 0.007323, 32.2], [1, 0, 30]]],
    ];
    for (const [base, fit, expected] of refs) {
        const got = core.shades(base, core.defaults, fit);
        got.forEach((s, i) => {
            assert.ok(close(s.l, expected[i][0], 2e-6), `L ${fit} ${i}`);
            assert.ok(close(s.c, expected[i][1], 2e-6), `C ${fit} ${i}: ${s.c} vs ${expected[i][1]}`);
            assert.ok(hueClose(s.h, expected[i][2]), `H ${fit} ${i}`);
        });
    }
});

test('css formatting and parsing', () => {
    const c = { l: 0.62, c: 0.15, h: 260 };
    assert.equal(core.css(c), 'oklch(62.0% 0.150 260)');
    assert.equal(core.css(c, 0.5), 'oklch(62.0% 0.150 260 / 50%)');
    assert.equal(core.css({ l: 0.6234, c: 0.12345, h: 260.5 }), 'oklch(62.34% 0.1235 260.5)');
    const a = core.parse('oklch(62% 0.15 260 / 50%)');
    assert.ok(close(a.color.l, 0.62) && close(a.color.c, 0.15) && close(a.color.h, 260) && close(a.alpha, 0.5));
    assert.equal(core.parse('oklch(62% 0.15 260)').alpha, null);
    assert.ok(close(core.parse('70 0.2 -30').color.h, 330));
    assert.equal(core.parse('oklch(1 2)'), null);
    assert.equal(core.parse('oklch(62% 0.15 260 / abc)'), null);
});

// Compare with culori directly when Oklchroma's checkout (with node_modules) is next door.
const here = path.dirname(fileURLToPath(import.meta.url));
const culoriPath = path.resolve(here, '../../../oklchroma/node_modules/culori/src/index.js');
test('agrees with culori on P3, sRGB, and CIE Lab', { skip: !existsSync(culoriPath) && 'culori not found' }, async () => {
    const culori = await import(culoriPath);
    const toP3 = culori.converter('p3'), toLab = culori.converter('lab'), toRgb = culori.converter('rgb');
    for (let i = 0; i < 300; i++) {
        const c = { l: Math.random(), c: Math.random() * 0.37, h: Math.random() * 360 };
        const ref = { mode: 'oklch', ...c };
        const p3 = toP3(ref), lab = toLab(ref), rgb = toRgb(ref);
        const mineP3 = core.linear(c, 'p3').map(core.encode), mineRgb = core.linear(c, 'srgb').map(core.encode);
        assert.ok(close(mineP3[0], p3.r, 1e-6) && close(mineP3[1], p3.g, 1e-6) && close(mineP3[2], p3.b, 1e-6), 'p3');
        assert.ok(close(mineRgb[0], rgb.r, 1e-6) && close(mineRgb[1], rgb.g, 1e-6) && close(mineRgb[2], rgb.b, 1e-6), 'srgb');
        const mineLab = core.cieLab(c);
        assert.ok(close(mineLab.l, lab.l, 1e-6) && close(mineLab.a, lab.a, 1e-6) && close(mineLab.b, lab.b, 1e-6), 'lab');
        // Lab back to OKLCH, compared with culori (a strict round trip drifts slightly
        // for colors far outside every gamut, in culori too).
        const back = core.fromCieLab(mineLab, c.h);
        const refBack = culori.converter('oklch')({ mode: 'lab', ...mineLab });
        assert.ok(close(back.l, refBack.l, 1e-6) && close(back.c, refBack.c, 1e-6), 'lab to oklch');
        assert.equal(core.isInGamut(c, 'p3'), culori.inGamut('p3')(ref), 'p3 gamut check');
    }
});
