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
