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
