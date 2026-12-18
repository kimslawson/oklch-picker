// Creates a scratch Display P3 document with five rectangles, all selected,
// for trying the dialog. Prints its session ID (close it with cleanup.affinity.js).
const { Document, NewDocumentOptions } = require('/document.js');
const { AddChildNodesCommandBuilder } = require('/commands.js');
const { ShapeNodeDefinition } = require('/nodes.js');
const { ShapeRectangle } = require('/shapes.js');
const { Rectangle } = require('/geometry.js');
const { ColourProfile } = require('/colours.js');
const { UnitType } = require('/units.js');

const opts = NewDocumentOptions.createDefault();
opts.units = UnitType.Pixel;
opts.dpi = 72;
opts.width = 760; opts.height = 220;
opts.colourProfile = ColourProfile.find(typeof PROFILE !== 'undefined' ? PROFILE : 'Display P3');
const doc = Document.create(opts);
const builder = AddChildNodesCommandBuilder.create();
for (let i = 0; i < 5; i++) {
    const def = ShapeNodeDefinition.createDefault();
    def.shape = ShapeRectangle.create();
    def.setBoundingRectangle(new Rectangle(20 + i * 148, 20, 128, 180));
    builder.addNode(def);
}
doc.executeCommand(builder.createCommand(true));  // true: select the new rectangles
console.log('doc', doc.sessionUuid, 'selected', [...doc.selection.nodes].length);
