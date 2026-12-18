// OKLCH for Affinity: the dialog.
// Built from affinity/src by scripts/build-affinity.sh. Edit the sources, not this file.

// OKLCH color math for the Affinity script: a port of the native picker's
// OKLCHCore (Swift), which is itself a port of Oklchroma's color.ts using
// culori's coefficients. Plain JavaScript with no dependencies, so it runs
// in Affinity's script engine and in Node (for tests).
//
// Colors are { l, c, h }: lightness 0…1, chroma 0…~0.4, hue in degrees.

const OKLCHCore = (() => {
    'use strict';

    // ---- Conversions --------------------------------------------------

    function toLab(c) {
        const rad = c.h * Math.PI / 180;
        return { l: c.l, a: c.c * Math.cos(rad), b: c.c * Math.sin(rad) };
    }

    /** OKLab → OKLCH. Achromatic colors keep `fallbackHue`. */
    function toLch(lab, fallbackHue = 0) {
        const c = Math.hypot(lab.a, lab.b);
        let h = c < 1e-6 ? fallbackHue : Math.atan2(lab.b, lab.a) * 180 / Math.PI;
        if (h < 0) h += 360;
        return { l: lab.l, c, h };
    }

    function linearSRGBFromOKLab(lab) {
        const l = (lab.l + 0.3963377773761749 * lab.a + 0.2158037573099136 * lab.b) ** 3;
        const m = (lab.l - 0.1055613458156586 * lab.a - 0.0638541728258133 * lab.b) ** 3;
        const s = (lab.l - 0.0894841775298119 * lab.a - 1.2914855480194092 * lab.b) ** 3;
        return [
            4.0767416360759574 * l - 3.3077115392580616 * m + 0.2309699031821044 * s,
            -1.2684379732850317 * l + 2.6097573492876887 * m - 0.3413193760026573 * s,
            -0.0041960761386756 * l - 0.7034186179359362 * m + 1.7076146940746117 * s,
        ];
    }

    function oklabFromLinearSRGB([r, g, b]) {
        const l = Math.cbrt(0.412221469470763 * r + 0.5363325372617348 * g + 0.0514459932675022 * b);
        const m = Math.cbrt(0.2119034958178252 * r + 0.6806995506452344 * g + 0.1073969535369406 * b);
        const s = Math.cbrt(0.0883024591900564 * r + 0.2817188391361215 * g + 0.6299787016738222 * b);
        return {
            l: 0.210454268309314 * l + 0.7936177747023054 * m - 0.0040720430116193 * s,
            a: 1.9779985324311684 * l - 2.4285922420485799 * m + 0.450593709617411 * s,
            b: 0.0259040424655478 * l + 0.7827717124575296 * m - 0.8086757549230774 * s,
        };
    }

    // sRGB and Display P3 both go through CIE XYZ (D65), as in CSS Color 4 / culori.
    function xyzFromLinearSRGB([r, g, b]) {
        return [
            0.4123907992659593 * r + 0.357584339383878 * g + 0.1804807884018343 * b,
            0.2126390058715102 * r + 0.715168678767756 * g + 0.0721923153607337 * b,
            0.0193308187155918 * r + 0.119194779794626 * g + 0.9505321522496607 * b,
        ];
    }

    function linearSRGBFromXYZ([x, y, z]) {
        return [
            x * 3.2409699419045226 - y * 1.5373831775700939 - 0.4986107602930034 * z,
            x * -0.9692436362808796 + y * 1.8759675015077204 + 0.0415550574071756 * z,
            x * 0.0556300796969936 - y * 0.2039769588889765 + 1.0569715142428784 * z,
        ];
    }

    function linearP3FromLinearSRGB(rgb) {
        const [x, y, z] = xyzFromLinearSRGB(rgb);
        return [
            x * 2.4934969119414263 - y * 0.9313836179191242 - 0.402710784450717 * z,
            x * -0.8294889695615749 + y * 1.7626640603183465 + 0.0236246858419436 * z,
            x * 0.0358458302437845 - y * 0.0761723892680418 + 0.9568845240076871 * z,
        ];
    }

    function linearSRGBFromLinearP3([r, g, b]) {
        return linearSRGBFromXYZ([
            0.486570948648216 * r + 0.265667693169093 * g + 0.1982172852343625 * b,
            0.2289745640697487 * r + 0.6917385218365062 * g + 0.079286914093745 * b,
            0.0451133818589026 * g + 1.043944368900976 * b,
        ]);
    }

    /** Linear-light RGB of an OKLCH color in 'srgb' or 'p3'. */
    function linear(c, space) {
        const srgb = linearSRGBFromOKLab(toLab(c));
        return space === 'srgb' ? srgb : linearP3FromLinearSRGB(srgb);
    }

    function fromLinear(rgb, space, fallbackHue = 0) {
        const srgb = space === 'srgb' ? rgb : linearSRGBFromLinearP3(rgb);
        return toLch(oklabFromLinearSRGB(srgb), fallbackHue);
    }

    /** sRGB / Display P3 transfer curve (extended symmetrically past 0…1). */
    function encode(x) {
        const v = Math.abs(x);
        return Math.sign(x) * (v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055);
    }

    function decode(x) {
        const v = Math.abs(x);
        return Math.sign(x) * (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
    }

    /** CIE Lab (D50, Bradford-adapted), as culori's 'lab' mode and Affinity's Lab colours use. */
    function cieLab(c) {
        const [x, y, z] = xyzFromLinearSRGB(linearSRGBFromOKLab(toLab(c)));
        const x50 = 1.0479298208405488 * x + 0.022946793341019088 * y - 0.05019222954313557 * z;
        const y50 = 0.029627815688159344 * x + 0.990434484573249 * y - 0.01707382502938514 * z;
        const z50 = -0.009243058152591178 * x + 0.015055144896577895 * y + 0.7518742899580008 * z;
        const e = 216 / 24389, k = 24389 / 27;
        const f = t => (t > e ? Math.cbrt(t) : (k * t + 16) / 116);
        const fx = f(x50 / (0.3457 / 0.3585)), fy = f(y50), fz = f(z50 / ((1 - 0.3457 - 0.3585) / 0.3585));
        return { l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz) };
    }

    /** Inverse of cieLab (for reading Lab colours back from Affinity). */
    function fromCieLab(lab, fallbackHue = 0) {
        const e = 216 / 24389, k = 24389 / 27;
        const fy = (lab.l + 16) / 116, fx = lab.a / 500 + fy, fz = fy - lab.b / 200;
        const inv = f => (f ** 3 > e ? f ** 3 : (116 * f - 16) / k);
        const x50 = inv(fx) * (0.3457 / 0.3585);
        const y50 = lab.l > k * e ? fy ** 3 : lab.l / k;
        const z50 = inv(fz) * ((1 - 0.3457 - 0.3585) / 0.3585);
        const x = 0.9554734527042182 * x50 - 0.023098536874261423 * y50 + 0.0632593086610217 * z50;
        const y = -0.028369706963208136 * x50 + 1.0099954580058226 * y50 + 0.021041398966943008 * z50;
        const z = 0.012314001688319899 * x50 - 0.020507696433477912 * y50 + 1.3303659366080753 * z50;
        return fromLinear(linearSRGBFromXYZ([x, y, z]), 'srgb', fallbackHue);
    }

    // ---- Gamut --------------------------------------------------------

    const inCube = (rgb, tol) => rgb.every(v => v >= -tol && v <= 1 + tol);
    /** Exact check (as culori), used for the ramp fit so shades match Oklchroma. */
    const isInGamut = (c, space) => inCube(linear(c, space), 1e-12);
    /** Tolerant check for anything shown to the user (absorbs float noise). */
    const appearsInGamut = (c, space) => inCube(linear(c, space), 1e-5);
    const clip = rgb => rgb.map(v => Math.min(1, Math.max(0, v)));

    function deltaEOK(x, y) {
        return Math.hypot(x.l - y.l, x.a - y.a, x.b - y.b);
    }

    /** CSS Color 4 gamut mapping (as culori's toGamut): linear RGB in `space`. */
    function gamutMap(origin, space) {
        if (origin.l >= 1) return [1, 1, 1];
        if (origin.l <= 0) return [0, 0, 0];
        if (isInGamut(origin, space)) return linear(origin, space);
        const jnd = 0.02, epsilon = 0.0001;
        let lo = 0, hi = origin.c, loInGamut = true;
        const current = { ...origin };
        const distance = (clipped, cur) => deltaEOK(toLab(fromLinear(clipped, space)), toLab(cur));
        let clipped = clip(linear(current, space));
        if (distance(clipped, current) < jnd) return clipped;
        while (hi - lo > epsilon) {
            const chroma = (lo + hi) / 2;
            current.c = chroma;
            if (loInGamut && isInGamut(current, space)) { lo = chroma; continue; }
            clipped = clip(linear(current, space));
            const e = distance(clipped, current);
            if (e < jnd) {
                if (jnd - e < epsilon) return clipped;
                loInGamut = false;
                lo = chroma;
            } else {
                hi = chroma;
            }
        }
        return clipped;
    }

    // ---- Shade ramp (Oklchroma's computeScaleOklch / gamut fit) ----------

    const steps = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100];
    const curves = { linear: [0.33, 0.33, 0.67, 0.67], easeOut: [0, 0, 0.58, 1] };
    const defaults = { hueShift: 20, chromaFloor: 0.015, curve: 'linear' };
    const clamp01 = v => Math.min(1, Math.max(0, v));

    function bezierY(x, [ax, ay, bx, by]) {
        x = clamp01(x);
        const fx = t => 3 * (1 - t) * (1 - t) * t * ax + 3 * (1 - t) * t * t * bx + t * t * t;
        const fy = t => 3 * (1 - t) * (1 - t) * t * ay + 3 * (1 - t) * t * t * by + t * t * t;
        let lo = 0, hi = 1, t = x;
        for (let i = 0; i < 40; i++) {
            t = (lo + hi) / 2;
            if (fx(t) < x) lo = t; else hi = t;
        }
        return clamp01(fy(t));
    }

    function shade(base, step, settings, chromaFloor = settings.chromaFloor) {
        let l = step === 50 ? base.l : step < 50 ? base.l * (step / 50) : base.l + (1 - base.l) * ((step - 50) / 50);
        l = clamp01(l);
        const multiplier = bezierY(clamp01((11 - step / 10) * 0.1), curves[settings.curve] || curves.linear);
        const chroma = Math.max(0, chromaFloor + multiplier * base.c) * 4 * l * (1 - l);
        let h = (base.h + settings.hueShift * (1 - l)) % 360;
        if (h < 0) h += 360;
        return { l, c: chroma, h };
    }

    /** The ten shades; fit 'none' | 'srgb' | 'p3' scales chroma and floor
     *  together until every shade fits (Oklchroma's non-destructive fit). */
    function shades(base, settings = defaults, fit = 'none') {
        const make = (b, floor, s = settings) => steps.map(step => shade(b, step, s, floor));
        const plain = make(base, settings.chromaFloor);
        if (fit !== 'srgb' && fit !== 'p3') return plain;
        const fits = list => list.every(c => isInGamut(c, fit));
        if (fits(plain)) return plain;
        for (let factor = 0.98; factor >= 0; factor -= 0.02) {
            const candidate = make({ ...base, c: base.c * factor }, Math.max(0, settings.chromaFloor * factor));
            if (fits(candidate)) return candidate;
        }
        return make({ ...base, c: base.c * 0.2 }, 0, { ...settings, hueShift: 0 });
    }

    // ---- Formatting and parsing -----------------------------------------

    /** Oklchroma's formatComponentValue: minDecimals unless more are needed (up to max). */
    function component(value, minDecimals, maxDecimals) {
        const scale = 10 ** maxDecimals;
        const rounded = Math.round(value * scale) / scale;
        const fixed = rounded.toFixed(minDecimals);
        if (Number(fixed) === rounded) return fixed;
        return String(Number(rounded.toFixed(maxDecimals)));
    }

    const isOpaque = alpha => alpha >= 0.9995;
    const alphaPercent = alpha => `${component(clamp01(alpha) * 100, 0, 1)}%`;

    function css(c, alpha = 1) {
        const body = `${component(c.l * 100, 1, 2)}% ${component(c.c, 3, 4)} ${component(c.h, 0, 2)}`;
        return isOpaque(alpha) ? `oklch(${body})` : `oklch(${body} / ${alphaPercent(alpha)})`;
    }

    /** #rrggbb (or #rrggbbaa below full opacity), gamut-mapped to sRGB. */
    function hex(c, alpha = 1) {
        const byte = v => Math.round(clamp01(v) * 255).toString(16).padStart(2, '0');
        const rgb = gamutMap(c, 'srgb').map(encode);
        const a = Math.round(clamp01(alpha) * 255);
        return '#' + rgb.map(byte).join('') + (a < 255 ? a.toString(16).padStart(2, '0') : '');
    }

    /** #rgb, #rgba, #rrggbb, #rrggbbaa → { color, alpha|null }, or null. */
    function parseHex(text, fallbackHue = 0) {
        let s = String(text).trim().replace(/^#/, '');
        if (!/^[0-9a-f]+$/i.test(s)) return null;
        if (s.length === 3 || s.length === 4) s = s.split('').map(ch => ch + ch).join('');
        if (s.length !== 6 && s.length !== 8) return null;
        const v = i => parseInt(s.slice(i, i + 2), 16) / 255;
        const color = fromLinear([decode(v(0)), decode(v(2)), decode(v(4))], 'srgb', fallbackHue);
        return { color, alpha: s.length === 8 ? v(6) : null };
    }

    /** oklch(62% 0.15 260 / 50%), 0.62 0.15 260, or a hex color → { color, alpha|null }. */
    function parse(text, fallbackHue = 0) {
        const trimmed = String(text).trim().toLowerCase();
        const asHex = parseHex(trimmed, fallbackHue);
        if (asHex) return asHex;
        let body = trimmed;
        if (body.startsWith('oklch(')) {
            if (!body.endsWith(')')) return null;
            body = body.slice(6, -1);
        }
        let alpha = null;
        const slash = body.indexOf('/');
        if (slash >= 0) {
            const a = body.slice(slash + 1).trim();
            body = body.slice(0, slash);
            if (a !== 'none') {
                const n = a.endsWith('%') ? Number(a.slice(0, -1)) / 100 : Number(a);
                if (a === '' || Number.isNaN(n)) return null;
                alpha = clamp01(n);
            }
        }
        const parts = body.replace(/,/g, ' ').split(/\s+/).filter(Boolean);
        if (parts.length !== 3) return null;
        const num = (s, percentScale) => {
            if (s === 'none') return 0;
            if (s.endsWith('%')) return Number(s.slice(0, -1)) / 100 * percentScale;
            if (s.endsWith('deg')) return Number(s.slice(0, -3));
            return Number(s);
        };
        let l = num(parts[0], 1);
        const c = num(parts[1], 0.4);
        let h = num(parts[2], 360);
        if ([l, c, h].some(Number.isNaN)) return null;
        if (!parts[0].endsWith('%') && l > 1) l /= 100;
        h %= 360;
        if (h < 0) h += 360;
        const color = { l: clamp01(l), c: Math.min(0.5, Math.max(0, c)), h: parts[2] === 'none' ? fallbackHue : h };
        return { color, alpha };
    }

    return {
        toLab, toLch, linear, fromLinear, encode, decode, cieLab, fromCieLab,
        isInGamut, appearsInGamut, gamutMap, deltaEOK,
        steps, curves, defaults, shade, shades,
        component, isOpaque, alphaPercent, css, hex, parseHex, parse,
    };
})();


// Affinity side of the OKLCH script: turning OKLCH into Affinity colours for
// a document, reading colours back from the selection, and building the
// (undoable) commands that apply them. No UI here, so it can be tested
// headlessly through Affinity's MCP server.

const { Colour, ColourProfileSet } = require('/colours.js');
const { CompoundCommandBuilder, DocumentCommand } = require('/commands.js');
const { Selection } = require('/selections.js');
// The Colour wrapper has no getLABA16 with a profile set; the native API does.
const { ColourApi } = require('affinity:colours');

const OKLCHAffinity = (() => {
    'use strict';
    const core = OKLCHCore;

    /** How colours should be written for this document:
     *  'srgb' / 'p3' — RGB values computed exactly by us (optionally linear);
     *  'icc'  — another RGB profile: via Lab, converted by Affinity;
     *  'lab'  — CMYK, Lab or greyscale documents: a Lab colour Affinity converts. */
    function documentTarget(doc) {
        const profile = doc.colourProfile;
        const name = profile?.name || '';
        const format = String(doc.format);
        if (!format.startsWith('RGB')) return { kind: 'lab', profile, name, format };
        const linear = !!profile?.isLinear;
        if (/sRGB/i.test(name)) return { kind: 'srgb', linear, profile, name, format };
        if (/^(Display P3|image P3)/i.test(name)) return { kind: 'p3', linear, profile, name, format };
        return { kind: 'icc', profile, name, format };
    }

    function profileSetFor(doc) {
        const set = ColourProfileSet.create();
        set.setProfileForFormat(doc.format, doc.colourProfile);
        return set;
    }

    function labColour(c, alpha) {
        const lab = core.cieLab(c);
        return Colour.createLABA16({
            l: Math.round(Math.min(100, Math.max(0, lab.l)) * 655.35),
            a: Math.round(Math.min(127, Math.max(-128, lab.a)) * 256),
            b: Math.round(Math.min(127, Math.max(-128, lab.b)) * 256),
            alpha: Math.round(alpha * 65535),
        });
    }

    /** An Affinity Colour for OKLCH `c` in `doc`, gamut-mapped (CSS Color 4,
     *  as Oklchroma) into what the document can hold. */
    function colourFor(doc, c, alpha = 1) {
        const t = documentTarget(doc);
        if (t.kind === 'srgb' || t.kind === 'p3') {
            const lin = core.gamutMap(c, t.kind);
            const v = t.linear ? lin : lin.map(core.encode);
            return Colour.createRGBAuf({ r: v[0], g: v[1], b: v[2], alpha });
        }
        if (t.kind === 'icc') {
            // Map into P3 first (most wide RGB working spaces hold it), then let
            // Affinity's colour management convert Lab into the document profile.
            const mapped = core.fromLinear(core.gamutMap(c, 'p3'), 'p3', c.h);
            const rgb = labColour(mapped, alpha).getRGBAuf(false, profileSetFor(doc));
            return Colour.createRGBAuf({ r: rgb.r, g: rgb.g, b: rgb.b, alpha });
        }
        return labColour(c, alpha);
    }

    /** OKLCH and opacity of an Affinity Colour in `doc` ({ color, alpha }), or null. */
    function oklchFromColour(doc, colour, fallbackHue = 0) {
        if (!colour) return null;
        const t = documentTarget(doc);
        const space = String(colour.colourSpace);
        if (space === 'RGB' && (t.kind === 'srgb' || t.kind === 'p3')) {
            const v = colour.rgbauf;
            const lin = t.linear ? [v.r, v.g, v.b] : [v.r, v.g, v.b].map(core.decode);
            return { color: core.fromLinear(lin, t.kind, fallbackHue), alpha: v.alpha };
        }
        const lab16 = space === 'LAB' ? colour.laba16 : ColourApi.getLABA16(colour.handle, false, profileSetFor(doc).handle);
        const color = core.fromCieLab({ l: lab16.l / 655.35, a: lab16.a / 256, b: lab16.b / 256 }, fallbackHue);
        return { color, alpha: lab16.alpha / 65535 };
    }

    /** The solid colour of a node's fill or stroke, or null (none, gradient, …). */
    function solidColour(node, which) {
        try {
            const descriptor = which === 'stroke' ? node.penFillDescriptor : node.brushFillDescriptor;
            const colour = descriptor?.fill?.colour;
            return colour && colour.isColour !== false ? colour : null;
        } catch (e) {
            return null;
        }
    }

    /** Starting colour for the dialog: the first selected object's fill (or stroke). */
    function selectionColour(doc, nodes, which, fallbackHue) {
        for (const node of nodes) {
            const colour = solidColour(node, which) || solidColour(node, which === 'fill' ? 'stroke' : 'fill');
            const found = colour && oklchFromColour(doc, colour, fallbackHue);
            if (found) return found;
        }
        return null;
    }

    /** Objects ordered left to right, then top to bottom (for spreading shades). */
    function inReadingOrder(nodes) {
        const box = n => { try { return n.getSpreadBaseBox(); } catch (e) { return { x: 0, y: 0 }; } };
        return nodes.map(n => ({ n, b: box(n) }))
            .sort((p, q) => (Math.abs(p.b.x - q.b.x) > 0.5 ? p.b.x - q.b.x : p.b.y - q.b.y))
            .map(p => p.n);
    }

    /** Which of the ten shades each of `count` objects gets: all ten for ten
     *  objects; for fewer, evenly spaced picks from shades 10–90 (shade 100 is
     *  always pure white, which would look like a missing object); for more,
     *  evenly spaced picks with repeats. */
    function shadeIndices(count) {
        if (count <= 1) return [4];
        const last = count < 10 ? 8 : 9;
        return Array.from({ length: count }, (_, i) => Math.round(i * last / (count - 1)));
    }

    /** One undoable command applying `colours[i]` to `nodes[i]` (fill, stroke or both). */
    function applyCommand(doc, nodes, colours, target) {
        const builder = CompoundCommandBuilder.create();
        let count = 0;
        nodes.forEach((node, i) => {
            const colour = colours[Math.min(i, colours.length - 1)];
            const sel = Selection.create(doc, node);
            if (target !== 'stroke') { builder.addCommand(DocumentCommand.createSetBrushFill(sel, colour)); count++; }
            if (target !== 'fill') { builder.addCommand(DocumentCommand.createSetPenFill(sel, colour)); count++; }
        });
        return count ? builder.createCommand() : null;
    }

    return { documentTarget, colourFor, oklchFromColour, solidColour, selectionColour, inReadingOrder, shadeIndices, applyCommand };
})();

// The OKLCH dialog: pick a color in OKLCH (or one of its Oklchroma shades)
// and apply it to the selected objects' fill and/or stroke, with live preview.

const { Dialog, DialogResult } = require('/dialog.js');
const { Document } = require('/document.js');
const { UnitType } = require('/units.js');

function main() {
    const core = OKLCHCore;
    const af = OKLCHAffinity;

    const doc = Document.current;
    if (!doc) {
        alert('OKLCH needs an open document.');
        return;
    }
    const selected = [...doc.selection.nodes];
    if (selected.length == 0) {
        alert('Select one or more objects to color.');
        return;
    }

    // ---- State ---------------------------------------------------------
    const start = af.selectionColour(doc, selected, 'fill', 260);
    const state = {
        color: start ? { ...start.color } : { l: 0.62, c: 0.15, h: 260 },
        alpha: start?.alpha ?? 1,
        target: 'fill',          // 'fill' | 'stroke' | 'both'
        use: 0,                  // 0 = the colour itself, 1…10 = shade 10…100
        spread: false,           // spread the ten shades across the selection
        fit: 'none',             // shade gamut fit: 'none' | 'srgb' | 'p3'
        settings: { ...core.defaults },
    };
    state.color.c = Math.min(0.4, state.color.c);
    const ordered = af.inReadingOrder(selected);
    const routeName = { srgb: 'sRGB', p3: 'Display P3', icc: 'RGB profile', lab: 'Lab' }[af.documentTarget(doc).kind];

    // ---- Dialog --------------------------------------------------------
    const dlg = Dialog.create('OKLCH');
    dlg.initialWidth = 380;
    const col = dlg.addColumn();

    const colourGroup = col.addGroup('Color');
    const valueBox = colourGroup.addTextBox('Value', '');
    const lEd = colourGroup.addUnitValueEditor('Lightness %', UnitType.Number, UnitType.Number, 0, 0, 100).setPrecision(1).setShowPopupSlider();
    const cEd = colourGroup.addUnitValueEditor('Chroma', UnitType.Number, UnitType.Number, 0, 0, 0.4).setPrecision(3).setShowPopupSlider();
    const hEd = colourGroup.addUnitValueEditor('Hue °', UnitType.Number, UnitType.Number, 0, 0, 360).setPrecision(1).setShowPopupSlider();
    const aEd = colourGroup.addUnitValueEditor('Opacity %', UnitType.Number, UnitType.Number, 100, 0, 100).setPrecision(0).setShowPopupSlider();
    const well = colourGroup.addColourPicker('Color', null);
    const hexText = colourGroup.addStaticText('Hex', '');
    const gamutText = colourGroup.addStaticText('Gamut', '');

    const targetGroup = col.addGroup('Apply to');
    const targetSet = targetGroup.addButtonSet('', ['Fill', 'Stroke', 'Both'], 0);

    const shadeGroup = col.addGroup('Shades');
    const useCombo = shadeGroup.addComboBox('Use', ['The colour', ...core.steps.map(s => `Shade ${s}`)], 0);
    const spreadSwitch = shadeGroup.addSwitch(`Spread shades across the ${selected.length} selected objects`, false);
    const fitCombo = shadeGroup.addComboBox('Fit shades', ['As is', 'Into sRGB', 'Into P3'], 0);
    const advancedSwitch = shadeGroup.addSwitch('Advanced settings', false);

    const advancedGroup = col.addGroup('Advanced');
    const hueShiftEd = advancedGroup.addUnitValueEditor('Hue shift °', UnitType.Number, UnitType.Number, state.settings.hueShift, -90, 90).setPrecision(0).setShowPopupSlider();
    const floorEd = advancedGroup.addUnitValueEditor('Chroma floor', UnitType.Number, UnitType.Number, state.settings.chromaFloor, 0, 0.1).setPrecision(3).setShowPopupSlider();
    const curveCombo = advancedGroup.addComboBox('Chroma curve', ['Linear', 'Ease out'], 0);
    dlg.setItemsVisibility([], [advancedGroup.itemID]);

    // ---- Updating ------------------------------------------------------
    let updating = false;  // set while we write to controls, so their handlers don't loop

    function applied() {
        const shades = core.shades(state.color, state.settings, state.fit);
        if (state.spread && ordered.length > 1) {
            return { nodes: ordered, colors: af.shadeIndices(ordered.length).map(i => shades[i]) };
        }
        return { nodes: selected, colors: [state.use == 0 ? state.color : shades[state.use - 1]] };
    }

    function buildCommand() {
        const { nodes, colors } = applied();
        return af.applyCommand(doc, nodes, colors.map(c => af.colourFor(doc, c, state.alpha)), state.target);
    }

    function gamutLine(c) {
        const s = core.appearsInGamut(c, 'srgb'), p = core.appearsInGamut(c, 'p3');
        return `${s ? 'In' : 'Outside'} sRGB · ${p ? 'in' : 'outside'} P3 · document: ${routeName}`;
    }

    function refreshControls(fromText) {
        updating = true;
        try {
            if (!fromText) valueBox.text = core.css(state.color, state.alpha);
            lEd.value = state.color.l * 100;
            cEd.value = state.color.c;
            hEd.value = state.color.h;
            aEd.value = state.alpha * 100;
            const { colors } = applied();
            const shown = colors[0];
            well.value = af.colourFor(doc, shown, state.alpha);
            // Which shade the colour well and hex show, when it isn't the colour itself.
            const spreading = state.spread && ordered.length > 1;
            const shadeNote = spreading ? ` · first object, shade ${core.steps[af.shadeIndices(ordered.length)[0]]}`
                : state.use > 0 ? ` · shade ${core.steps[state.use - 1]}` : '';
            hexText.text = core.hex(shown, state.alpha) + shadeNote;
            gamutText.text = gamutLine(shown);
        } finally {
            updating = false;
        }
    }

    function preview() {
        const cmd = buildCommand();
        if (cmd) doc.executeCommand(cmd, true);
        else doc.clearPreviews();
    }

    function changed(fromText = false) {
        refreshControls(fromText);
        preview();
    }

    const onChange = fn => (transient) => { if (!updating) { fn(transient); changed(); } };

    valueBox.onValueChangedHandler = () => {
        if (updating) return;
        const parsed = core.parse(valueBox.text, state.color.h);
        if (!parsed) return;
        state.color = { ...parsed.color, c: Math.min(0.4, parsed.color.c) };
        if (parsed.alpha != null) state.alpha = parsed.alpha;
        changed(true);
    };
    lEd.onValueChangedHandler = onChange(() => { state.color.l = Math.min(1, Math.max(0, lEd.value / 100)); });
    cEd.onValueChangedHandler = onChange(() => { state.color.c = Math.min(0.4, Math.max(0, cEd.value)); });
    hEd.onValueChangedHandler = onChange(() => { state.color.h = Math.min(360, Math.max(0, hEd.value)); });
    aEd.onValueChangedHandler = onChange(() => { state.alpha = Math.min(1, Math.max(0, aEd.value / 100)); });
    well.onValueChangedHandler = onChange(() => {
        // A colour chosen in Affinity's own picker becomes the new base colour.
        const found = af.oklchFromColour(doc, well.value, state.color.h);
        if (!found) return;
        state.color = { ...found.color, c: Math.min(0.4, found.color.c) };
        state.alpha = found.alpha;
        state.use = 0;
        useCombo.selectedIndex = 0;
    });
    targetSet.onValueChangedHandler = onChange(() => { state.target = ['fill', 'stroke', 'both'][targetSet.selectedIndex]; });
    useCombo.onValueChangedHandler = onChange(() => { state.use = useCombo.selectedIndex; });
    spreadSwitch.onValueChangedHandler = onChange(() => { state.spread = spreadSwitch.value; });
    fitCombo.onValueChangedHandler = onChange(() => { state.fit = ['none', 'srgb', 'p3'][fitCombo.selectedIndex]; });
    hueShiftEd.onValueChangedHandler = onChange(() => { state.settings.hueShift = hueShiftEd.value; });
    floorEd.onValueChangedHandler = onChange(() => { state.settings.chromaFloor = floorEd.value; });
    curveCombo.onValueChangedHandler = onChange(() => { state.settings.curve = ['linear', 'easeOut'][curveCombo.selectedIndex]; });
    advancedSwitch.onValueChangedHandler = () => {
        const id = advancedGroup.itemID;
        if (advancedSwitch.value) dlg.setItemsVisibility([id], []);
        else dlg.setItemsVisibility([], [id]);
    };
    spreadSwitch.isEnabled = selected.length > 1;

    // ---- Run -----------------------------------------------------------
    changed();
    const result = dlg.runModal();
    if ((result?.value ?? result) == DialogResult.Ok.value) {
        const cmd = buildCommand();
        if (cmd) doc.executeCommand(cmd, false);
    }
    doc.clearPreviews();
}

main();
