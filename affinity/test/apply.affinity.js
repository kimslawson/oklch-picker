// Headless test of affinity/src/affinity.js, run inside Affinity:
//   python3 scripts/affinity-mcp.py run "$(scripts/build-affinity.sh --test affinity/test/apply.affinity.js)"
// Creates scratch documents (sRGB, Display P3, Adobe RGB, CMYK), spreads the
// ten shades of a vivid blue across ten rectangles in each, reads the fills
// back, and reports how far each is from the expected colour. The documents
// are left open (titles start "OKLCH test") so render_spread can show them;
// affinity/test/cleanup.affinity.js closes them without saving.

const { Document, NewDocumentOptions } = require('/document.js');
const { AddChildNodesCommandBuilder } = require('/commands.js');
const { ShapeNodeDefinition } = require('/nodes.js');
const { ShapeRectangle } = require('/shapes.js');
const { Rectangle } = require('/geometry.js');
const { ColourProfile, RasterFormat } = require('/colours.js');

const base = { l: 0.62, c: 0.26, h: 262 };  // vivid blue, partly outside sRGB
const shades = OKLCHCore.shades(base, OKLCHCore.defaults, 'none');
const only = typeof ONLY !== 'undefined' ? ONLY : null;
const cases = [
    { name: 'sRGB', format: RasterFormat.RGBA8, profile: 'sRGB IEC61966-2.1', expect: c => OKLCHCore.fromLinear(OKLCHCore.gamutMap(c, 'srgb'), 'srgb', c.h), tol: 1e-5 },
    { name: 'Display P3', format: RasterFormat.RGBA8, profile: 'Display P3', expect: c => OKLCHCore.fromLinear(OKLCHCore.gamutMap(c, 'p3'), 'p3', c.h), tol: 1e-5 },
    { name: 'Adobe RGB', format: RasterFormat.RGBA8, profile: 'Adobe RGB (1998)', expect: c => OKLCHCore.fromLinear(OKLCHCore.gamutMap(c, 'p3'), 'p3', c.h), tol: 0.02 },
    { name: 'CMYK', format: RasterFormat.CMYKA8, profile: null, expect: c => c, tol: 0.002 },
];

for (const t of cases.filter(t => !only || only.includes(t.name))) {
    const opts = NewDocumentOptions.createDefault();
    opts.width = 1100; opts.height = 160;
    opts.rasterFormat = t.format;
    opts.colourProfile = t.profile ? ColourProfile.find(t.profile) : ColourProfile.getDefaultForFormat(t.format);
    const doc = Document.create(opts);
    const builder = AddChildNodesCommandBuilder.create();
    for (let i = 0; i < 10; i++) {
        const def = ShapeNodeDefinition.createDefault();
        def.shape = ShapeRectangle.create();
        def.setBoundingRectangle(new Rectangle(20 + i * 106, 20, 96, 120));
        builder.addNode(def);
    }
    doc.executeCommand(builder.createCommand(false));
    const nodes = OKLCHAffinity.inReadingOrder([...[...doc.spreads][0].children]);
    const picks = OKLCHAffinity.shadeIndices(nodes.length);
    const colours = picks.map(i => OKLCHAffinity.colourFor(doc, shades[i], 1));
    doc.executeCommand(OKLCHAffinity.applyCommand(doc, nodes, colours, 'fill'));

    let worst = 0;
    nodes.forEach((node, i) => {
        const got = OKLCHAffinity.oklchFromColour(doc, OKLCHAffinity.solidColour(node, 'fill'), shades[picks[i]].h);
        const want = t.expect(shades[picks[i]]);
        const e = OKLCHCore.deltaEOK(OKLCHCore.toLab(got.color), OKLCHCore.toLab(want));
        worst = Math.max(worst, e);
    });
    const target = OKLCHAffinity.documentTarget(doc);
    console.log(`${t.name.padEnd(10)} route=${target.kind.padEnd(4)} profile="${target.name}" format=${target.format}` +
        `  worst ΔEOK=${worst.toExponential(2)}  ${worst <= t.tol ? 'PASS' : 'FAIL'}  doc=${doc.sessionUuid}`);
}
